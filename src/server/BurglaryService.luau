local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)
local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local InventoryService = require(script.Parent.InventoryService)
local MoneyService = require(script.Parent.MoneyService)
local JobService = require(script.Parent.JobService)

local BurglaryService = {}

local doorPromptConnections = {}
local safePromptConnections = {}
local registerPromptConnections = {}
local pickpocketPromptConnections = {}
local openDoorScriptConnections = {}

local houseAccessByUserId = {}
local doorCooldownByPart = {}
local safeCooldownByPart = {}
local registerCooldownByPart = {}
local pickpocketCooldownByPair = {}
local openDoorBreachedByScript = {}
local registerRefillLoopStarted = false

local ATTR_REGISTER_MONEY = "RegisterMoney"
local ATTR_REGISTER_MAX_MONEY = "RegisterMaxMoney"

local function now()
	return os.clock()
end

local function cleanupPlayer(player)
	houseAccessByUserId[player.UserId] = nil
	pickpocketPromptConnections[player.UserId] = nil

	-- Clean up pickpocket cooldowns involving this player
	local keysToRemove = {}
	for key, _ in pairs(pickpocketCooldownByPair) do
		if string.find(key, "_" .. player.UserId) or string.find(key, player.UserId .. "_") then
			table.insert(keysToRemove, key)
		end
	end
	for _, key in ipairs(keysToRemove) do
		pickpocketCooldownByPair[key] = nil
	end
end

local function normalizeHouseId(raw)
	if typeof(raw) == "string" and raw ~= "" then
		return raw
	end
	if typeof(raw) == "number" then
		return tostring(math.floor(raw))
	end
	return nil
end

local function findAncestorHouseId(instance)
	local current = instance
	while current do
		local byAttr = normalizeHouseId(current:GetAttribute("BurglaryHouseId"))
		if byAttr then
			return byAttr
		end
		if current:IsA("Model") and current:GetAttribute("IsBurglaryHouse") == true then
			return current.Name
		end
		current = current.Parent
	end
	return nil
end

local function getAreaType(instance)
	local attr = instance:GetAttribute("BurglaryAreaType")
	if typeof(attr) == "string" then
		return BurglaryConfig.normalizeAreaType(attr)
	end
	local fallback = instance:GetAttribute("AreaType")
	if typeof(fallback) == "string" then
		return BurglaryConfig.normalizeAreaType(fallback)
	end
	return "low"
end

local function getTheftJobId()
	if JobConfig.isValidJob("thief") then
		return "thief"
	end
	return "burglary"
end

local function getTheftTreeDisplayName()
	local theftJobId = getTheftJobId()
	if theftJobId == "thief" then
		return "Thief"
	end
	return "Burglary"
end

local function getJobTier(jobId)
	for index, configuredJobId in ipairs(JobConfig.JobOrder) do
		if configuredJobId == jobId then
			return index
		end
	end
	return 0
end

local function hasRequiredTheftTier(player)
	local activeJobId = JobService.GetJobId(player)
	local requiredJobId = getTheftJobId()
	return getJobTier(activeJobId) >= getJobTier(requiredJobId)
end

local function hasAreaAccess(player, instance)
	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(player, theftJobId)
	local areaType = getAreaType(instance)
	if not hasRequiredTheftTier(player) then
		return false, areaType, level, "inactive_job"
	end
	return level >= BurglaryConfig.getAreaUnlockLevel(areaType), areaType, level, "level_locked"
end

local function hasHouseAccess(player, houseId)
	local byHouse = houseAccessByUserId[player.UserId]
	if not byHouse or not houseId then
		return false
	end
	local expiresAt = byHouse[houseId]
	return typeof(expiresAt) == "number" and now() <= expiresAt
end

local function requiresPurchaseClaim(instance)
	local current = instance
	while current do
		if current:GetAttribute("RequirePurchaseForOwnership") == true then
			return true
		end
		current = current.Parent
	end
	return false
end

local function grantHouseAccess(player, houseId)
	if not houseId then
		return
	end
	if not houseAccessByUserId[player.UserId] then
		houseAccessByUserId[player.UserId] = {}
	end
	houseAccessByUserId[player.UserId][houseId] = now() + BurglaryConfig.HOUSE_ACCESS_SECONDS
end

local function isOnCooldown(map, key)
	local expiresAt = map[key]
	if typeof(expiresAt) ~= "number" then
		return false
	end
	return now() < expiresAt
end

local function setCooldown(map, key, seconds)
	map[key] = now() + seconds
end

local function getPromptPart(instance)
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		if instance.PrimaryPart then
			return instance.PrimaryPart
		end
		return instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local getConfiguredOwnerUserId

local function hasAncestorTag(instance, tagName)
	local current = instance
	while current do
		if CollectionService:HasTag(current, tagName) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function findOwnedDoorUserId(instance)
	if hasAncestorTag(instance, BurglaryConfig.Tags.TestDoor) then
		return nil
	end

	local current = instance
	while current do
		local ownerUserId = getConfiguredOwnerUserId(current)
		if ownerUserId then
			return ownerUserId
		end
		current = current.Parent
	end
	return nil
end

local function resolvePromptPartForDoorScript(scriptInstance)
	local parent = scriptInstance.Parent
	if not parent then
		return nil
	end

	local direct = parent:FindFirstChild("Base")
	if direct and direct:IsA("BasePart") then
		return direct
	end

	return parent:FindFirstChildWhichIsA("BasePart", true)
end

local function disableTaggedOpenDoorPrompts(scope)
	if not scope then
		return
	end

	for _, descendant in ipairs(scope:GetDescendants()) do
		if descendant:IsA("ProximityPrompt") and CollectionService:HasTag(descendant, BurglaryConfig.Tags.OpenDoorPrompt) then
			descendant.Enabled = false
		end
	end
end

local function findTaggedOpenDoorScript(instance)
	local current = instance
	while current do
		for _, descendant in ipairs(current:GetDescendants()) do
			if descendant:IsA("Script") and CollectionService:HasTag(descendant, BurglaryConfig.Tags.OpenDoorScript) then
				return descendant
			end
		end
		current = current.Parent
	end
	return nil
end

local function findTaggedOpenDoorPrompts(instance)
	local current = instance
	while current do
		local matches = {}
		for _, descendant in ipairs(current:GetDescendants()) do
			if descendant:IsA("ProximityPrompt") and CollectionService:HasTag(descendant, BurglaryConfig.Tags.OpenDoorPrompt) then
				table.insert(matches, descendant)
			end
		end
		if #matches > 0 then
			return matches
		end
		current = current.Parent
	end
	return {}
end

local function findTaggedOpenDoorScripts(instance)
	local current = instance
	while current do
		local matches = {}
		for _, descendant in ipairs(current:GetDescendants()) do
			if descendant:IsA("Script") and CollectionService:HasTag(descendant, BurglaryConfig.Tags.OpenDoorScript) then
				table.insert(matches, descendant)
			end
		end
		if #matches > 0 then
			return matches
		end
		current = current.Parent
	end
	return {}
end

local function markDoorBreachedFromInstance(instance, breacherUserId)
	if typeof(breacherUserId) ~= "number" or breacherUserId <= 0 then
		return
	end

	for _, scriptInstance in ipairs(findTaggedOpenDoorScripts(instance)) do
		openDoorBreachedByScript[scriptInstance] = breacherUserId
	end
end

local function setTaggedOpenDoorPromptsEnabled(instance, enabled)
	for _, prompt in ipairs(findTaggedOpenDoorPrompts(instance)) do
		prompt.Enabled = enabled
	end
end

local function setBurglaryDoorPromptEnabled(instance, enabled)
	local current = instance
	while current do
		local foundAny = false
		for _, descendant in ipairs(current:GetDescendants()) do
			if descendant:IsA("ProximityPrompt") and descendant.Name == "BurglaryDoorPrompt" then
				descendant.Enabled = enabled
				if enabled then
					descendant.ActionText = "Pick Lock"
				end
				foundAny = true
			end
		end
		if foundAny then
			return
		end
		current = current.Parent
	end
end

local function setNonBurglaryDoorPromptsEnabled(instance, enabled)
	local current = instance
	while current do
		local foundAny = false
		for _, descendant in ipairs(current:GetDescendants()) do
			if descendant:IsA("ProximityPrompt") and descendant.Name ~= "BurglaryDoorPrompt" then
				descendant.Enabled = enabled
				foundAny = true
			end
		end
		if foundAny then
			return
		end
		current = current.Parent
	end
end

local function openBreachedDoorsFromInstance(instance)
	setBurglaryDoorPromptEnabled(instance, false)
	setTaggedOpenDoorPromptsEnabled(instance, true)
end

local function syncDoorPromptMode(instance)
	local isTestDoor = hasAncestorTag(instance, BurglaryConfig.Tags.TestDoor)
	local ownerUserId = findOwnedDoorUserId(instance)

	if isTestDoor then
		setTaggedOpenDoorPromptsEnabled(instance, false)
		setBurglaryDoorPromptEnabled(instance, true)
		return
	end

	if ownerUserId then
		setTaggedOpenDoorPromptsEnabled(instance, true)
		setBurglaryDoorPromptEnabled(instance, false)
		return
	end

	setTaggedOpenDoorPromptsEnabled(instance, false)
	setBurglaryDoorPromptEnabled(instance, true)
end

local function revokeHouseAccessForOthers(houseId, ownerUserId)
	if not houseId then
		return
	end

	for userId, byHouse in pairs(houseAccessByUserId) do
		if userId ~= ownerUserId and typeof(byHouse) == "table" then
			byHouse[houseId] = nil
		end
	end
end

local function ensureOwnedDoorScript(scriptInstance)
	if not scriptInstance:IsA("Script") then
		return
	end

	syncDoorPromptMode(scriptInstance)

	if openDoorScriptConnections[scriptInstance] then
		return
	end

	local prompts = findTaggedOpenDoorPrompts(scriptInstance)
	if #prompts == 0 then
		return
	end

	local connections = {}
	for _, prompt in ipairs(prompts) do
		table.insert(connections, prompt.Triggered:Connect(function(player)
			local ownerUser = findOwnedDoorUserId(scriptInstance)
			if not ownerUser or player.UserId ~= ownerUser then
				return
			end

			local actionTextLower = string.lower(prompt.ActionText or "")
			local wasCloseAction = string.find(actionTextLower, "close", 1, true) ~= nil
			if not wasCloseAction then
				return
			end

			task.defer(function()
				openDoorBreachedByScript[scriptInstance] = nil
				local houseId = findAncestorHouseId(scriptInstance)
				revokeHouseAccessForOthers(houseId, ownerUser)
				syncDoorPromptMode(scriptInstance)
			end)
		end))
	end

	openDoorScriptConnections[scriptInstance] = connections
end

local function applyBurglaryPayoutBonus(player, amount)
	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(player, theftJobId)
	local bonusPercent = JobConfig.getPayoutBonusPercent(theftJobId, level)
	return math.max(0, math.floor((amount * (1 + (bonusPercent / 100))) + 0.5)), bonusPercent
end

local function sumStolenMap(stolen)
	local total = 0
	for _, amount in pairs(stolen) do
		total += amount
	end
	return total
end

local function isLockpickEquipped(player)
	local character = player.Character
	if not character then
		return false
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local itemId = child:GetAttribute("ItemId")
				or child:GetAttribute("InventoryItemId")
			if typeof(itemId) == "string" and string.lower(itemId) == string.lower(BurglaryConfig.LOCKPICK_ITEM_ID) then
				return true
			end
			if string.lower(child.Name) == string.lower(BurglaryConfig.LOCKPICK_ITEM_ID) then
				return true
			end
		end
	end

	return false
end

local function consumeLockpick(player)
	local theftJobId = getTheftJobId()
	if not hasRequiredTheftTier(player) then
		return false, string.format("Need %s tier or higher to lockpick and steal", getTheftTreeDisplayName())
	end

	local level = JobService.GetJobLevel(player, theftJobId)
	local unlockLevel = BurglaryConfig.LOCKPICK_UNLOCK_LEVEL or 1
	if level < unlockLevel then
		return false, string.format("Unlock %s level %d to use lockpicks", getTheftTreeDisplayName(), unlockLevel)
	end

	if InventoryService.GetCarriedCount(player, BurglaryConfig.LOCKPICK_ITEM_ID) <= 0 then
		return false, "You need a lockpick"
	end

	if not isLockpickEquipped(player) then
		return false, "Equip your lockpick first"
	end

	if not InventoryService.TryConsumeCarried(player, BurglaryConfig.LOCKPICK_ITEM_ID, 1) then
		return false, "You need a lockpick"
	end

	return true, nil
end

local function rollBurglaryActionSuccess(player, actionType, areaType)
	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(player, theftJobId)
	local successChance = BurglaryConfig.getActionSuccessChance(actionType, areaType, level)
	local seed = math.floor(now() * 1000) + player.UserId + #tostring(actionType)
	local randomSource = Random.new(seed)
	return randomSource:NextNumber() <= successChance, successChance
end

local function computeRegisterMaxMoney(areaType)
	local range = BurglaryConfig.getCashRange(areaType)
	local multiplied = range.max * BurglaryConfig.REGISTER_MAX_MONEY_MULTIPLIER
	return math.max(range.max, math.floor(multiplied + 0.5))
end

local function initializeRegisterMoney(registerInstance, areaType)
	local maxMoney = registerInstance:GetAttribute(ATTR_REGISTER_MAX_MONEY)
	if typeof(maxMoney) ~= "number" or maxMoney <= 0 then
		maxMoney = computeRegisterMaxMoney(areaType)
		registerInstance:SetAttribute(ATTR_REGISTER_MAX_MONEY, maxMoney)
	end

	local currentMoney = registerInstance:GetAttribute(ATTR_REGISTER_MONEY)
	if typeof(currentMoney) ~= "number" or currentMoney < 0 then
		currentMoney = math.floor(maxMoney * BurglaryConfig.REGISTER_STARTING_FILL_FRACTION + 0.5)
		registerInstance:SetAttribute(ATTR_REGISTER_MONEY, currentMoney)
	end

	if currentMoney > maxMoney then
		currentMoney = maxMoney
		registerInstance:SetAttribute(ATTR_REGISTER_MONEY, currentMoney)
	end

	return currentMoney, maxMoney
end

local function getRegisterMoney(registerInstance, areaType)
	local currentMoney, _ = initializeRegisterMoney(registerInstance, areaType)
	return currentMoney
end

local function takeRegisterMoney(registerInstance, areaType)
	local currentMoney, _ = initializeRegisterMoney(registerInstance, areaType)
	if currentMoney <= 0 then
		return 0
	end

	local range = BurglaryConfig.getCashRange(areaType)
	local wanted = math.random(range.min, range.max)
	local taken = math.min(currentMoney, wanted)
	registerInstance:SetAttribute(ATTR_REGISTER_MONEY, currentMoney - taken)
	return taken
end

local function refillRegisterMoney(registerInstance)
	if not registerInstance or not registerInstance.Parent then
		return
	end

	local areaType = getAreaType(registerInstance)
	local currentMoney, maxMoney = initializeRegisterMoney(registerInstance, areaType)
	if currentMoney >= maxMoney then
		return
	end

	local range = BurglaryConfig.getCashRange(areaType)
	local refillAmount = math.max(1, math.floor(range.max * BurglaryConfig.REGISTER_REFILL_FRACTION + 0.5))
	local nextValue = math.min(maxMoney, currentMoney + refillAmount)
	registerInstance:SetAttribute(ATTR_REGISTER_MONEY, nextValue)
end

local function showRegisterEmptyPrompt(registerInstance)
	local promptPart = getPromptPart(registerInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("BurglaryRegisterPrompt")
	if not prompt or not prompt:IsA("ProximityPrompt") then
		return
	end

	prompt.ActionText = "Empty"
	task.delay(1.0, function()
		if prompt.Parent then
			prompt.ActionText = "Rob Register"
		end
	end)
end

local function showPromptFailure(instance, promptName, defaultActionText, failureText)
	local promptPart = getPromptPart(instance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild(promptName)
	if not prompt or not prompt:IsA("ProximityPrompt") then
		return
	end

	prompt.ActionText = failureText
	task.delay(1.0, function()
		if prompt.Parent then
			prompt.ActionText = defaultActionText
		end
	end)
end

local function startRegisterRefillLoop()
	if registerRefillLoopStarted then
		return
	end
	registerRefillLoopStarted = true

	task.spawn(function()
		while true do
			task.wait(BurglaryConfig.REGISTER_REFILL_SECONDS)
			for registerInstance, connection in pairs(registerPromptConnections) do
				if not registerInstance or not registerInstance.Parent then
					if connection then
						connection:Disconnect()
					end
					registerPromptConnections[registerInstance] = nil
				else
					refillRegisterMoney(registerInstance)
				end
			end
		end
	end)
end

getConfiguredOwnerUserId = function(instance)
	local attr = instance:GetAttribute("owner")
	if typeof(attr) == "number" and attr > 0 then
		return attr
	end
	if typeof(attr) == "string" then
		local asNumber = tonumber(attr)
		if asNumber and asNumber > 0 then
			return asNumber
		end

		local wantedName = string.lower(attr)
		for _, candidate in ipairs(Players:GetPlayers()) do
			if string.lower(candidate.Name) == wantedName then
				return candidate.UserId
			end
		end
	end

	local fallback = instance:GetAttribute("OwnerUserId")
	if typeof(fallback) == "number" and fallback > 0 then
		return fallback
	end
	if typeof(fallback) == "string" then
		local asNumber = tonumber(fallback)
		if asNumber and asNumber > 0 then
			return asNumber
		end
	end

	local ownerName = instance:GetAttribute("OwnerName")
	if typeof(ownerName) == "string" and ownerName ~= "" then
		local wantedName = string.lower(ownerName)
		for _, candidate in ipairs(Players:GetPlayers()) do
			if string.lower(candidate.Name) == wantedName then
				return candidate.UserId
			end
		end
	end

	return nil
end

local function getSafeOwnerUserId(safeInstance)
	if CollectionService:HasTag(safeInstance, BurglaryConfig.Tags.TestSafe) then
		return BurglaryConfig.TEST_SAFE_OWNER_USER_ID or 123456789
	end
	return getConfiguredOwnerUserId(safeInstance)
end

local function getPickpocketCooldownKey(pickpocker, victim)
	return string.format("%d_%d", pickpocker.UserId, victim.UserId)
end

local function shouldEnablePickpocketPrompt(victimPlayer)
	if not victimPlayer or not victimPlayer.Parent then
		return false
	end
	if victimPlayer:GetAttribute("IsDowned") == true then
		return false
	end
	return true
end

local function updatePickpocketPrompt(victimPlayer, prompt)
	if not prompt then
		return
	end
	prompt.ObjectText = victimPlayer.Name
	prompt.Enabled = shouldEnablePickpocketPrompt(victimPlayer)
end

local function tryPickpocket(pickpocker, victim)
	-- Check if victim is still in game
	if not victim or not victim.Parent then
		return
	end

	if not hasRequiredTheftTier(pickpocker) then
		InventoryService.SendNotice(pickpocker, string.format("Need %s tier or higher to steal", getTheftTreeDisplayName()))
		return
	end

	-- Check if pickpocker has minimum level
	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(pickpocker, theftJobId)
	if level < BurglaryConfig.PICKPOCKET_UNLOCK_LEVEL then
		InventoryService.SendNotice(pickpocker, string.format("Need %s level %d to pickpocket", getTheftTreeDisplayName(), BurglaryConfig.PICKPOCKET_UNLOCK_LEVEL))
		return
	end

	-- Check cooldown (per victim pair)
	local cooldownKey = getPickpocketCooldownKey(pickpocker, victim)
	if isOnCooldown(pickpocketCooldownByPair, cooldownKey) then
		return
	end

	-- Determine success (65% base rate)
	local successRoll = math.random()
	local success = successRoll <= BurglaryConfig.PICKPOCKET_SUCCESS_RATE

	setCooldown(pickpocketCooldownByPair, cooldownKey, BurglaryConfig.PICKPOCKET_COOLDOWN_SECONDS)

	if success then
		-- Steal random items from victim (up to PICKPOCKET_MAX_ITEMS types)
		local victimCarried = InventoryService.GetCarried(victim)
		local victimItems = {}
		local itemCount = 0

		for itemId, amount in pairs(victimCarried) do
			if amount > 0 then
				table.insert(victimItems, itemId)
				itemCount += 1
			end
		end

		if itemCount > 0 then
			-- Shuffle and pick random items
			for i = 1, math.random(1, math.min(BurglaryConfig.PICKPOCKET_MAX_ITEMS, itemCount)) do
				if #victimItems == 0 then
					break
				end
				local randomIdx = math.random(1, #victimItems)
				local itemId = table.remove(victimItems, randomIdx)
				local victimAmount = victimCarried[itemId] or 0

				if victimAmount > 0 then
					-- Steal 1 to 3 of this item
					local stealAmount = math.random(1, math.min(3, victimAmount))
					InventoryService.TryConsumeCarried(victim, itemId, stealAmount)
					InventoryService.AddCarried(pickpocker, itemId, stealAmount)
				end
			end
		end

		-- Steal cash from victim wallet  
		local range = BurglaryConfig.PICKPOCKET_CASH_RANGE
		local cashSteal = Random.new(math.floor(now() * 1000) + pickpocker.UserId + victim.UserId):NextInteger(range.min, range.max)
		local victimSnapshot = MoneyService.GetSnapshot(victim)
		local actualCash = math.min(cashSteal, victimSnapshot.walletMoney)

		if actualCash > 0 then
			MoneyService.RemoveMoney(victim, actualCash, "wallet")
			local stolen, _ = applyBurglaryPayoutBonus(pickpocker, actualCash)
			MoneyService.AddMoney(pickpocker, stolen)
		end

		-- Award XP and bonus
		JobService.AddXp(pickpocker, theftJobId, BurglaryConfig.XP.Pickpocket)
	end
	-- Failure: cooldown applied but no items/cash stolen
end

local function lootDoor(player, houseInstance)
	if not hasAncestorTag(houseInstance, BurglaryConfig.Tags.TestDoor) then
		local claimedOwner = getConfiguredOwnerUserId(houseInstance)
		if not claimedOwner then
			return
		end
	end

	local ownerUserId = getConfiguredOwnerUserId(houseInstance)
	if ownerUserId == player.UserId then
		local houseId = findAncestorHouseId(houseInstance) or houseInstance.Name
		grantHouseAccess(player, houseId)
		return
	end

	if isOnCooldown(doorCooldownByPart, houseInstance) then
		return
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, houseInstance)
	if not hasAccess then
		local reason
		if accessReason == "inactive_job" then
			reason = string.format("Need %s tier or higher to lockpick and steal", getTheftTreeDisplayName())
		else
			local requiredLevel = BurglaryConfig.getAreaUnlockLevel(areaType)
			reason = string.format("Need %s level %d to lockpick here", getTheftTreeDisplayName(), requiredLevel)
		end
		InventoryService.SendNotice(player, reason)
		showPromptFailure(houseInstance, "BurglaryDoorPrompt", "Pick Lock", reason)
		return
	end

	local consumed, consumeReason = consumeLockpick(player)
	if not consumed then
		local reason = consumeReason or "You need a lockpick"
		InventoryService.SendNotice(player, reason)
		showPromptFailure(houseInstance, "BurglaryDoorPrompt", "Pick Lock", reason)
		return
	end

	local succeeded, successChance = rollBurglaryActionSuccess(player, "door", areaType)
	if not succeeded then
		setCooldown(doorCooldownByPart, houseInstance, BurglaryConfig.DOOR_COOLDOWN_SECONDS)
		local failText = string.format("Lockpick failed (%.0f%% success)", successChance * 100)
		InventoryService.SendNotice(player, failText)
		showPromptFailure(houseInstance, "BurglaryDoorPrompt", "Pick Lock", "Failed")
		return
	end

	setCooldown(doorCooldownByPart, houseInstance, BurglaryConfig.DOOR_COOLDOWN_SECONDS)
	local houseId = findAncestorHouseId(houseInstance) or houseInstance.Name
	grantHouseAccess(player, houseId)

	markDoorBreachedFromInstance(houseInstance, player.UserId)
	openBreachedDoorsFromInstance(houseInstance)

	JobService.AddXp(player, getTheftJobId(), BurglaryConfig.XP.LockpickHouse)
end

local function lootSafe(player, safeInstance)
	if isOnCooldown(safeCooldownByPart, safeInstance) then
		return
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, safeInstance)
	if not hasAccess then
		local reason
		if accessReason == "inactive_job" then
			reason = string.format("Need %s tier or higher to lockpick and steal", getTheftTreeDisplayName())
		else
			local requiredLevel = BurglaryConfig.getAreaUnlockLevel(areaType)
			reason = string.format("Need %s level %d to lockpick here", getTheftTreeDisplayName(), requiredLevel)
		end
		InventoryService.SendNotice(player, reason)
		showPromptFailure(safeInstance, "BurglarySafePrompt", "Rob Safe", reason)
		return
	end

	local houseId = findAncestorHouseId(safeInstance)
	if houseId and not hasHouseAccess(player, houseId) then
		return
	end

	local ownerUserId = getSafeOwnerUserId(safeInstance)
	if not ownerUserId then
		InventoryService.SendNotice(player, "This safe has no owner")
		return
	end

	local consumed, consumeReason = consumeLockpick(player)
	if not consumed then
		local reason = consumeReason or "You need a lockpick"
		InventoryService.SendNotice(player, reason)
		showPromptFailure(safeInstance, "BurglarySafePrompt", "Rob Safe", reason)
		return
	end

	local succeeded, successChance = rollBurglaryActionSuccess(player, "safe", areaType)
	if not succeeded then
		setCooldown(safeCooldownByPart, safeInstance, BurglaryConfig.SAFE_COOLDOWN_SECONDS)
		local failText = string.format("Safe crack failed (%.0f%% success)", successChance * 100)
		InventoryService.SendNotice(player, failText)
		showPromptFailure(safeInstance, "BurglarySafePrompt", "Rob Safe", "Failed")
		return
	end

	setCooldown(safeCooldownByPart, safeInstance, BurglaryConfig.SAFE_COOLDOWN_SECONDS)

	local success, reason, stolen = InventoryService.StealFromSafeOwner(player, ownerUserId, BurglaryConfig.SAFE_MAX_ITEM_TYPES_STOLEN)
	if success then
		local totalStacks = sumStolenMap(stolen)
		if totalStacks > 0 then
			JobService.AddXp(player, getTheftJobId(), BurglaryConfig.XP.LootSafe)
		end
	elseif typeof(reason) == "string" and reason ~= "" and reason ~= "Safe is empty" then
		InventoryService.SendNotice(player, reason)
	end

	InventoryService.OpenSafeForPlayer(player, safeInstance, BurglaryConfig.SAFE_BURGLAR_OPEN_SECONDS)
end

local function lootRegister(player, registerInstance)
	if isOnCooldown(registerCooldownByPart, registerInstance) then
		return
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, registerInstance)
	if not hasAccess then
		local reason
		if accessReason == "inactive_job" then
			reason = string.format("Need %s tier or higher to lockpick and steal", getTheftTreeDisplayName())
		else
			local requiredLevel = BurglaryConfig.getAreaUnlockLevel(areaType)
			reason = string.format("Need %s level %d to lockpick here", getTheftTreeDisplayName(), requiredLevel)
		end
		InventoryService.SendNotice(player, reason)
		showPromptFailure(registerInstance, "BurglaryRegisterPrompt", "Rob Register", reason)
		return
	end

	local houseId = findAncestorHouseId(registerInstance)
	if houseId and not hasHouseAccess(player, houseId) then
		return
	end

	local availableMoney = getRegisterMoney(registerInstance, areaType)
	if availableMoney <= 0 then
		showRegisterEmptyPrompt(registerInstance)
		return
	end

	local consumed, consumeReason = consumeLockpick(player)
	if not consumed then
		local reason = consumeReason or "You need a lockpick"
		InventoryService.SendNotice(player, reason)
		showPromptFailure(registerInstance, "BurglaryRegisterPrompt", "Rob Register", reason)
		return
	end

	local succeeded, successChance = rollBurglaryActionSuccess(player, "register", areaType)
	if not succeeded then
		setCooldown(registerCooldownByPart, registerInstance, BurglaryConfig.REGISTER_COOLDOWN_SECONDS)
		local failText = string.format("Register crack failed (%.0f%% success)", successChance * 100)
		InventoryService.SendNotice(player, failText)
		showPromptFailure(registerInstance, "BurglaryRegisterPrompt", "Rob Register", "Failed")
		return
	end

	setCooldown(registerCooldownByPart, registerInstance, BurglaryConfig.REGISTER_COOLDOWN_SECONDS)

	local baseRoll = takeRegisterMoney(registerInstance, areaType)
	if baseRoll <= 0 then
		return
	end
	local payout = applyBurglaryPayoutBonus(player, baseRoll)
	MoneyService.AddMoney(player, payout)
	JobService.AddXp(player, getTheftJobId(), BurglaryConfig.XP.LootRegister)
end

local function ensureDoorPrompt(doorInstance)
	local promptPart = getPromptPart(doorInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("BurglaryDoorPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "BurglaryDoorPrompt"
		prompt.ActionText = "Pick Lock"
		prompt.ObjectText = "House Door"
		prompt.HoldDuration = 1.2
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end

	if hasAncestorTag(doorInstance, BurglaryConfig.Tags.TestDoor) then
		setNonBurglaryDoorPromptsEnabled(doorInstance, false)
	end

	if doorPromptConnections[doorInstance] then
		return
	end

	doorPromptConnections[doorInstance] = prompt.Triggered:Connect(function(player)
		lootDoor(player, doorInstance)
	end)
end

local function ensureSafePrompt(safeInstance)
	local promptPart = getPromptPart(safeInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("BurglarySafePrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "BurglarySafePrompt"
		prompt.ActionText = "Rob Safe"
		prompt.ObjectText = "Safe"
		prompt.HoldDuration = 1.6
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end

	if safePromptConnections[safeInstance] then
		return
	end

	safePromptConnections[safeInstance] = prompt.Triggered:Connect(function(player)
		lootSafe(player, safeInstance)
	end)
end

local function ensureRegisterPrompt(registerInstance)
	local promptPart = getPromptPart(registerInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("BurglaryRegisterPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "BurglaryRegisterPrompt"
		prompt.ActionText = "Rob Register"
		prompt.ObjectText = "Cash Register"
		prompt.HoldDuration = 1.3
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end

	initializeRegisterMoney(registerInstance, getAreaType(registerInstance))

	if registerPromptConnections[registerInstance] then
		return
	end

	registerPromptConnections[registerInstance] = prompt.Triggered:Connect(function(player)
		lootRegister(player, registerInstance)
	end)
end

local function ensureBurglaryDoors()
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.Door)) do
		ensureDoorPrompt(instance)
	end
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.TestDoor)) do
		ensureDoorPrompt(instance)
	end

	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.Door):Connect(function(instance)
		ensureDoorPrompt(instance)
	end)
	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.TestDoor):Connect(function(instance)
		ensureDoorPrompt(instance)
	end)

	for _, descendant in ipairs(workspace:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant:GetAttribute("IsBurglaryDoor") == true then
			ensureDoorPrompt(descendant)
		end
	end
end

local function ensureBurglarySafes()
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.Safe)) do
		ensureSafePrompt(instance)
	end
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.TestSafe)) do
		ensureSafePrompt(instance)
	end

	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.Safe):Connect(function(instance)
		ensureSafePrompt(instance)
	end)
	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.TestSafe):Connect(function(instance)
		ensureSafePrompt(instance)
	end)
end

local function ensureCashRegisters()
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.Register)) do
		ensureRegisterPrompt(instance)
	end

	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.Register):Connect(function(instance)
		ensureRegisterPrompt(instance)
	end)

	for _, descendant in ipairs(workspace:GetDescendants()) do
		if descendant:IsA("BasePart") then
			local lowerName = string.lower(descendant.Name)
			if descendant:GetAttribute("IsCashRegister") == true or lowerName == "cashregister" or lowerName == "register" then
				ensureRegisterPrompt(descendant)
			end
		end
	end
end

local function ensurePickpocketPrompt(victimPlayer)
	if not victimPlayer or not victimPlayer.Character then
		return
	end

	local humanoidRootPart = victimPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not humanoidRootPart then
		return
	end

	local prompt = humanoidRootPart:FindFirstChild("PickpocketPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "PickpocketPrompt"
		prompt.ActionText = "Pickpocket"
		prompt.ObjectText = victimPlayer.Name
		prompt.HoldDuration = 1.5
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = true
		prompt.Parent = humanoidRootPart
	end

	updatePickpocketPrompt(victimPlayer, prompt)

	local connKey = victimPlayer.UserId
	if pickpocketPromptConnections[connKey] then
		pickpocketPromptConnections[connKey]:Disconnect()
		pickpocketPromptConnections[connKey] = nil
	end

	pickpocketPromptConnections[connKey] = prompt.Triggered:Connect(function(pickpocker)
		if pickpocker ~= victimPlayer then
			tryPickpocket(pickpocker, victimPlayer)
		end
	end)

	victimPlayer:GetAttributeChangedSignal("IsDowned"):Connect(function()
		updatePickpocketPrompt(victimPlayer, prompt)
	end)
end

local function setupPickpocketForPlayer(player)
	player.CharacterAdded:Connect(function()
		task.wait(0.1)
		ensurePickpocketPrompt(player)
	end)

	if player.Character then
		ensurePickpocketPrompt(player)
	end
end

local function ensureAllPlayersHavePickpockets()
	for _, player in ipairs(Players:GetPlayers()) do
		setupPickpocketForPlayer(player)
	end

	Players.PlayerAdded:Connect(function(player)
		setupPickpocketForPlayer(player)
	end)
end

local function ensureOwnedDoorScripts()
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.OpenDoorScript)) do
		ensureOwnedDoorScript(instance)
	end

	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.OpenDoorScript):Connect(function(instance)
		ensureOwnedDoorScript(instance)
	end)
end

function BurglaryService.Init()
	ensureBurglaryDoors()
	ensureBurglarySafes()
	ensureCashRegisters()
	startRegisterRefillLoop()
	ensureAllPlayersHavePickpockets()
	ensureOwnedDoorScripts()

	Players.PlayerRemoving:Connect(function(player)
		cleanupPlayer(player)
	end)
end

return BurglaryService
