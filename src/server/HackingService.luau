local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local HackingConfig = require(ReplicatedStorage.Shared.HackingConfig)
local HackingRemotes = require(ReplicatedStorage.Shared.HackingRemotes)
local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local InventoryService = require(script.Parent.InventoryService)
local MoneyService = require(script.Parent.MoneyService)
local JobService = require(script.Parent.JobService)
local QuestService = require(script.Parent.QuestService)

local HackingService = {}

local atmCooldownByPart = {}
local providerRegistered = false
local sessionsByUserId = {}
local pendingRewardByUserId = {}
local remotes = {}

local function now()
	return os.clock()
end

local function sendUpdate(player, payload)
	if remotes.updated then
		remotes.updated:FireClient(player, payload)
	end
end

local function getSession(player)
	return sessionsByUserId[player.UserId]
end

local function clearSession(player)
	sessionsByUserId[player.UserId] = nil
end

local function clearPendingReward(player)
	pendingRewardByUserId[player.UserId] = nil
end

local function hasTagInHierarchy(instance, tagName)
	local current = instance
	while current do
		if CollectionService:HasTag(current, tagName) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function getStringAttributeInHierarchy(instance, attrName)
	local current = instance
	while current do
		local value = current:GetAttribute(attrName)
		if typeof(value) == "string" then
			return value
		end
		current = current.Parent
	end
	return nil
end

local function isTaggedHackATM(instance)
	return hasTagInHierarchy(instance, HackingConfig.Tags.LowATM)
		or hasTagInHierarchy(instance, HackingConfig.Tags.MiddleATM)
		or hasTagInHierarchy(instance, HackingConfig.Tags.HighATM)
		or hasTagInHierarchy(instance, HackingConfig.Tags.BankATM)
end

local function getAreaType(instance)
	if hasTagInHierarchy(instance, HackingConfig.Tags.BankATM) then
		return "bank"
	end
	if hasTagInHierarchy(instance, HackingConfig.Tags.HighATM) then
		return "high"
	end
	if hasTagInHierarchy(instance, HackingConfig.Tags.MiddleATM) then
		return "middle"
	end
	if hasTagInHierarchy(instance, HackingConfig.Tags.LowATM) then
		return "low"
	end

	local attr = getStringAttributeInHierarchy(instance, "HackingAreaType")
	if attr then
		return HackingConfig.normalizeAreaType(attr)
	end
	local fallback = getStringAttributeInHierarchy(instance, "AreaType")
	if fallback then
		return HackingConfig.normalizeAreaType(fallback)
	end
	return "low"
end

local function isHackableATM(instance)
	if not instance or not instance.Parent then
		return false
	end
	if instance:IsA("BasePart") and (instance:GetAttribute("IsATM") == true or string.lower(instance.Name) == "atm") then
		return true
	end
	if isTaggedHackATM(instance) then
		return true
	end
	return typeof(instance:GetAttribute("HackingAreaType")) == "string"
		or typeof(instance:GetAttribute("AreaType")) == "string"
end

local function getJobTier(jobId)
	for index, configuredJobId in ipairs(JobConfig.JobOrder) do
		if configuredJobId == jobId then
			return index
		end
	end
	return 0
end

local function hasRequiredHackingTier(player)
	local activeJobId = JobService.GetJobId(player)
	if activeJobId == "hacking" then
		return true
	end
	-- Backward-compatible fallback for future tier trees that might sit above hacking.
	return getJobTier(activeJobId) >= getJobTier("hacking")
end

local function hasAreaAccess(player, atmInstance)
	local level = JobService.GetJobLevel(player, "hacking")
	local areaType = getAreaType(atmInstance)
	if not hasRequiredHackingTier(player) then
		return false, areaType, level, "inactive_job"
	end
	return level >= HackingConfig.getAreaUnlockLevel(areaType), areaType, level, "level_locked"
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

local function applyHackingPayoutBonus(player, amount)
	local level = JobService.GetJobLevel(player, "hacking")
	local bonusPercent = JobConfig.getPayoutBonusPercent("hacking", level)
	return math.max(0, math.floor((amount * (1 + (bonusPercent / 100))) + 0.5))
end

local function getFirstAllowedHackingToolCarried(player, allowedItemIds)
	for _, itemId in ipairs(allowedItemIds) do
		if InventoryService.GetCarriedCount(player, itemId) > 0 then
			return itemId
		end
	end
	return nil
end

local function buildATMDebugInfo(player, atmInstance)
	local areaType = getAreaType(atmInstance)
	local level = JobService.GetJobLevel(player, "hacking")
	local activeJobId = JobService.GetJobId(player)
	local lowTagged = hasTagInHierarchy(atmInstance, HackingConfig.Tags.LowATM)
	local middleTagged = hasTagInHierarchy(atmInstance, HackingConfig.Tags.MiddleATM)
	local highTagged = hasTagInHierarchy(atmInstance, HackingConfig.Tags.HighATM)
	local bankTagged = hasTagInHierarchy(atmInstance, HackingConfig.Tags.BankATM)
	local hackingAreaAttr = getStringAttributeInHierarchy(atmInstance, "HackingAreaType")
	local areaTypeAttr = getStringAttributeInHierarchy(atmInstance, "AreaType")
	local isNamedATM = atmInstance and atmInstance:IsA("BasePart") and string.lower(atmInstance.Name) == "atm"
	local isMarkedATM = atmInstance and atmInstance:IsA("BasePart") and atmInstance:GetAttribute("IsATM") == true
	local isHackable = isHackableATM(atmInstance)
	local requiredLevel = HackingConfig.getAreaUnlockLevel(areaType)
	local allowedTools = HackingConfig.getAllowedToolItemIds(areaType)
	local carriedTool = getFirstAllowedHackingToolCarried(player, allowedTools)

	return string.format(
		"atm=%s | hackable=%s | area=%s | requiredLevel=%d | hackingLevel=%d | activeJob=%s | hasTier=%s | tags(low=%s,middle=%s,high=%s,bank=%s) | attrs(HackingAreaType=%s,AreaType=%s,IsATM=%s,nameIsATM=%s) | cooldown=%s | carriedTool=%s",
		atmInstance and atmInstance:GetFullName() or "nil",
		tostring(isHackable),
		areaType,
		requiredLevel,
		level,
		tostring(activeJobId),
		tostring(hasRequiredHackingTier(player)),
		tostring(lowTagged),
		tostring(middleTagged),
		tostring(highTagged),
		tostring(bankTagged),
		tostring(hackingAreaAttr),
		tostring(areaTypeAttr),
		tostring(isMarkedATM),
		tostring(isNamedATM),
		tostring(isOnCooldown(atmCooldownByPart, atmInstance)),
		carriedTool or "none"
	)
end

local function consumeHackingTool(player, itemId)
	return InventoryService.TryConsumeCarried(player, itemId, 1)
end

local function buildSequence(areaType, rng)
	local length = HackingConfig.getSequenceLength(areaType)
	local sequence = {}
	for index = 1, length do
		sequence[index] = rng:NextInteger(HackingConfig.Minigame.digitMin, HackingConfig.Minigame.digitMax)
	end
	return sequence
end

local function resolveFailure(player, reason)
	local session = getSession(player)
	if not session then
		return
	end
	clearSession(player)
	sendUpdate(player, {
		action = "Failed",
		reason = reason,
	})
	InventoryService.SendNotice(player, reason)
end

local function resolveSuccess(player)
	local session = getSession(player)
	if not session then
		return
	end

	local finishedAt = now()
	local elapsedInput = 0
	if typeof(session.inputStartedAt) == "number" and session.inputStartedAt > 0 then
		elapsedInput = math.max(0, finishedAt - session.inputStartedAt)
	end

	local inputWindow = HackingConfig.getInputWindowSeconds(session.areaType)
	local speedScore = math.clamp(1 - (elapsedInput / math.max(0.1, inputWindow)), 0, 1)
	local luckBonus = math.clamp(0.2 + (speedScore * 0.8), 0, 1)
	local reward = HackingConfig.rollReward(session.areaType, luckBonus, session.rng)
	local payout = applyHackingPayoutBonus(player, reward.money)

	-- Store payout; money/XP are granted when the player clicks ClaimRewardButton
	pendingRewardByUserId[player.UserId] = {
		money = payout,
		xp = HackingConfig.XP.HackATM,
	}

	clearSession(player)
	sendUpdate(player, {
		action = "Resolved",
		money = payout,
		xp = HackingConfig.XP.HackATM,
		luckBonus = luckBonus,
		tierId = reward.tierId,
	})
end

local function startMinigame(player, atmInstance, areaType, consumedToolItemId)
	if getSession(player) then
		return false, "Finish your current hack first"
	end

	setCooldown(atmCooldownByPart, atmInstance, HackingConfig.ATM_COOLDOWN_SECONDS)

	local rng = Random.new(math.floor(now() * 1000) + player.UserId)
	local sequence = buildSequence(areaType, rng)
	local revealSeconds = HackingConfig.getRevealSeconds(areaType)
	local inputWindowSeconds = HackingConfig.getInputWindowSeconds(areaType)

	sessionsByUserId[player.UserId] = {
		phase = "revealing",
		areaType = areaType,
		sequence = sequence,
		nextIndex = 1,
		startedAt = now(),
		inputStartedAt = 0,
		atmInstance = atmInstance,
		consumedToolItemId = consumedToolItemId,
		rng = rng,
	}

	sendUpdate(player, {
		action = "MinigameStarted",
		sequence = sequence,
		revealSeconds = revealSeconds,
		inputWindowSeconds = inputWindowSeconds,
		digitMin = HackingConfig.Minigame.digitMin,
		digitMax = HackingConfig.Minigame.digitMax,
	})

	task.delay(revealSeconds, function()
		local session = getSession(player)
		if not session or session.phase ~= "revealing" then
			return
		end
		session.phase = "input"
		session.inputStartedAt = now()
		sendUpdate(player, {
			action = "InputStart",
			length = #session.sequence,
			inputWindowSeconds = inputWindowSeconds,
		})
	end)

	task.delay(revealSeconds + inputWindowSeconds + 0.5, function()
		local session = getSession(player)
		if not session then
			return
		end
		resolveFailure(player, "Hack failed: sequence timeout")
	end)

	return true, "Hack sequence started"
end

local function getHackFailure(player, atmInstance)
	if not isHackableATM(atmInstance) then
		return "This ATM cannot be hacked"
	end

	if isOnCooldown(atmCooldownByPart, atmInstance) then
		return "ATM is cooling down"
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, atmInstance)
	if not hasAccess then
		if accessReason == "inactive_job" then
			return "Need Hacking tier to hack ATMs"
		end
		return string.format("Need Hacking level %d", HackingConfig.getAreaUnlockLevel(areaType))
	end

	if getSession(player) then
		return "Finish your current hack first"
	end

	local allowedTools = HackingConfig.getAllowedToolItemIds(areaType)
	local requiredToolHint = HackingConfig.getRequiredToolHint(areaType)
	if not getFirstAllowedHackingToolCarried(player, allowedTools) then
		return string.format("Need %s or better to hack this ATM", requiredToolHint)
	end

	return nil, areaType
end

function HackingService.GetATMInfo(player, atmInstance)
	local debugInfo = buildATMDebugInfo(player, atmInstance)
	if not isHackableATM(atmInstance) then
		return {
			available = false,
			reason = "This ATM is not configured as a hackable ATM",
			debugInfo = debugInfo,
		}
	end

	local areaType = getAreaType(atmInstance)
	local reason = getHackFailure(player, atmInstance)
	return {
		available = true,
		areaType = areaType,
		label = HackingConfig.getATMLabel(areaType),
		buttonText = "Start Hack Sequence",
		ready = reason == nil,
		reason = reason,
		debugInfo = debugInfo,
	}
end

function HackingService.TryHackATM(player, atmInstance)
	local reason, areaType = getHackFailure(player, atmInstance)
	if reason then
		return false, reason
	end

	local allowedTools = HackingConfig.getAllowedToolItemIds(areaType)
	local toolItemId = getFirstAllowedHackingToolCarried(player, allowedTools)
	if not toolItemId then
		return false, string.format("Need %s or better to hack this ATM", HackingConfig.getRequiredToolHint(areaType))
	end

	if HackingConfig.ToolsAreConsumable then
		if not consumeHackingTool(player, toolItemId) then
			return false, string.format("Missing %s", HackingConfig.getToolDisplayName(toolItemId))
		end
	end

	local ok, message = startMinigame(player, atmInstance, areaType, toolItemId)
	return ok, message
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local session = getSession(player)
	local action = payload.action

	if action == "Cancel" then
		if session then
			resolveFailure(player, "Hack cancelled")
		end
		return
	end

	if action == "ClaimReward" then
		local pending = pendingRewardByUserId[player.UserId]
		if pending then
			if pending.money and pending.money > 0 then
				MoneyService.AddMoney(player, pending.money)
			end
			if pending.xp and pending.xp > 0 then
				JobService.AddXp(player, "hacking", pending.xp)
			end
			QuestService.NotifyObjectiveEvent(player, "atm_hacked")
			InventoryService.SendNotice(player, string.format("Hack reward claimed: +$%d (+%d XP)", pending.money or 0, pending.xp or 0))
			clearPendingReward(player)
		end
		return
	end

	if action ~= "InputStep" and action ~= "InputSequence" then
		return
	end

	if not session then
		return
	end

	if session.phase ~= "input" then
		return
	end

	if action == "InputSequence" then
		if typeof(payload.digits) ~= "table" then
			return
		end

		local submittedDigits = {}
		for _, value in ipairs(payload.digits) do
			local digit = tonumber(value)
			if not digit then
				return
			end
			table.insert(submittedDigits, math.floor(digit))
		end

		if #submittedDigits ~= #session.sequence then
			return
		end

		for index, expected in ipairs(session.sequence) do
			if submittedDigits[index] ~= expected then
				resolveFailure(player, "Hack failed: incorrect sequence")
				return
			end
		end

		session.nextIndex = #session.sequence + 1
		sendUpdate(player, {
			action = "Progress",
			nextIndex = session.nextIndex,
			length = #session.sequence,
		})
		resolveSuccess(player)
		return
	end

	local digit = tonumber(payload.digit)
	if not digit then
		return
	end
	digit = math.floor(digit)

	local expected = session.sequence[session.nextIndex]
	if digit ~= expected then
		resolveFailure(player, "Hack failed: incorrect sequence")
		return
	end

	session.nextIndex += 1
	sendUpdate(player, {
		action = "Progress",
		nextIndex = session.nextIndex,
		length = #session.sequence,
	})

	if session.nextIndex > #session.sequence then
		resolveSuccess(player)
	end
end

function HackingService.Init()
	local folder = ReplicatedStorage:FindFirstChild(HackingRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = HackingRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local actionRemote = folder:FindFirstChild(HackingRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = HackingRemotes.Action
		actionRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(HackingRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = HackingRemotes.Updated
		updatedRemote.Parent = folder
	end

	remotes.action = actionRemote
	remotes.updated = updatedRemote
	actionRemote.OnServerEvent:Connect(handleAction)

	Players.PlayerRemoving:Connect(function(player)
		local pending = pendingRewardByUserId[player.UserId]
		if pending then
			QuestService.EnqueueRecoveryClaim(player, {
				title = "Recovered Hack Reward",
				description = string.format("Claim your unclaimed hacking reward (+$%d, +%d XP).", pending.money or 0, pending.xp or 0),
				money = pending.money or 0,
				xp = pending.xp or 0,
				xpJobId = "hacking",
			})
		end
		clearSession(player)
		clearPendingReward(player)
	end)

	if providerRegistered then
		return
	end

	MoneyService.RegisterATMHackProvider(HackingService)
	providerRegistered = true
end

return HackingService
