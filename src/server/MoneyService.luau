local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)
local AdminConfig = require(ReplicatedStorage.Shared.AdminConfig)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

local MoneyService = {}

local DATASTORE_NAME = "PlayerMoney_v1"
local AUTOSAVE_SECONDS = 60
local MAX_MONEY_AMOUNT = 1_000_000_000
local MAX_DEATH_CASH_PARTS = 10
local DEATH_WALLET_LOSS_FRACTION = 0.5
local ATM_ACCESS_SECONDS = 8
local ATM_PROXIMITY_DISTANCE = 12
local ATM_DISCOVERY_YIELD_EVERY = 1500
local ATM_TAG = "ATMPart"
local CASH_TAG = "Cash"
local CASH_VALUE_TAG = "CashValue"
local CASH_AMOUNT_TAG = "CashAmount"
local CASH_MIN_FALL_DISTANCE = 8
local CASH_RESPAWN_HEIGHT = 8
local CASH_RECOVERY_LATERAL_SPREAD = 6
local CASH_STUCK_BELOW_SPAWN_DISTANCE = 2
local CASH_STUCK_BELOW_SECONDS = 1.2
local CASH_SPAWN_MIN_DISTANCE_FROM_CENTER = 10
local CASH_SPAWN_MAX_DISTANCE_FROM_CENTER = 18
local CASH_SPAWN_UPWARD_OFFSET_MIN = 3
local CASH_SPAWN_UPWARD_OFFSET_MAX = 6
local CASH_SPAWN_HORIZONTAL_IMPULSE_MIN = 8
local CASH_SPAWN_HORIZONTAL_IMPULSE_MAX = 16
local CASH_SPAWN_VERTICAL_IMPULSE_MIN = 20
local CASH_SPAWN_VERTICAL_IMPULSE_MAX = 30
local CASH_RECOVERY_CHECK_SECONDS = 0.4
local CASH_TERRAIN_OVERHEAD_CHECK_STUDS = 40

local moneyStore = DataStoreAdapter.GetDataStore(DATASTORE_NAME)
local playerData = {}
local isDirty = {}
local deathConnections = {}
local remotes: any = {}
local atmAccessUntil = {}
local atmSessionByUserId = {}
local atmHackProvider = nil
local earnMultiplierProviders = {}
local deathLossFractionProvider = nil
local spendDiscountProvider = nil
local cashTouchConnections = {}
local cashRecoveryLoopStarted = false

local function clampMoney(value)
	if typeof(value) ~= "number" then
		return 0
	end
	value = math.floor(value)
	if value < 0 then
		return 0
	end
	if value > MAX_MONEY_AMOUNT then
		return MAX_MONEY_AMOUNT
	end
	return value
end

local function keyForPlayer(player)
	return string.format("u_%d", player.UserId)
end

local function defaultData()
	return {
		walletMoney = 0,
		bankMoney = 0,
	}
end

local function sanitizeData(rawData)
	if typeof(rawData) ~= "table" then
		return defaultData()
	end
	return {
		walletMoney = clampMoney(rawData.walletMoney),
		bankMoney = clampMoney(rawData.bankMoney),
	}
end

local function getState(player)
	return playerData[player.UserId]
end

local function getSnapshot(player)
	local state = getState(player)
	if not state then
		return defaultData()
	end
	return {
		walletMoney = state.walletMoney,
		bankMoney = state.bankMoney,
	}
end

local function pushUpdate(player)
	if not remotes.updated then
		return
	end
	remotes.updated:FireClient(player, getSnapshot(player))
end

local function sendNotice(player, message)
	if not remotes.notice then
		return
	end
	remotes.notice:FireClient(player, message)
end

local function markDirty(player)
	isDirty[player.UserId] = true
end

local function addWalletMoney(state, amount)
	local addAmount = clampMoney(amount)
	if addAmount <= 0 then
		return 0
	end
	local nextValue = clampMoney(state.walletMoney + addAmount)
	local actualAdd = nextValue - state.walletMoney
	state.walletMoney = nextValue
	return actualAdd
end

local function removeWalletMoney(state, amount)
	local removeAmount = clampMoney(amount)
	if removeAmount <= 0 then
		return 0
	end
	local actualRemove = math.min(removeAmount, state.walletMoney)
	state.walletMoney -= actualRemove
	return actualRemove
end

local function removeBankMoney(state, amount)
	local removeAmount = clampMoney(amount)
	if removeAmount <= 0 then
		return 0
	end
	local actualRemove = math.min(removeAmount, state.bankMoney)
	state.bankMoney -= actualRemove
	return actualRemove
end

local function getDropPosition(player)
	local character = player.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	return root.Position
end

local function resolveCashRootPart(cashInstance)
	if cashInstance:IsA("BasePart") then
		return cashInstance
	end

	if cashInstance:IsA("Model") then
		if cashInstance.PrimaryPart then
			return cashInstance.PrimaryPart
		end
		return cashInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function getCashGroundedHit(cashInstance, rootPart)
	local castParams = RaycastParams.new()
	castParams.FilterType = Enum.RaycastFilterType.Exclude
	castParams.FilterDescendantsInstances = { cashInstance }

	local castDistance = (rootPart.Size.Y * 0.5) + 1.5
	return workspace:Raycast(rootPart.Position, Vector3.new(0, -castDistance, 0), castParams)
end

local function shouldRecoverFromTerrainHit(cashInstance, rootPart, groundedHit)
	if not groundedHit or groundedHit.Instance ~= workspace.Terrain then
		return false
	end

	local castParams = RaycastParams.new()
	castParams.FilterType = Enum.RaycastFilterType.Exclude
	castParams.FilterDescendantsInstances = { cashInstance }

	local upwardHit = workspace:Raycast(rootPart.Position, Vector3.new(0, CASH_TERRAIN_OVERHEAD_CHECK_STUDS, 0), castParams)
	return upwardHit ~= nil
end

local function readTaggedNumberValue(tagName, root)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(root) then
			if tagged:IsA("IntValue") or tagged:IsA("NumberValue") then
				return clampMoney(tagged.Value)
			end

			local attrValue = tagged:GetAttribute("Value")
			if typeof(attrValue) == "number" then
				return clampMoney(attrValue)
			end
		end
	end

	return nil
end

local function getCashValue(cashInstance)
	local byAttr = cashInstance:GetAttribute("CashValue")
	if typeof(byAttr) == "number" then
		return clampMoney(byAttr)
	end

	local byLegacy = cashInstance:GetAttribute("MoneyAmount")
	if typeof(byLegacy) == "number" then
		return clampMoney(byLegacy)
	end

	local taggedValue = readTaggedNumberValue(CASH_VALUE_TAG, cashInstance)
	if taggedValue ~= nil then
		return taggedValue
	end

	local taggedAmount = readTaggedNumberValue(CASH_AMOUNT_TAG, cashInstance)
	if taggedAmount ~= nil then
		return taggedAmount
	end

	return 0
end

local function setTaggedNumberValue(tagName, root, value)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(root) then
			if tagged:IsA("IntValue") or tagged:IsA("NumberValue") then
				tagged.Value = value
			elseif tagged:IsA("StringValue") then
				tagged.Value = tostring(value)
			elseif tagged:IsA("TextLabel") or tagged:IsA("TextButton") or tagged:IsA("TextBox") then
				tagged.Text = string.format("$%d", value)
			else
				tagged:SetAttribute("Value", value)
				tagged:SetAttribute("Text", string.format("$%d", value))
			end
		end
	end
end

local function setNamedCashAmountDisplays(root, value)
	for _, descendant in ipairs(root:GetDescendants()) do
		if string.lower(descendant.Name) == string.lower(CASH_AMOUNT_TAG) then
			if descendant:IsA("TextLabel") or descendant:IsA("TextButton") or descendant:IsA("TextBox") then
				descendant.Text = string.format("$%d", value)
			elseif descendant:IsA("StringValue") then
				descendant.Value = tostring(value)
			elseif descendant:IsA("IntValue") or descendant:IsA("NumberValue") then
				descendant.Value = value
			else
				descendant:SetAttribute("Value", value)
				descendant:SetAttribute("Text", string.format("$%d", value))
			end
		end
	end
end

local function applyCashValue(cashInstance, rawValue)
	local value = clampMoney(rawValue)
	cashInstance:SetAttribute("CashValue", value)
	cashInstance:SetAttribute("CashAmount", value)
	cashInstance:SetAttribute("MoneyAmount", value)
	setTaggedNumberValue(CASH_VALUE_TAG, cashInstance, value)
	setTaggedNumberValue(CASH_AMOUNT_TAG, cashInstance, value)
	setNamedCashAmountDisplays(cashInstance, value)
end

local function setCashClaimed(cashInstance, isClaimed)
	cashInstance:SetAttribute("Claimed", isClaimed)
end

local function resolveCashTemplate()
	local tagged = CollectionService:GetTagged(CASH_TAG)
	for _, instance in ipairs(tagged) do
		if instance:GetAttribute("IsCashTemplate") == true then
			return instance
		end
	end

	for _, instance in ipairs(tagged) do
		if instance:IsDescendantOf(ServerStorage) or instance:IsDescendantOf(ReplicatedStorage) then
			return instance
		end
	end

	for _, instance in ipairs(tagged) do
		if instance:IsDescendantOf(workspace) then
			return instance
		end
	end

	return nil
end

local function getRandomSpawnHorizontalOffset()
	local angle = math.random() * math.pi * 2
	local radius = math.random(CASH_SPAWN_MIN_DISTANCE_FROM_CENTER, CASH_SPAWN_MAX_DISTANCE_FROM_CENTER)
	return Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
end

local function spawnCashFromTemplate(amount, basePosition)
	local value = clampMoney(amount)
	if value <= 0 then
		return
	end

	local template = resolveCashTemplate()
	local instance = nil
	if template then
		instance = template:Clone()
	else
		local fallback = Instance.new("Part")
		fallback.Name = "DroppedCash"
		fallback.Shape = Enum.PartType.Ball
		fallback.Material = Enum.Material.Neon
		fallback.Size = Vector3.new(1.1, 1.1, 1.1)
		fallback.Color = Color3.fromRGB(93, 214, 88)
		fallback.TopSurface = Enum.SurfaceType.Smooth
		fallback.BottomSurface = Enum.SurfaceType.Smooth
		CollectionService:AddTag(fallback, CASH_TAG)
		instance = fallback
	end

	local spawnPosition = basePosition
		+ getRandomSpawnHorizontalOffset()
		+ Vector3.new(0, math.random(CASH_SPAWN_UPWARD_OFFSET_MIN, CASH_SPAWN_UPWARD_OFFSET_MAX), 0)
	local rootPart = resolveCashRootPart(instance)
	if rootPart then
		if instance:IsA("Model") then
			instance:PivotTo(CFrame.new(spawnPosition))
		else
			rootPart.CFrame = CFrame.new(spawnPosition)
		end
	end

	instance.Parent = workspace
	if rootPart then
		instance:SetAttribute("CashSpawnY", basePosition.Y)
		rootPart.AssemblyLinearVelocity = Vector3.new(
			math.random(-CASH_SPAWN_HORIZONTAL_IMPULSE_MIN, CASH_SPAWN_HORIZONTAL_IMPULSE_MAX)
				* (math.random(0, 1) == 0 and -1 or 1),
			math.random(CASH_SPAWN_VERTICAL_IMPULSE_MIN, CASH_SPAWN_VERTICAL_IMPULSE_MAX),
			math.random(-CASH_SPAWN_HORIZONTAL_IMPULSE_MIN, CASH_SPAWN_HORIZONTAL_IMPULSE_MAX)
				* (math.random(0, 1) == 0 and -1 or 1)
		)
	end
	setCashClaimed(instance, false)
	applyCashValue(instance, value)
end

local function recoverCashIfBelowMap(cashInstance)
	local rootPart = resolveCashRootPart(cashInstance)
	if not rootPart then
		return
	end

	local spawnY = cashInstance:GetAttribute("CashSpawnY")
	if typeof(spawnY) ~= "number" then
		spawnY = rootPart.Position.Y
		cashInstance:SetAttribute("CashSpawnY", spawnY)
	end

	local minAllowedY = spawnY - CASH_MIN_FALL_DISTANCE
	local isFarBelow = rootPart.Position.Y < minAllowedY

	local isBelowSpawn = rootPart.Position.Y < (spawnY - CASH_STUCK_BELOW_SPAWN_DISTANCE)
	local isMostlyStill = rootPart.AssemblyLinearVelocity.Magnitude < 2
	local groundedHit = getCashGroundedHit(cashInstance, rootPart)
	local isGrounded = groundedHit ~= nil
	local shouldRecoverTerrainHit = shouldRecoverFromTerrainHit(cashInstance, rootPart, groundedHit)
	local now = os.clock()
	local belowSince = cashInstance:GetAttribute("CashBelowSince")

	if isGrounded and not shouldRecoverTerrainHit then
		cashInstance:SetAttribute("CashBelowSince", nil)
		return
	end

	if isBelowSpawn and isMostlyStill then
		if typeof(belowSince) ~= "number" then
			cashInstance:SetAttribute("CashBelowSince", now)
			belowSince = now
		end
	else
		cashInstance:SetAttribute("CashBelowSince", nil)
	end

	local isStuckBelow = typeof(belowSince) == "number" and (now - belowSince) >= CASH_STUCK_BELOW_SECONDS
	if not isFarBelow and not isStuckBelow and not shouldRecoverTerrainHit then
		return
	end

	cashInstance:SetAttribute("CashBelowSince", nil)

	local recoverPosition = Vector3.new(
		rootPart.Position.X + math.random(-CASH_RECOVERY_LATERAL_SPREAD, CASH_RECOVERY_LATERAL_SPREAD),
		spawnY + CASH_RESPAWN_HEIGHT,
		rootPart.Position.Z + math.random(-CASH_RECOVERY_LATERAL_SPREAD, CASH_RECOVERY_LATERAL_SPREAD)
	)

	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	if cashInstance:IsA("Model") then
		cashInstance:PivotTo(CFrame.new(recoverPosition))
	else
		rootPart.CFrame = CFrame.new(recoverPosition)
	end
end

local function startCashRecoveryLoop()
	if cashRecoveryLoopStarted then
		return
	end
	cashRecoveryLoopStarted = true

	task.spawn(function()
		while true do
			for _, cashInstance in ipairs(CollectionService:GetTagged(CASH_TAG)) do
				if cashInstance:IsDescendantOf(workspace) then
					recoverCashIfBelowMap(cashInstance)
				end
			end
			task.wait(CASH_RECOVERY_CHECK_SECONDS)
		end
	end)
end

local function tryPickupCash(player, cashInstance)
	local state = getState(player)
	if not state then
		return
	end

	if player:GetAttribute("IsDowned") == true then
		return
	end

	if cashInstance:GetAttribute("Claimed") then
		return
	end
	setCashClaimed(cashInstance, true)

	local droppedAmount = getCashValue(cashInstance)
	if droppedAmount <= 0 then
		cashInstance:Destroy()
		return
	end

	local added = addWalletMoney(state, droppedAmount)
	if added <= 0 then
		setCashClaimed(cashInstance, false)
		return
	end

	markDirty(player)
	pushUpdate(player)

	if added >= droppedAmount then
		cashInstance:Destroy()
		return
	end

	applyCashValue(cashInstance, droppedAmount - added)
	setCashClaimed(cashInstance, false)
end

local function bindCashPickup(cashInstance)
	if cashTouchConnections[cashInstance] then
		return
	end

	local rootPart = resolveCashRootPart(cashInstance)
	if not rootPart then
		return
	end

	cashTouchConnections[cashInstance] = rootPart.Touched:Connect(function(hit)
		local character = hit:FindFirstAncestorOfClass("Model")
		if not character then
			return
		end

		local player = Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end

		tryPickupCash(player, cashInstance)
	end)
end

local function ensureCashPickups()
	for _, cashInstance in ipairs(CollectionService:GetTagged(CASH_TAG)) do
		if cashInstance:IsDescendantOf(workspace) then
			bindCashPickup(cashInstance)
		end
	end

	CollectionService:GetInstanceAddedSignal(CASH_TAG):Connect(function(cashInstance)
		if cashInstance:IsDescendantOf(workspace) then
			bindCashPickup(cashInstance)
			return
		end

		cashInstance.AncestryChanged:Connect(function(_, parent)
			if parent and cashInstance:IsDescendantOf(workspace) then
				bindCashPickup(cashInstance)
			end
		end)
	end)
end

local function dropMoneyStacks(player, amount)
	local basePosition = getDropPosition(player)
	if not basePosition then
		return
	end

	local remaining = clampMoney(amount)
	if remaining <= 0 then
		return
	end

	local partCount = math.min(MAX_DEATH_CASH_PARTS, remaining)
	for index = 1, partCount do
		local partsLeft = partCount - index + 1
		local stack = math.floor(remaining / partsLeft)
		spawnCashFromTemplate(stack, basePosition)
		remaining -= stack
	end
end

local function applyDeathWalletPenalty(player, shouldDrop)
	local state = getState(player)
	if not state then
		return
	end

	local walletMoney = clampMoney(state.walletMoney)
	if walletMoney <= 0 then
		return
	end

	local lossFraction = DEATH_WALLET_LOSS_FRACTION
	if deathLossFractionProvider then
		local ok, f = pcall(deathLossFractionProvider, player)
		if ok and typeof(f) == "number" and f >= 0 and f <= 1 then
			lossFraction = f
		end
	end
	local moneyToLose = clampMoney(math.floor(walletMoney * lossFraction))
	if moneyToLose <= 0 then
		return
	end

	if shouldDrop == true then
		dropMoneyStacks(player, moneyToLose)
	end

	state.walletMoney = clampMoney(walletMoney - moneyToLose)
	markDirty(player)
	pushUpdate(player)
end

local function dropAllWalletMoney(player)
	applyDeathWalletPenalty(player, true)
end

local function savePlayer(player)
	local state = getState(player)
	if not state then
		return false
	end

	local payload = {
		walletMoney = state.walletMoney,
		bankMoney = state.bankMoney,
	}

	local key = keyForPlayer(player)
	for attempt = 1, 3 do
		local ok = pcall(function()
			moneyStore:UpdateAsync(key, function()
				return payload
			end)
		end)
		if ok then
			isDirty[player.UserId] = nil
			return true
		end
		task.wait(attempt)
	end

	warn("Money save failed for", player.Name, player.UserId)
	return false
end

local function loadPlayer(player)
	local key = keyForPlayer(player)
	local data = nil

	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return moneyStore:GetAsync(key)
		end)
		if ok then
			data = result
			break
		end
		task.wait(attempt)
	end

	playerData[player.UserId] = sanitizeData(data)
	pushUpdate(player)
end

local function findPlayerByName(name)
	if typeof(name) ~= "string" then
		return nil
	end

	local lowered = string.lower(name)
	if lowered == "" or lowered == "me" then
		return nil
	end

	for _, candidate in ipairs(Players:GetPlayers()) do
		if string.lower(candidate.Name) == lowered then
			return candidate
		end
	end

	for _, candidate in ipairs(Players:GetPlayers()) do
		if string.sub(string.lower(candidate.Name), 1, #lowered) == lowered then
			return candidate
		end
	end

	return nil
end

local function resolveTargetPlayer(requestingPlayer, payload)
	if typeof(payload) ~= "table" then
		return requestingPlayer
	end

	if typeof(payload.targetUserId) == "number" then
		local byUserId = Players:GetPlayerByUserId(payload.targetUserId)
		if byUserId then
			return byUserId
		end
	end

	local byName = findPlayerByName(payload.targetName)
	if byName then
		return byName
	end

	return requestingPlayer
end

local function grantATMAccess(player, atmPart)
	atmAccessUntil[player.UserId] = os.clock() + ATM_ACCESS_SECONDS
	if atmPart then
		atmSessionByUserId[player.UserId] = atmPart
	end
end

local function isPlayerNearATMPart(player, atmPart)
	if not atmPart or not atmPart.Parent or not atmPart:IsA("BasePart") then
		return false
	end

	local character = player.Character
	if not character then
		return false
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end

	return (atmPart.Position - root.Position).Magnitude <= ATM_PROXIMITY_DISTANCE
end

local function buildATMOpenPayload(player, atmPart)
	local payload = {
		snapshot = getSnapshot(player),
		canHack = false,
		ready = false,
		hackButtonText = "Hack",
	}

	if atmHackProvider and atmHackProvider.GetATMInfo then
		local hackInfo = atmHackProvider.GetATMInfo(player, atmPart)
		if typeof(hackInfo) == "table" then
			if hackInfo.available == true then
				payload.canHack = true
				payload.ready = hackInfo.ready == true
				if typeof(hackInfo.buttonText) == "string" and hackInfo.buttonText ~= "" then
					payload.hackButtonText = hackInfo.buttonText
				end
				if typeof(hackInfo.label) == "string" then
					payload.hackLabel = hackInfo.label
				end
			end
			if typeof(hackInfo.reason) == "string" then
				payload.hackReason = hackInfo.reason
			end
			if typeof(hackInfo.debugInfo) == "string" then
				payload.hackDebugInfo = hackInfo.debugInfo
			end
		end
	end

	return payload
end

local function isPlayerNearAnyATM(player)
	local character = player.Character
	if not character then
		return false
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end

	for _, candidate in ipairs(CollectionService:GetTagged(ATM_TAG)) do
		if candidate:IsA("BasePart") and candidate.Parent then
			if (candidate.Position - root.Position).Magnitude <= ATM_PROXIMITY_DISTANCE then
				return true
			end
		end
	end

	return false
end

local function hasATMAccess(player)
	local expiresAt = atmAccessUntil[player.UserId]
	if expiresAt and os.clock() <= expiresAt then
		return true
	end

	if isPlayerNearAnyATM(player) then
		grantATMAccess(player)
		return true
	end

	return false
end

local function ensureATMPrompt(atmPart)
	local prompt = atmPart:FindFirstChild("ATMUsePrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ATMUsePrompt"
		prompt.ActionText = "Use ATM"
		prompt.ObjectText = "ATM"
		prompt.HoldDuration = 0
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 10
		prompt.Parent = atmPart
	end
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	if prompt:GetAttribute("MoneyServiceBound") ~= true then
		prompt.Triggered:Connect(function(player)
			grantATMAccess(player, atmPart)
			if remotes.atmOpened then
				remotes.atmOpened:FireClient(player, buildATMOpenPayload(player, atmPart))
			end
		end)
		prompt:SetAttribute("MoneyServiceBound", true)
	end
end

local function isATMPart(candidate)
	if not candidate:IsA("BasePart") then
		return false
	end
	return candidate:GetAttribute("IsATM") == true or string.lower(candidate.Name) == "atm"
end

local function registerATMPart(atmPart)
	if not atmPart:IsA("BasePart") then
		return
	end
	if not CollectionService:HasTag(atmPart, ATM_TAG) then
		CollectionService:AddTag(atmPart, ATM_TAG)
	end
	ensureATMPrompt(atmPart)
end

local function ensureATMs()
	local foundCount = 0
	local scanned = 0
	for _, candidate in ipairs(workspace:GetDescendants()) do
		scanned += 1
		if scanned % ATM_DISCOVERY_YIELD_EVERY == 0 then
			task.wait()
		end

		if isATMPart(candidate) then
			registerATMPart(candidate)
			foundCount += 1
		end
	end

	if foundCount == 0 then
		local atmPart = Instance.new("Part")
		atmPart.Name = "ATM"
		atmPart.Anchored = true
		atmPart.CanCollide = true
		atmPart.Material = Enum.Material.Metal
		atmPart.Color = Color3.fromRGB(70, 120, 160)
		atmPart.Size = Vector3.new(4, 6, 2)
		atmPart.Position = Vector3.new(0, 3, -20)
		atmPart:SetAttribute("IsATM", true)
		atmPart.Parent = workspace
		registerATMPart(atmPart)
	end

	workspace.DescendantAdded:Connect(function(candidate)
		if isATMPart(candidate) then
			registerATMPart(candidate)
		end
	end)
end

local function trySpendMoney(player, amount)
	local state = getState(player)
	if not state then
		return 0
	end

	local requested = clampMoney(amount)
	if requested <= 0 then
		return 0
	end

	if state.walletMoney < requested then
		return 0
	end

	local spent = removeWalletMoney(state, requested)
	if spent > 0 then
		markDirty(player)
		pushUpdate(player)
	end
	return spent
end

local function tryDepositMoneyAtATM(player, amount)
	if not hasATMAccess(player) then
		return 0
	end

	local state = getState(player)
	if not state then
		return 0
	end

	local moved = removeWalletMoney(state, amount)
	if moved <= 0 then
		return 0
	end
	state.bankMoney = clampMoney(state.bankMoney + moved)
	markDirty(player)
	pushUpdate(player)
	return moved
end

local function tryWithdrawMoneyAtATM(player, amount)
	if not hasATMAccess(player) then
		return 0
	end

	local state = getState(player)
	if not state then
		return 0
	end

	local moved = removeBankMoney(state, amount)
	if moved <= 0 then
		return 0
	end
	addWalletMoney(state, moved)
	markDirty(player)
	pushUpdate(player)
	return moved
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	local amount = clampMoney(payload.amount or 1)

	if action == "SpendMoney" then
		trySpendMoney(player, amount)
		return
	end

	if action == "ATMDepositMoney" then
		local moved = tryDepositMoneyAtATM(player, amount)
		if moved > 0 then
			sendNotice(player, string.format("Deposited $%d", moved))
		else
			sendNotice(player, "Deposit failed: use ATM prompt first or check wallet")
		end
		return
	end

	if action == "ATMWithdrawMoney" then
		local moved = tryWithdrawMoneyAtATM(player, amount)
		if moved > 0 then
			sendNotice(player, string.format("Withdrew $%d", moved))
		else
			sendNotice(player, "Withdraw failed: use ATM prompt first or check bank")
		end
		return
	end

	if action == "ATMHack" then
		local atmPart = atmSessionByUserId[player.UserId]
		if not atmPart or not atmPart.Parent then
			sendNotice(player, "Use ATM prompt first")
			return
		end
		if not isPlayerNearATMPart(player, atmPart) and not hasATMAccess(player) then
			sendNotice(player, "Stay near the ATM to hack it")
			return
		end
		if not atmHackProvider or not atmHackProvider.TryHackATM then
			sendNotice(player, "This ATM cannot be hacked")
			return
		end

		local ok, message = atmHackProvider.TryHackATM(player, atmPart)
		if typeof(message) == "string" and message ~= "" then
			sendNotice(player, message)
		elseif ok then
			sendNotice(player, "ATM hacked")
		else
			sendNotice(player, "ATM hack failed")
		end
		return
	end

	if action == "DebugGainMoney" and (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) then
		local targetPlayer = resolveTargetPlayer(player, payload)
		local targetState = getState(targetPlayer)
		if not targetState then
			return
		end
		local added = addWalletMoney(targetState, amount)
		if added > 0 then
			markDirty(targetPlayer)
			pushUpdate(targetPlayer)
		end
		return
	end

	if action == "DebugSpawnCash" and (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) then
		local targetPlayer = resolveTargetPlayer(player, payload)
		local character = targetPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local spawnPos
		if root then
			local lookFlat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
			if lookFlat.Magnitude > 0.001 then
				lookFlat = lookFlat.Unit
			else
				lookFlat = Vector3.new(0, 0, -1)
			end
			spawnPos = root.Position + lookFlat * 3
		else
			spawnPos = Vector3.new(0, 5, 0)
		end
		spawnCashFromTemplate(amount, spawnPos)
		return
	end
end

local function createRemotes()
	local folder = ReplicatedStorage:FindFirstChild(MoneyRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = MoneyRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local getSnapshotRemote = folder:FindFirstChild(MoneyRemotes.GetSnapshot)
	if getSnapshotRemote and not getSnapshotRemote:IsA("RemoteFunction") then
		getSnapshotRemote:Destroy()
		getSnapshotRemote = nil
	end
	if not getSnapshotRemote then
		getSnapshotRemote = Instance.new("RemoteFunction")
		getSnapshotRemote.Name = MoneyRemotes.GetSnapshot
		getSnapshotRemote.Parent = folder
	end

	local actionRemote = folder:FindFirstChild(MoneyRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = MoneyRemotes.Action
		actionRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(MoneyRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = MoneyRemotes.Updated
		updatedRemote.Parent = folder
	end

	local atmOpenedRemote = folder:FindFirstChild(MoneyRemotes.ATMOpened)
	if atmOpenedRemote and not atmOpenedRemote:IsA("RemoteEvent") then
		atmOpenedRemote:Destroy()
		atmOpenedRemote = nil
	end
	if not atmOpenedRemote then
		atmOpenedRemote = Instance.new("RemoteEvent")
		atmOpenedRemote.Name = MoneyRemotes.ATMOpened
		atmOpenedRemote.Parent = folder
	end

	local noticeRemote = folder:FindFirstChild(MoneyRemotes.Notice)
	if noticeRemote and not noticeRemote:IsA("RemoteEvent") then
		noticeRemote:Destroy()
		noticeRemote = nil
	end
	if not noticeRemote then
		noticeRemote = Instance.new("RemoteEvent")
		noticeRemote.Name = MoneyRemotes.Notice
		noticeRemote.Parent = folder
	end

	remotes.getSnapshot = getSnapshotRemote
	remotes.action = actionRemote
	remotes.updated = updatedRemote
	remotes.atmOpened = atmOpenedRemote
	remotes.notice = noticeRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return getSnapshot(player)
	end
	actionRemote.OnServerEvent:Connect(handleAction)
end

local function hookCharacter(player)
	if deathConnections[player.UserId] then
		deathConnections[player.UserId]:Disconnect()
		deathConnections[player.UserId] = nil
	end

	local function onCharacter(character)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end
		humanoid.Died:Connect(function()
			dropAllWalletMoney(player)
		end)
	end

	if player.Character then
		onCharacter(player.Character)
	end
	deathConnections[player.UserId] = player.CharacterAdded:Connect(onCharacter)
end

local function autosaveLoop()
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				if isDirty[player.UserId] then
					savePlayer(player)
				end
			end
		end
	end)
end

function MoneyService.AddMoney(player, amount, source)
	local state = getState(player)
	if not state then
		return 0
	end
	local creditAmount = amount
	-- Apply earnings multipliers (Vice Premium, boosts, etc.) only for eligible
	-- income sources. Untagged calls (refunds, illicit income, promos) are never
	-- multiplied. Providers stack multiplicatively.
	if source ~= nil and #earnMultiplierProviders > 0 then
		local mult = 1
		for _, provider in ipairs(earnMultiplierProviders) do
			local ok, m = pcall(provider, player, source)
			if ok and typeof(m) == "number" and m > 0 then
				mult = mult * m
			end
		end
		if mult > 1 then
			creditAmount = clampMoney(creditAmount * mult)
		end
	end
	local added = addWalletMoney(state, creditAmount)
	if added > 0 then
		markDirty(player)
		pushUpdate(player)
	end
	return added
end

function MoneyService.TrySpendMoney(player, amount)
	local cost = amount
	-- Apply purchase discounts (e.g. Vice Premium 10% off all purchases).
	if spendDiscountProvider then
		local ok, disc = pcall(spendDiscountProvider, player, amount)
		if ok and typeof(disc) == "number" and disc > 0 and disc < 1 then
			cost = clampMoney(math.floor(amount * (1 - disc)))
		end
	end
	return trySpendMoney(player, cost)
end

function MoneyService.GetMoney(player)
	local state = getState(player)
	if not state then
		return 0, 0
	end
	return state.walletMoney, state.bankMoney
end

function MoneyService.RemoveMoney(player, amount, source)
	source = source or "wallet"
	local state = getState(player)
	if not state then
		return 0
	end

	local removeAmount = clampMoney(amount)
	if removeAmount <= 0 then
		return 0
	end

	if source == "bank" then
		local removed = math.min(removeAmount, state.bankMoney)
		state.bankMoney -= removed
		markDirty(player)
		pushUpdate(player)
		return removed
	else
		local removed = math.min(removeAmount, state.walletMoney)
		state.walletMoney -= removed
		markDirty(player)
		pushUpdate(player)
		return removed
	end
end

function MoneyService.GetSnapshot(player)
	local state = getState(player)
	if not state then
		return {
			walletMoney = 0,
			bankMoney = 0,
		}
	end
	return {
		walletMoney = state.walletMoney,
		bankMoney = state.bankMoney,
	}
end

function MoneyService.RegisterATMHackProvider(provider)
	atmHackProvider = provider
end

function MoneyService.RegisterEarnMultiplierProvider(provider)
	if typeof(provider) == "function" then
		table.insert(earnMultiplierProviders, provider)
	end
end

function MoneyService.RegisterSpendDiscountProvider(provider)
	spendDiscountProvider = provider
end

function MoneyService.RegisterDeathLossFractionProvider(provider)
	deathLossFractionProvider = provider
end

function MoneyService.Init()
	createRemotes()

	task.spawn(ensureATMs)
	task.spawn(ensureCashPickups)
	task.spawn(startCashRecoveryLoop)

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
		hookCharacter(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		if player:GetAttribute("IsDowned") == true then
			-- Penalize combat log while downed, even if character/root is gone.
			applyDeathWalletPenalty(player, false)
		end
		savePlayer(player)
		if deathConnections[player.UserId] then
			deathConnections[player.UserId]:Disconnect()
			deathConnections[player.UserId] = nil
		end
		playerData[player.UserId] = nil
		isDirty[player.UserId] = nil
		atmAccessUntil[player.UserId] = nil
		atmSessionByUserId[player.UserId] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		loadPlayer(player)
		hookCharacter(player)
	end

	game:BindToClose(function()
		for _, player in ipairs(Players:GetPlayers()) do
			savePlayer(player)
		end
	end)

	autosaveLoop()
end

return MoneyService
