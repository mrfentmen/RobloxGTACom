local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local AdminConfig = require(ReplicatedStorage.Shared.AdminConfig)
local DownedService = require(script.Parent.DownedService)

local InventoryService = {}

local DATASTORE_NAME = "PlayerInventory_v1"
local AUTOSAVE_SECONDS = 60
local PICKUP_HOLD_SECONDS = 0.15
local BANDAGE_HEAL_AMOUNT = 50
local BANDAGE_ITEM_ID = "bandage"
local MAX_DROP_STACK = 10
local SAFE_TAG = "Safe"
local SAFE_ACCESS_SECONDS = 120

local inventoryStore = DataStoreService:GetDataStore(DATASTORE_NAME)
local playerData = {}
local isDirty = {}
local deathConnections = {}
local safeAccessUntil = {}
local safeAccessTarget = {}
local safeOwnerByInstance = {}
local safePromptConnections = {}
local runtimeToolTemplatesByItemId = {}
local remotes: any = {}

local function shallowCopyMap(source)
	local result = {}
	for key, value in pairs(source) do
		result[key] = value
	end
	return result
end

local function totalCount(map)
	local total = 0
	for _, amount in pairs(map) do
		total += amount
	end
	return total
end

local function clampAmount(value)
	if typeof(value) ~= "number" then
		return 0
	end
	value = math.floor(value)
	if value < 0 then
		return 0
	end
	if value > InventoryConfig.MAX_STACK then
		return InventoryConfig.MAX_STACK
	end
	return value
end

local function clampAmountForItem(itemId, value)
	if typeof(value) ~= "number" then
		return 0
	end
	local result = math.floor(value)
	if result < 0 then
		return 0
	end

	local maxForItem = InventoryConfig.getMaxStack(itemId)
	if result > maxForItem then
		return maxForItem
	end

	return result
end

local function sanitizeInventoryMap(rawMap)
	local output = {}
	if typeof(rawMap) ~= "table" then
		return output
	end

	for itemId, amount in pairs(rawMap) do
		if typeof(itemId) == "string" and InventoryConfig.isValidItem(itemId) then
			local clamped = clampAmountForItem(itemId, amount)
			if clamped > 0 then
				output[itemId] = clamped
			end
		end
	end

	return output
end

local function defaultData()
	return {
		carried = {},
		safe = {},
	}
end

local function sanitizeData(rawData)
	if typeof(rawData) ~= "table" then
		return defaultData()
	end

	local data = defaultData()
	data.carried = sanitizeInventoryMap(rawData.carried)
	data.safe = sanitizeInventoryMap(rawData.safe)
	return data
end

local function keyForPlayer(player)
	return string.format("u_%d", player.UserId)
end

local function markDirty(player)
	isDirty[player.UserId] = true
end

local function getState(player)
	return playerData[player.UserId]
end

local function normalizeItemId(raw)
	if typeof(raw) ~= "string" then
		return nil
	end
	-- exact match first
	if InventoryConfig.isValidItem(raw) then
		return raw
	end
	-- try lowercase with spaces stripped (e.g. "Pistol Ammo" -> "pistolammo")
	local folded = string.lower(raw):gsub("%s+", "")
	if InventoryConfig.isValidItem(folded) then
		return folded
	end
	return nil
end

local function inferItemIdFromTool(tool)
	local resolved

	resolved = normalizeItemId(tool:GetAttribute("ItemId"))
	if resolved then return resolved end

	resolved = normalizeItemId(tool:GetAttribute("InventoryItemId"))
	if resolved then return resolved end

	resolved = normalizeItemId(tool.Name)
	if resolved then return resolved end

	return nil
end

local function getToolContainers(player)
	local containers = {}
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	return containers
end

local function playerHasToolItemId(player, requiredItemId)
	local wanted = string.lower(requiredItemId)
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local toolItemId = inferItemIdFromTool(child)
				if toolItemId and string.lower(toolItemId) == wanted then
					return true
				end
			end
		end
	end
	return false
end

local resolveToolTemplate -- forward declaration; assigned below

local function getCarriedMapFromTools(player)
	local carried = {}
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local itemId = inferItemIdFromTool(child)
				if itemId then
					local amount = clampAmountForItem(itemId, child:GetAttribute("Amount") or 1)
					if amount <= 0 then
						amount = 1
					end
					carried[itemId] = (carried[itemId] or 0) + amount
				end
			end
		end
	end
	return carried
end

local function getCombinedCarriedMap(player, state)
	local carried = {}
	if state and typeof(state.carried) == "table" then
		for itemId, amount in pairs(state.carried) do
			local clamped = clampAmountForItem(itemId, amount)
			if clamped > 0 then
				carried[itemId] = clamped
			end
		end
	end

	local toolsMap = getCarriedMapFromTools(player)
	for itemId, amount in pairs(toolsMap) do
		carried[itemId] = (carried[itemId] or 0) + amount
	end

	return carried
end

local function availableCarrySpaceForPlayer(player, state)
	local carried = getCombinedCarriedMap(player, state)
	return math.max(0, InventoryConfig.MAX_CARRIED_TOTAL - totalCount(carried))
end

local function itemUsesToolRepresentation(itemId)
	if not InventoryConfig.usesTool(itemId) then
		return false
	end
	return resolveToolTemplate(itemId) ~= nil
end

local function addStateCarriedItems(state, itemId, amount)
	local addAmount = clampAmountForItem(itemId, amount)
	if addAmount <= 0 then
		return 0
	end
	state.carried[itemId] = (state.carried[itemId] or 0) + addAmount
	return addAmount
end

local function removeStateCarriedItems(state, itemId, requestAmount)
	local amount = clampAmountForItem(itemId, requestAmount)
	if amount <= 0 then
		return 0
	end

	local have = clampAmountForItem(itemId, state.carried[itemId] or 0)
	if have <= 0 then
		return 0
	end

	local removed = math.min(have, amount)
	have -= removed
	if have > 0 then
		state.carried[itemId] = have
	else
		state.carried[itemId] = nil
	end
	return removed
end

resolveToolTemplate = function(itemId)
	local cachedTemplate = runtimeToolTemplatesByItemId[itemId]
	if cachedTemplate and cachedTemplate:IsA("Tool") then
		return cachedTemplate
	end

	local folders = {
		ServerStorage:FindFirstChild("Tools"),
		ReplicatedStorage:FindFirstChild("Tools"),
	}
	local wanted = string.lower(itemId)

	for _, folder in ipairs(folders) do
		if folder then
			local found = folder:FindFirstChild(itemId, true)
			if found and found:IsA("Tool") then
				return found
			end

			for _, descendant in ipairs(folder:GetDescendants()) do
				if descendant:IsA("Tool") then
					local attrItemId = descendant:GetAttribute("ItemId")
					if typeof(attrItemId) == "string" and string.lower(attrItemId) == wanted then
						return descendant
					end

					local attrInventoryItemId = descendant:GetAttribute("InventoryItemId")
					if typeof(attrInventoryItemId) == "string" and string.lower(attrInventoryItemId) == wanted then
						return descendant
					end

					if string.lower(descendant.Name) == wanted then
						return descendant
					end
				end
			end
		end
	end

	return nil
end

local pushUpdate -- forward declaration; assigned below

local function cacheToolTemplate(itemId, tool)
	if not tool or not tool:IsA("Tool") then
		return
	end

	local ok, cloned = pcall(function()
		return tool:Clone()
	end)
	if not ok or not cloned or not cloned:IsA("Tool") then
		return
	end

	cloned.Parent = nil
	runtimeToolTemplatesByItemId[itemId] = cloned
end

local function giveToolItem(player, itemId, amount)
	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 10)
	if not backpack then
		return 0
	end

	local giveAmount = math.min(clampAmountForItem(itemId, amount), availableCarrySpaceForPlayer(player))
	if giveAmount <= 0 then
		return 0
	end

	local template = resolveToolTemplate(itemId)
	if not template then
		return 0
	end

	local tool = template:Clone()

	tool:SetAttribute("ItemId", itemId)
	tool:SetAttribute("Amount", giveAmount)
	tool.Parent = backpack
	if itemId == BANDAGE_ITEM_ID then
		tool.Activated:Connect(function()
			local toolParent = tool.Parent
			local backpackRef = player:FindFirstChildOfClass("Backpack")
			local characterRef = player.Character
			if toolParent ~= backpackRef and toolParent ~= characterRef then
				return
			end

			local isDowned = player:GetAttribute("IsDowned") == true

			if isDowned then
				local amt = math.floor(tool:GetAttribute("Amount") or 1)
				if amt <= 1 then
					tool:Destroy()
				else
					tool:SetAttribute("Amount", amt - 1)
				end
				DownedService.reviveSelf(player)
			else
				local humanoid = characterRef and characterRef:FindFirstChildOfClass("Humanoid")
				if not humanoid or humanoid.Health <= 0 then return end
				if humanoid.Health >= humanoid.MaxHealth then return end

				local amt = math.floor(tool:GetAttribute("Amount") or 1)
				if amt <= 1 then
					tool:Destroy()
				else
					tool:SetAttribute("Amount", amt - 1)
				end
				humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + BANDAGE_HEAL_AMOUNT)
				pushUpdate(player)
			end
		end)
	end

	return giveAmount
end

local function addCarriedItem(player, itemId, amount)
	local state = getState(player)
	if not state then
		return 0
	end

	local addAmount = math.min(clampAmountForItem(itemId, amount), availableCarrySpaceForPlayer(player, state))
	if addAmount <= 0 then
		return 0
	end

	if itemUsesToolRepresentation(itemId) then
		return giveToolItem(player, itemId, addAmount)
	end

	local granted = addStateCarriedItems(state, itemId, addAmount)
	if granted > 0 then
		markDirty(player)
	end
	return granted
end

local function removeToolItems(player, itemId, requestAmount)
	local remaining = clampAmountForItem(itemId, requestAmount)
	if remaining <= 0 then
		return 0
	end

	local removed = 0
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if remaining <= 0 then
				break
			end
			if child:IsA("Tool") then
				local toolItemId = inferItemIdFromTool(child)
				if toolItemId == itemId then
					cacheToolTemplate(itemId, child)
					local toolAmount = clampAmountForItem(itemId, child:GetAttribute("Amount") or 1)
					if toolAmount <= 0 then
						toolAmount = 1
					end

					local take = math.min(toolAmount, remaining)
					removed += take
					remaining -= take

					if take >= toolAmount then
						child:Destroy()
					else
						child:SetAttribute("Amount", toolAmount - take)
					end
				end
			end
		end
	end

	return removed
end

local function removeCarriedItems(player, itemId, requestAmount)
	local state = getState(player)
	if not state then
		return 0
	end

	local amount = clampAmountForItem(itemId, requestAmount)
	if amount <= 0 then
		return 0
	end

	local removed = removeStateCarriedItems(state, itemId, amount)
	if removed > 0 then
		markDirty(player)
	end

	local remaining = amount - removed
	if remaining > 0 then
		removed += removeToolItems(player, itemId, remaining)
	end

	return removed
end

local function getSnapshot(player)
	local state = getState(player)
	if not state then
		return defaultData()
	end
	return {
		carried = getCombinedCarriedMap(player, state),
		safe = shallowCopyMap(state.safe),
	}
end

pushUpdate = function(player)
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

local function transferBetweenMaps(sourceMap, targetMap, itemId, requestAmount, maxTargetAddition)
	local amount = clampAmountForItem(itemId, requestAmount)
	if amount <= 0 then
		return 0
	end

	local sourceAmount = sourceMap[itemId] or 0
	if sourceAmount <= 0 then
		return 0
	end

	local moveAmount = math.min(amount, sourceAmount)
	if maxTargetAddition then
		moveAmount = math.min(moveAmount, math.max(0, maxTargetAddition))
	end
	if moveAmount <= 0 then
		return 0
	end

	sourceAmount -= moveAmount
	if sourceAmount > 0 then
		sourceMap[itemId] = sourceAmount
	else
		sourceMap[itemId] = nil
	end

	targetMap[itemId] = (targetMap[itemId] or 0) + moveAmount
	return moveAmount
end

local function savePlayer(player)
	local state = getState(player)
	if not state then
		return false
	end

	local payload = {
		carried = getCombinedCarriedMap(player, state),
		safe = shallowCopyMap(state.safe),
	}

	local key = keyForPlayer(player)
	for attempt = 1, 3 do
		local ok = pcall(function()
			inventoryStore:UpdateAsync(key, function()
				return payload
			end)
		end)
		if ok then
			isDirty[player.UserId] = nil
			return true
		end
		task.wait(attempt)
	end

	warn("Inventory save failed for", player.Name, player.UserId)
	return false
end

local function loadPlayer(player)
	local key = keyForPlayer(player)
	local data = nil

	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return inventoryStore:GetAsync(key)
		end)
		if ok then
			data = result
			break
		end
		task.wait(attempt)
	end

	playerData[player.UserId] = sanitizeData(data)

	local restoredCarried = shallowCopyMap(playerData[player.UserId].carried)
	for itemId, amount in pairs(restoredCarried) do
		if itemUsesToolRepresentation(itemId) then
			local granted = giveToolItem(player, itemId, amount)
			local remaining = amount - granted
			if remaining > 0 then
				playerData[player.UserId].carried[itemId] = remaining
			else
				playerData[player.UserId].carried[itemId] = nil
			end
		end
	end
	markDirty(player)
	savePlayer(player)

	pushUpdate(player)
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

local function _addToCarried(state, itemId, amount)
	local space = InventoryConfig.MAX_CARRIED_TOTAL - totalCount(state.carried)
	local addAmount = math.min(clampAmountForItem(itemId, amount), space)
	if addAmount <= 0 then
		return 0
	end
	state.carried[itemId] = (state.carried[itemId] or 0) + addAmount
	return addAmount
end

local function canUseCarriedItem(player, itemId)
	local useRule = InventoryConfig.getUseRule(itemId)
	if useRule == "requires_equipped_weapon" then
		local requiredWeaponItemId = InventoryConfig.getRequiredWeaponItemId(itemId)
		if requiredWeaponItemId and not playerHasToolItemId(player, requiredWeaponItemId) then
			return false
		end
	end
	return true
end

local function resolveSafePromptPart(safeInstance)
	if safeInstance:IsA("BasePart") then
		return safeInstance
	end

	if safeInstance:IsA("Model") then
		if safeInstance.PrimaryPart then
			return safeInstance.PrimaryPart
		end
		return safeInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function getSafeOwnerUserId(safeInstance)
	local ownedBy = safeOwnerByInstance[safeInstance]
	if typeof(ownedBy) == "number" and ownedBy > 0 then
		return ownedBy
	end

	local attributeValue = safeInstance:GetAttribute("owner")
	if typeof(attributeValue) == "number" and attributeValue > 0 then
		safeOwnerByInstance[safeInstance] = attributeValue
		return attributeValue
	end

	if typeof(attributeValue) == "string" then
		local asNumber = tonumber(attributeValue)
		if asNumber and asNumber > 0 then
			safeOwnerByInstance[safeInstance] = asNumber
			return asNumber
		end

		local targetName = string.lower(attributeValue)
		for _, candidate in ipairs(Players:GetPlayers()) do
			if string.lower(candidate.Name) == targetName then
				safeOwnerByInstance[safeInstance] = candidate.UserId
				return candidate.UserId
			end
		end
	end

	return nil
end

local function claimSafeOwnership(player, safeInstance)
	local existingOwnerUserId = getSafeOwnerUserId(safeInstance)
	if existingOwnerUserId and existingOwnerUserId ~= player.UserId then
		return false
	end

	safeOwnerByInstance[safeInstance] = player.UserId
	safeInstance:SetAttribute("owner", player.UserId)
	safeInstance:SetAttribute("OwnerName", player.Name)
	return true
end

local function grantSafeAccess(player, safeInstance)
	safeAccessUntil[player.UserId] = os.clock() + SAFE_ACCESS_SECONDS
	safeAccessTarget[player.UserId] = safeInstance
end

local function revokeSafeAccess(player)
	safeAccessUntil[player.UserId] = nil
	safeAccessTarget[player.UserId] = nil
end

local function _hasSafeAccess(player)
	local expiresAt = safeAccessUntil[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end

	local safeInstance = safeAccessTarget[player.UserId]
	if not safeInstance then
		return false
	end

	local ownerUserId = getSafeOwnerUserId(safeInstance)
	if ownerUserId ~= player.UserId then
		return false
	end

	return true
end

local function ensureSafePrompt(safeInstance)
	local promptPart = resolveSafePromptPart(safeInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("SafeOpenPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SafeOpenPrompt"
		prompt.ActionText = "Open Safe"
		prompt.ObjectText = "Safe"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end

	if safePromptConnections[safeInstance] then
		return
	end

	safePromptConnections[safeInstance] = prompt.Triggered:Connect(function(player)
		if not claimSafeOwnership(player, safeInstance) then
			sendNotice(player, "Safe is currently owned by another player")
			return
		end

		grantSafeAccess(player, safeInstance)
		pushUpdate(player)
		if remotes.safeOpened then
			remotes.safeOpened:FireClient(player, safeInstance.Name)
		end
	end)
end

local function ensureSafes()
	for _, safeInstance in ipairs(CollectionService:GetTagged(SAFE_TAG)) do
		ensureSafePrompt(safeInstance)
	end

	CollectionService:GetInstanceAddedSignal(SAFE_TAG):Connect(function(safeInstance)
		ensureSafePrompt(safeInstance)
	end)
end

local function releaseOwnedSafes(player)
	for safeInstance, ownerUserId in pairs(safeOwnerByInstance) do
		if ownerUserId == player.UserId then
			safeOwnerByInstance[safeInstance] = nil
			if safeInstance.Parent then
				safeInstance:SetAttribute("owner", 0)
				safeInstance:SetAttribute("OwnerName", "")
			end
		end
	end

	revokeSafeAccess(player)
end

local function createDropPart(itemId, amount, basePosition)
	local part = nil

	-- Try to use the tool's Handle for any item that has a tool template
	local template = resolveToolTemplate(itemId)
	if template then
		local handle = template:FindFirstChild("Handle") or template:FindFirstChildWhichIsA("BasePart", true)
		if handle and handle:IsA("BasePart") then
			part = handle:Clone()
			part.Name = InventoryConfig.getDisplayName(itemId)
			part.CanCollide = true
			part.CanTouch = true
			part.CanQuery = true
		end
	end

	if not part then
		part = Instance.new("Part")
		part.Name = InventoryConfig.getDisplayName(itemId)
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.SmoothPlastic
		part.Size = Vector3.new(1.2, 1.2, 1.2)
		part.Color = InventoryConfig.getDropColor(itemId)
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
	end

	part.Position = basePosition + Vector3.new(math.random(-5, 5), 3, math.random(-5, 5))
	part.Parent = workspace
	part:SetAttribute("ItemId", itemId)
	part:SetAttribute("Amount", amount)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick up"
	prompt.ObjectText = string.format("%s x%d", InventoryConfig.getDisplayName(itemId), amount)
	prompt.HoldDuration = PICKUP_HOLD_SECONDS
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	prompt.Triggered:Connect(function(player)
		if not getState(player) then
			return
		end
		if part:GetAttribute("Claimed") then
			return
		end
		part:SetAttribute("Claimed", true)

		local storedItemId = part:GetAttribute("ItemId")
		local storedAmount = clampAmount(part:GetAttribute("Amount"))
		if typeof(storedItemId) ~= "string" or storedAmount <= 0 then
			part:Destroy()
			return
		end

		local added = addCarriedItem(player, storedItemId, storedAmount)
		if added > 0 then
			if added == storedAmount then
				part:Destroy()
			else
				local remaining = storedAmount - added
				part:SetAttribute("Amount", remaining)
				prompt.ObjectText = string.format("%s x%d", InventoryConfig.getDisplayName(storedItemId), remaining)
				part:SetAttribute("Claimed", false)
			end
			pushUpdate(player)
		else
			part:SetAttribute("Claimed", false)
		end
	end)
end

local function dropItemStacks(player, itemId, amount)
	local basePosition = getDropPosition(player)
	if not basePosition then
		return
	end

	local remaining = clampAmount(amount)
	while remaining > 0 do
		local stack = math.min(remaining, MAX_DROP_STACK)
		createDropPart(itemId, stack, basePosition)
		remaining -= stack
	end
end

local function dropCarriedItem(player, itemId, amount)
	if not getState(player) then
		return 0
	end
	if not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local removed = removeCarriedItems(player, itemId, amount)
	if removed > 0 then
		dropItemStacks(player, itemId, removed)
		pushUpdate(player)
	end
	return removed
end

local function dropAllCarried(player)
	if not getState(player) then
		return
	end

	local state = getState(player)
	if not state then
		return
	end

	local carried = getCombinedCarriedMap(player, state)
	local hadDrops = false
	for itemId, amount in pairs(carried) do
		if amount > 0 then
			dropItemStacks(player, itemId, amount)
			hadDrops = true
		end
	end

	if hadDrops then
		for itemId, amount in pairs(carried) do
			removeCarriedItems(player, itemId, amount)
		end
		pushUpdate(player)
	end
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

local function applyPlayerState(targetPlayer, stateName)
	if typeof(stateName) ~= "string" then
		return false
	end

	local character = targetPlayer.Character
	if not character then
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid then
		return false
	end

	local key = string.lower(stateName)
	humanoid.PlatformStand = false
	if root then
		root.Anchored = false
	end

	if key == "normal" then
		humanoid.WalkSpeed = 16
		humanoid.JumpPower = 50
		humanoid.Health = humanoid.MaxHealth
		targetPlayer:SetAttribute("DevState", "normal")
		return true
	end

	if key == "injured" then
		humanoid.WalkSpeed = 10
		humanoid.JumpPower = 30
		humanoid.Health = math.min(humanoid.Health, 35)
		targetPlayer:SetAttribute("DevState", "injured")
		return true
	end

	if key == "downed" then
		humanoid.Health = 0
		targetPlayer:SetAttribute("DevState", "downed")
		return true
	end

	if key == "frozen" then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		if root then
			root.Anchored = true
		end
		targetPlayer:SetAttribute("DevState", "frozen")
		return true
	end

	if key == "kill" then
		targetPlayer:SetAttribute("ForceOfficialDeath", true)
		humanoid.Health = 0
		targetPlayer:SetAttribute("DevState", "killed")
		return true
	end

	return false
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	local itemId = payload.itemId
	local amount = clampAmount(payload.amount or 1)
	local state = getState(player)
	if not state then
		return
	end

	if action == "Deposit" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return
		end
		amount = clampAmountForItem(itemId, payload.amount or 1)
		local moved = removeCarriedItems(player, itemId, amount)
		if moved > 0 then
			state.safe[itemId] = (state.safe[itemId] or 0) + moved
			markDirty(player)
			pushUpdate(player)
			sendNotice(player, string.format("Deposited %s x%d", InventoryConfig.getDisplayName(itemId), moved))
		else
			sendNotice(player, "You do not have that item in inventory")
		end
		return
	end

	if action == "Withdraw" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return
		end
		amount = clampAmountForItem(itemId, payload.amount or 1)
		local moved = transferBetweenMaps(state.safe, {}, itemId, amount, availableCarrySpaceForPlayer(player, state))
		if moved > 0 then
			local granted = addCarriedItem(player, itemId, moved)
			if granted < moved then
				state.safe[itemId] = (state.safe[itemId] or 0) + (moved - granted)
			end
			markDirty(player)
			pushUpdate(player)
			if granted <= 0 then
				sendNotice(player, "Inventory full")
				return
			end
			if granted > 0 then
				sendNotice(player, string.format("Withdrew %s x%d", InventoryConfig.getDisplayName(itemId), granted))
			end
			if granted < moved then
				sendNotice(player, "Inventory full: partial withdraw")
			end
		else
			sendNotice(player, "No item available to withdraw")
		end
		return
	end

	if action == "CloseSafe" then
		revokeSafeAccess(player)
		return
	end

	if action == "DropItem" then
		if typeof(itemId) ~= "string" then
			return
		end
		dropCarriedItem(player, itemId, amount)
		return
	end

	if action == "DropAll" then
		dropAllCarried(player)
		return
	end

	if action == "ConsumeCarried" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return
		end
		if not canUseCarriedItem(player, itemId) then
			return
		end
		amount = clampAmountForItem(itemId, payload.amount or 1)
		local removed = removeCarriedItems(player, itemId, amount)
		if removed > 0 then
			pushUpdate(player)
		end
		return
	end

	if action == "DebugGrant" and (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) then
		local targetPlayer = resolveTargetPlayer(player, payload)
		if not getState(targetPlayer) then
			return
		end
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return
		end

		-- Spawn as a physical drop 3 studs in front of the target player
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

		local remaining = clampAmount(amount)
		while remaining > 0 do
			local stack = math.min(remaining, MAX_DROP_STACK)
			createDropPart(itemId, stack, spawnPos)
			remaining -= stack
		end
		return
	end

	if action == "DebugSetState" and (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) then
		local targetPlayer = resolveTargetPlayer(player, payload)
		if applyPlayerState(targetPlayer, payload.stateName) then
			pushUpdate(targetPlayer)
		end
		return
	end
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
			dropAllCarried(player)
		end)
	end

	if player.Character then
		onCharacter(player.Character)
	end
	deathConnections[player.UserId] = player.CharacterAdded:Connect(onCharacter)
end

local function createRemotes()
	local folder = ReplicatedStorage:FindFirstChild(InventoryRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = InventoryRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local getSnapshotRemote = folder:FindFirstChild(InventoryRemotes.GetSnapshot)
	if getSnapshotRemote and not getSnapshotRemote:IsA("RemoteFunction") then
		getSnapshotRemote:Destroy()
		getSnapshotRemote = nil
	end
	if not getSnapshotRemote then
		getSnapshotRemote = Instance.new("RemoteFunction")
		getSnapshotRemote.Name = InventoryRemotes.GetSnapshot
		getSnapshotRemote.Parent = folder
	end

	local actionRemote = folder:FindFirstChild(InventoryRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = InventoryRemotes.Action
		actionRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(InventoryRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = InventoryRemotes.Updated
		updatedRemote.Parent = folder
	end

	local safeOpenedRemote = folder:FindFirstChild(InventoryRemotes.SafeOpened)
	if safeOpenedRemote and not safeOpenedRemote:IsA("RemoteEvent") then
		safeOpenedRemote:Destroy()
		safeOpenedRemote = nil
	end
	if not safeOpenedRemote then
		safeOpenedRemote = Instance.new("RemoteEvent")
		safeOpenedRemote.Name = InventoryRemotes.SafeOpened
		safeOpenedRemote.Parent = folder
	end

	local noticeRemote = folder:FindFirstChild(InventoryRemotes.Notice)
	if noticeRemote and not noticeRemote:IsA("RemoteEvent") then
		noticeRemote:Destroy()
		noticeRemote = nil
	end
	if not noticeRemote then
		noticeRemote = Instance.new("RemoteEvent")
		noticeRemote.Name = InventoryRemotes.Notice
		noticeRemote.Parent = folder
	end

	remotes.getSnapshot = getSnapshotRemote
	remotes.action = actionRemote
	remotes.updated = updatedRemote
	remotes.safeOpened = safeOpenedRemote
	remotes.notice = noticeRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return getSnapshot(player)
	end
	actionRemote.OnServerEvent:Connect(handleAction)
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

function InventoryService.GetCarriedCount(player, itemId)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local state = getState(player)
	if not state then
		return 0
	end

	local carried = getCombinedCarriedMap(player, state)
	return clampAmountForItem(itemId, carried[itemId] or 0)
end

function InventoryService.TryConsumeCarried(player, itemId, amount)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return false
	end
	if not canUseCarriedItem(player, itemId) then
		return false
	end

	local requestAmount = clampAmountForItem(itemId, amount or 1)
	if requestAmount <= 0 then
		return false
	end

	local removed = removeCarriedItems(player, itemId, requestAmount)
	if removed <= 0 then
		return false
	end

	pushUpdate(player)
	return removed >= requestAmount
end

function InventoryService.Init()
	createRemotes()
	ensureSafes()

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
		hookCharacter(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		savePlayer(player)
		releaseOwnedSafes(player)
		if deathConnections[player.UserId] then
			deathConnections[player.UserId]:Disconnect()
			deathConnections[player.UserId] = nil
		end
		playerData[player.UserId] = nil
		isDirty[player.UserId] = nil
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

return InventoryService
