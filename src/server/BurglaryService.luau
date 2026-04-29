local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)
local BurglaryRemotes = require(ReplicatedStorage.Shared.BurglaryRemotes)
local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local InventoryService = require(script.Parent.InventoryService)
local MoneyService = require(script.Parent.MoneyService)
local JobService = require(script.Parent.JobService)
local QuestService = require(script.Parent.QuestService)

local BurglaryService = {}

local BURGLARY_DEBUG_LOGS = RunService:IsStudio()
	and typeof(BurglaryConfig.Debug) == "table"
	and BurglaryConfig.Debug.verbose == true
local _print = print
local function print(...)
	if BURGLARY_DEBUG_LOGS then
		_print(...)
	end
end
local BURGLARY_JUDGE_LOGS = RunService:IsStudio()
	and typeof(BurglaryConfig.Debug) == "table"
	and BurglaryConfig.Debug.judgeVerbose ~= false
local function judgePrint(...)
	if BURGLARY_JUDGE_LOGS then
		_print(...)
	end
end

local remotes = {}
local activeSessionsByUserId = {}
local pendingRewardByUserId = {}
local doorPromptConnections = {}
local npcPromptConnections = {}
local cooldownByKey = {}
local globalPickpocketPromptConnection = nil
local resolveSuccess
local runtimeCooldownIdByInstance = setmetatable({}, { __mode = "k" })
local runtimeCooldownIdCounter = 0
local sessionDebugIdCounter = 0

local function now()
	return os.clock()
end

local function sendUpdate(player, payload)
	remotes.updated:FireClient(player, payload)
end

local function clearSession(player)
	activeSessionsByUserId[player.UserId] = nil
end

local function clearPendingReward(player)
	pendingRewardByUserId[player.UserId] = nil
end

local function hasPendingReward(player)
	return pendingRewardByUserId[player.UserId] ~= nil
end

local function getSession(player)
	return activeSessionsByUserId[player.UserId]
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

local function hasAreaAccess(player, instance)
	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(player, theftJobId)
	local areaType = getAreaType(instance)
	if not hasRequiredTheftTier(player) then
		return false, areaType, level, "inactive_job"
	end
	return level >= BurglaryConfig.getAreaUnlockLevel(areaType), areaType, level, "level_locked"
end

local function getPromptPart(instance)
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		-- For humanoid models (NPCs/players), prefer visible body parts
		if instance:FindFirstChild("Head") then
			print(string.format("[BURGLARY DEBUG] getPromptPart: Using Head for %s", instance.Name))
			return instance:FindFirstChild("Head")
		end
		if instance:FindFirstChild("Torso") then
			print(string.format("[BURGLARY DEBUG] getPromptPart: Using Torso for %s", instance.Name))
			return instance:FindFirstChild("Torso")
		end
		if instance:FindFirstChild("UpperTorso") then
			print(string.format("[BURGLARY DEBUG] getPromptPart: Using UpperTorso for %s", instance.Name))
			return instance:FindFirstChild("UpperTorso")
		end
		-- Fallback: any visible part except HumanoidRootPart
		for _, part in ipairs(instance:GetDescendants()) do
			if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
				print(string.format("[BURGLARY DEBUG] getPromptPart: Using fallback %s for %s", part.Name, instance.Name))
				return part
			end
		end
		-- Last resort: use PrimaryPart if set
		if instance.PrimaryPart then
			print(string.format("[BURGLARY DEBUG] getPromptPart: Using PrimaryPart %s for %s", instance.PrimaryPart.Name, instance.Name))
			return instance.PrimaryPart
		end
		-- Final fallback: first BasePart found
		local fallback = instance:FindFirstChildWhichIsA("BasePart", true)
		print(string.format("[BURGLARY DEBUG] getPromptPart: Using final fallback %s for %s", fallback and fallback.Name or "nil", instance.Name))
		return fallback
	end
	return nil
end

local function getRoot(player)
	if not player.Character then
		return nil
	end
	return player.Character:FindFirstChild("HumanoidRootPart")
end

local function isSyncTraceEnabled()
	local debugConfig = BurglaryConfig.Debug
	return typeof(debugConfig) == "table" and debugConfig.syncTrace == true
end

local function getAttrValueFromHierarchy(instance, attrNames)
	local current = instance
	while current do
		for _, attrName in ipairs(attrNames) do
			local attrValue = current:GetAttribute(attrName)
			if typeof(attrValue) == "string" and attrValue ~= "" then
				return tostring(attrValue), current
			end
			if typeof(attrValue) == "number" then
				return tostring(attrValue), current
			end
		end

		if current == workspace then
			break
		end
		current = current.Parent
	end

	return nil, nil
end

local function getRuntimeCooldownId(instance)
	local attrValue = instance:GetAttribute("__BurglaryRuntimeId")
	if typeof(attrValue) == "string" and attrValue ~= "" then
		return attrValue
	end

	local existing = runtimeCooldownIdByInstance[instance]
	if typeof(existing) == "string" and existing ~= "" then
		return existing
	end

	runtimeCooldownIdCounter += 1
	local created = string.format("inst-%d", runtimeCooldownIdCounter)
	pcall(function()
		instance:SetAttribute("__BurglaryRuntimeId", created)
	end)
	runtimeCooldownIdByInstance[instance] = created
	return created
end

local function getStablePositionKey(instance)
	local promptPart = getPromptPart(instance)
	if not promptPart then
		return nil
	end

	local p = promptPart.Position
	local function r(v)
		return math.floor((v * 10) + 0.5) / 10
	end

	return string.format("%.1f,%.1f,%.1f", r(p.X), r(p.Y), r(p.Z))
end

local function getCooldownTargetKey(actionType, instance)
	if not instance then
		return string.format("%s:nil", tostring(actionType))
	end

	local attrNames = actionType == BurglaryConfig.ActionType.House
		and { "BurglaryId", "DoorId", "DoorID", "doorId", "doorID", "UniqueId", "UniqueID", "Id" }
		or { "BurglaryId", "NpcId", "NpcID", "npcId", "npcID", "UniqueId", "UniqueID", "Id" }

	local idValue = getAttrValueFromHierarchy(instance, attrNames)
	if idValue then
		return string.format("%s:id:%s", tostring(actionType), idValue)
	end

	local ok, debugId = pcall(function()
		return instance:GetDebugId(0)
	end)
	if ok and typeof(debugId) == "string" and debugId ~= "" then
		return string.format("%s:ref:%s", tostring(actionType), debugId)
	end

	local positionKey = getStablePositionKey(instance)
	if positionKey then
		return string.format("%s:pos:%s", tostring(actionType), positionKey)
	end

	return string.format("%s:runtime:%s", tostring(actionType), getRuntimeCooldownId(instance))
end

local function getMinigameDuration(areaType)
	local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
	local byArea = BurglaryConfig.Minigame.durationByArea
	if typeof(byArea) == "table" then
		local candidate = byArea[normalizedArea] or byArea.low
		if typeof(candidate) == "number" and candidate > 0 then
			return candidate
		end
	end
	return BurglaryConfig.Minigame.durationSeconds
end

local function isOnCooldown(key)
	local expiresAt = cooldownByKey[key]
	if typeof(expiresAt) ~= "number" then
		return false
	end
	return now() < expiresAt
end

local function getCooldownRemainingSeconds(key)
	local expiresAt = cooldownByKey[key]
	if typeof(expiresAt) ~= "number" then
		return 0
	end
	return math.max(0, expiresAt - now())
end

local function setCooldown(key, seconds)
	cooldownByKey[key] = now() + seconds
end

local function isCooldownDebugEnabled()
	local debugConfig = BurglaryConfig.Debug
	return typeof(debugConfig) == "table" and debugConfig.cooldownRolls == true
end

local function getRandomCooldownSeconds(player, areaType)
	local rng = Random.new(math.floor(now() * 1000) + player.UserId)
	local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
	local byArea = BurglaryConfig.Cooldowns.byArea or {}
	local areaDef = byArea[normalizedArea] or byArea.low or { min = 60, max = 300 }
	local minSeconds = tonumber(areaDef.min) or 60
	local maxSeconds = tonumber(areaDef.max) or minSeconds
	if maxSeconds < minSeconds then
		maxSeconds = minSeconds
	end
	return rng:NextInteger(minSeconds, maxSeconds)
end

local function isLockpickAvailable(player)
	if InventoryService.GetCarriedCount(player, BurglaryConfig.LOCKPICK_ITEM_ID) <= 0 then
		return false
	end
	return true
end

local function consumeLockpick(player)
	if not InventoryService.TryConsumeCarried(player, BurglaryConfig.LOCKPICK_ITEM_ID, 1) then
		return false
	end
	return true
end

local function failStart(player, reason)
	sendUpdate(player, {
		action = "StartDenied",
		reason = reason,
	})
end

local function buildSession(player, actionType, sourceKey, areaType, sourceRef, cooldownKey)
	local rng = Random.new(math.floor(now() * 1000) + player.UserId)
	local zones = BurglaryConfig.buildStopZones(areaType, rng)
	local startedAt = now()
	local duration = getMinigameDuration(areaType)
	local displayEndsAt = startedAt + duration
	sessionDebugIdCounter += 1

	return {
		debugId = sessionDebugIdCounter,
		actionType = actionType,
		sourceKey = sourceKey,
		cooldownKey = cooldownKey,
		sourceRef = sourceRef,
		areaType = areaType,
		phase = "running",
		linePosition = rng:NextNumber(),
		direction = rng:NextNumber() < 0.5 and -1 or 1,
		speed = BurglaryConfig.getRandomLineSpeed(actionType, areaType, rng),
		greenCenter = zones.greenCenter,
		greenSize = zones.greenSize,
		yellowCenter = zones.yellowCenter,
		yellowSize = zones.yellowSize,
		startedAt = startedAt,
		duration = duration,
		displayEndsAt = displayEndsAt,
		endsAt = displayEndsAt + (BurglaryConfig.Minigame.timeoutGraceSeconds or 0),
		lastUpdateSentAt = 0,
		rng = rng,
	}
end

local function startMinigame(player, actionType, sourceKey, areaType, sourceRef, cooldownKey)
	if getSession(player) then
		failStart(player, "Finish your current burglary attempt first")
		return
	end

	local session = buildSession(player, actionType, sourceKey, areaType, sourceRef, cooldownKey)
	activeSessionsByUserId[player.UserId] = session
	judgePrint(string.format(
		"[BURGLARY JUDGE][ServerStart] user=%s session=%s action=%s area=%s startLine=%.3f greenCenter=%.3f greenSize=%.3f greenRange=[%.3f..%.3f] yellowCenter=%.3f yellowSize=%.3f yellowRange=[%.3f..%.3f]",
		tostring(player.UserId),
		tostring(session.debugId),
		tostring(actionType),
		tostring(areaType),
		session.linePosition,
		session.greenCenter,
		session.greenSize,
		session.greenCenter - (session.greenSize * 0.5),
		session.greenCenter + (session.greenSize * 0.5),
		session.yellowCenter,
		session.yellowSize,
		session.yellowCenter - (session.yellowSize * 0.5),
		session.yellowCenter + (session.yellowSize * 0.5)
	))

	sendUpdate(player, {
		action = "MinigameStarted",
		actionType = actionType,
		duration = session.duration,
		linePosition = session.linePosition,
		greenCenter = session.greenCenter,
		greenSize = session.greenSize,
		yellowCenter = session.yellowCenter,
		yellowSize = session.yellowSize,
	})
end

local function validateHouseAttempt(player, doorInstance)
	local root = getRoot(player)
	if not root then
		print("[BURGLARY DEBUG] House validation FAILED: No character root")
		return false, "No character"
	end

	local promptPart = getPromptPart(doorInstance)
	if not promptPart then
		print("[BURGLARY DEBUG] House validation FAILED: No prompt part on door")
		return false, "Invalid door"
	end

	local distance = (promptPart.Position - root.Position).Magnitude
	if distance > 14 then
		print(string.format("[BURGLARY DEBUG] House validation FAILED: Distance %.1f > 14 studs", distance))
		return false, "Move closer"
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, doorInstance)
	print(string.format("[BURGLARY DEBUG] House area check: hasAccess=%s, areaType=%s, reason=%s", tostring(hasAccess), areaType, accessReason))
	if not hasAccess then
		if accessReason == "inactive_job" then
			print("[BURGLARY DEBUG] House validation FAILED: Job inactive")
			return false, string.format("Need %s active to burgle", getTheftTreeDisplayName())
		end
		print(string.format("[BURGLARY DEBUG] House validation FAILED: Level too low for %s area", areaType))
		return false, string.format("Need %s level %d for this area", getTheftTreeDisplayName(), BurglaryConfig.getAreaUnlockLevel(areaType))
	end

	local hasLockpick = isLockpickAvailable(player)
	print(string.format("[BURGLARY DEBUG] Lockpick check: %s", tostring(hasLockpick)))
	if not hasLockpick then
		print("[BURGLARY DEBUG] House validation FAILED: No lockpick")
		return false, "You need a lockpick"
	end

	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(player, theftJobId)
	if level < (BurglaryConfig.LOCKPICK_UNLOCK_LEVEL or 1) then
		print("[BURGLARY DEBUG] House validation FAILED: Level too low for lockpick unlock")
		return false, string.format("Unlock %s level %d for lockpicks", getTheftTreeDisplayName(), BurglaryConfig.LOCKPICK_UNLOCK_LEVEL or 1)
	end

	print("[BURGLARY DEBUG] House validation PASSED")
	return true, nil, areaType
end

local function startHouseAttempt(player, doorInstance)
	print(string.format("[BURGLARY DEBUG] House attempt by %s on %s", player.Name, doorInstance.Name))
	if hasPendingReward(player) then
		local pendingReason = "Claim your previous steal first"
		failStart(player, pendingReason)
		InventoryService.SendNotice(player, pendingReason)
		return
	end
	local sourceKey = string.format("house:%s", doorInstance:GetFullName())
	local cooldownKey = getCooldownTargetKey(BurglaryConfig.ActionType.House, doorInstance)
	print(string.format("[BURGLARY DEBUG] House target resolved: name=%s key=%s source=%s", doorInstance.Name, cooldownKey, sourceKey))
	if isOnCooldown(cooldownKey) then
		local remaining = math.ceil(getCooldownRemainingSeconds(cooldownKey))
		print(string.format("[BURGLARY DEBUG] House BLOCKED: On cooldown key=%s remaining=%ds", cooldownKey, remaining))
		failStart(player, "Door is cooling down")
		return
	end

	local ok, reason, areaType = validateHouseAttempt(player, doorInstance)
	if not ok then
		print(string.format("[BURGLARY DEBUG] House validation failed: %s", reason))
		failStart(player, reason)
		InventoryService.SendNotice(player, reason)
		return
	end

	if not consumeLockpick(player) then
		print("[BURGLARY DEBUG] House FAILED: Could not consume lockpick")
		local lockpickReason = "You need a lockpick"
		failStart(player, lockpickReason)
		InventoryService.SendNotice(player, lockpickReason)
		return
	end

	print("[BURGLARY DEBUG] House starting minigame...")
	if isCooldownDebugEnabled() then
		print(string.format("[BURGLARY DEBUG] House cooldown deferred until success: key=%s area=%s", cooldownKey, tostring(areaType)))
	end
	startMinigame(player, BurglaryConfig.ActionType.House, sourceKey, areaType, doorInstance, cooldownKey)
end

local function getModelWorldPosition(model)
	local root = getPromptPart(model)
	if root then
		return root.Position
	end
	return nil
end

local function validatePickpocketAttempt(player, npcModel)
	local root = getRoot(player)
	if not root then
		print("[BURGLARY DEBUG] Pickpocket validation FAILED: No character root")
		return false, "No character"
	end

	local npcPos = getModelWorldPosition(npcModel)
	if not npcPos then
		print("[BURGLARY DEBUG] Pickpocket validation FAILED: Invalid NPC position")
		return false, "Invalid target"
	end

	local distance = (npcPos - root.Position).Magnitude
	if distance > 10 then
		print(string.format("[BURGLARY DEBUG] Pickpocket validation FAILED: Distance %.1f > 10 studs", distance))
		return false, "Move closer"
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, npcModel)
	print(string.format("[BURGLARY DEBUG] Pickpocket area check: hasAccess=%s, areaType=%s, reason=%s", tostring(hasAccess), areaType, accessReason))
	if not hasAccess then
		if accessReason == "inactive_job" then
			print("[BURGLARY DEBUG] Pickpocket validation FAILED: Job inactive")
			return false, string.format("Need %s active to pickpocket", getTheftTreeDisplayName())
		end
		print(string.format("[BURGLARY DEBUG] Pickpocket validation FAILED: Level required for %s area", areaType))
		return false, string.format("Need %s level %d for this area", getTheftTreeDisplayName(), BurglaryConfig.getAreaUnlockLevel(areaType))
	end

	local theftJobId = getTheftJobId()
	local level = JobService.GetJobLevel(player, theftJobId)
	print(string.format("[BURGLARY DEBUG] Pickpocket level check: level=%d, PickpocketUnlockLevel=%d", level, BurglaryConfig.PickpocketUnlockLevel or 1))
	if level < (BurglaryConfig.PickpocketUnlockLevel or 1) then
		print("[BURGLARY DEBUG] Pickpocket validation FAILED: Level too low")
		return false, string.format("Need %s level %d to pickpocket", getTheftTreeDisplayName(), BurglaryConfig.PickpocketUnlockLevel or 1)
	end

	print("[BURGLARY DEBUG] Pickpocket validation PASSED")
	return true, nil, areaType
end

local function startPickpocketAttempt(player, npcModel)
	print(string.format("[BURGLARY DEBUG] Pickpocket attempt by %s on %s", player.Name, npcModel.Name))
	if hasPendingReward(player) then
		local pendingReason = "Claim your previous steal first"
		failStart(player, pendingReason)
		InventoryService.SendNotice(player, pendingReason)
		return
	end
	local sourceKey = string.format("pickpocket:%s", npcModel:GetFullName())
	local cooldownKey = getCooldownTargetKey(BurglaryConfig.ActionType.Pickpocket, npcModel)
	if isOnCooldown(cooldownKey) then
		print("[BURGLARY DEBUG] Pickpocket BLOCKED: On cooldown")
		failStart(player, "Target is cooling down")
		return
	end

	local ok, reason, areaType = validatePickpocketAttempt(player, npcModel)
	if not ok then
		print(string.format("[BURGLARY DEBUG] Pickpocket validation failed: %s", reason))
		failStart(player, reason)
		InventoryService.SendNotice(player, reason)
		return
	end

	print("[BURGLARY DEBUG] Pickpocket direct-claim reward flow...")
	local cooldownSeconds = getRandomCooldownSeconds(player, areaType)
	setCooldown(cooldownKey, cooldownSeconds)
	if isCooldownDebugEnabled() then
		print(string.format("[BURGLARY DEBUG] Cooldown set: type=pickpocket area=%s key=%s source=%s seconds=%d", tostring(areaType), cooldownKey, sourceKey, cooldownSeconds))
	end

	local rng = Random.new(math.floor(now() * 1000) + player.UserId)
	resolveSuccess(player, {
		actionType = BurglaryConfig.ActionType.Pickpocket,
		areaType = areaType,
		rng = rng,
	}, "green")
end

local function resolveFailure(player, session, reason, judgeInfo)
	if not session then
		return
	end

	print(string.format("[BURGLARY DEBUG] Failure resolved: %s", reason))
	clearSession(player)
	sendUpdate(player, {
		action = "Failed",
		actionType = session.actionType,
		reason = reason,
		judgeInfo = judgeInfo,
	})
end

resolveSuccess = function(player, session, zone, judgeInfo)
	if session.actionType == BurglaryConfig.ActionType.House and session.cooldownKey then
		local cooldownSeconds = getRandomCooldownSeconds(player, session.areaType)
		setCooldown(session.cooldownKey, cooldownSeconds)
		print(string.format("[BURGLARY DEBUG] House cooldown set: key=%s area=%s seconds=%d", session.cooldownKey, tostring(session.areaType), cooldownSeconds))
	end

	local luckBonus = zone == "yellow" and BurglaryConfig.Minigame.yellowLuckBonus or BurglaryConfig.Minigame.greenLuckBonus
	local reward = BurglaryConfig.rollReward(session.actionType, session.areaType, luckBonus, session.rng)
	print(string.format("[BURGLARY DEBUG] Success resolved: zone=%s, money=%d, tierId=%s, xp=25", zone, reward.money, reward.tierId))
	local theftJobId = getTheftJobId()
	local xp = BurglaryConfig.XP[session.actionType] or 25
	local stealWindowSeconds = BurglaryConfig.Minigame.stealWindowSeconds or 0
	local stealExpiresAt = nil
	if session.actionType == BurglaryConfig.ActionType.House and stealWindowSeconds > 0 then
		stealExpiresAt = now() + stealWindowSeconds
	end

	pendingRewardByUserId[player.UserId] = {
		money = reward.money,
		xp = xp,
		tierId = reward.tierId,
		zone = zone,
		actionType = session.actionType,
		theftJobId = theftJobId,
		stealExpiresAt = stealExpiresAt,
		stealLocked = false,
	}

	clearSession(player)
	sendUpdate(player, {
		action = "Resolved",
		actionType = session.actionType,
		zone = zone,
		luckBonus = luckBonus,
		tierId = reward.tierId,
		money = reward.money,
		xp = xp,
		stealWindowSeconds = stealWindowSeconds,
		judgeInfo = judgeInfo,
	})
end

local function onStop(player, payload)
	local session = getSession(player)
	if not session or session.phase ~= "running" then
		judgePrint(string.format("[BURGLARY JUDGE][ServerStop] user=%s no active running session", tostring(player.UserId)))
		return
	end

	-- Use client's predicted line position if provided, otherwise use server's
	local linePos = session.linePosition
	if payload and payload.linePosition then
		linePos = math.clamp(payload.linePosition, 0, 1)
	end

	local markerWidthNorm = 0
	if payload and payload.markerWidthNorm then
		markerWidthNorm = math.clamp(payload.markerWidthNorm, 0, 0.1)
	end

	local greenPadding = BurglaryConfig.Minigame.greenJudgePadding or 0
	local greenJudgeSize = math.clamp(session.greenSize + greenPadding + markerWidthNorm, 0, 1)
	local inGreen = BurglaryConfig.isInZone(linePos, session.greenCenter, greenJudgeSize)
	local yellowPadding = BurglaryConfig.Minigame.yellowJudgePadding or 0
	local yellowJudgeSize = math.clamp(session.yellowSize + yellowPadding + markerWidthNorm, 0, greenJudgeSize)
	local inYellow = BurglaryConfig.isInZone(linePos, session.yellowCenter, yellowJudgeSize)
	local judgeInfo = {
		submittedLinePosition = payload and payload.linePosition or nil,
		markerWidthNorm = markerWidthNorm,
		judgedLinePosition = linePos,
		serverLinePosition = session.linePosition,
		greenCenter = session.greenCenter,
		greenSize = session.greenSize,
		greenJudgeSize = greenJudgeSize,
		yellowCenter = session.yellowCenter,
		yellowSize = session.yellowSize,
		yellowJudgeSize = yellowJudgeSize,
		inGreen = inGreen,
		inYellow = inYellow,
	}

	judgePrint(string.format("[BURGLARY JUDGE][ServerStop] user=%s session=%s submitted=%.3f judged=%.3f serverLine=%.3f markerWidth=%.4f inGreen=%s inYellow=%s", tostring(player.UserId), tostring(session.debugId), payload and payload.linePosition or -1, linePos, session.linePosition, markerWidthNorm, tostring(inGreen), tostring(inYellow)))
	judgePrint(string.format("[BURGLARY JUDGE][ServerZones] user=%s session=%s greenJudge=[%.3f..%.3f] greenRaw=[%.3f..%.3f] yellowJudge=[%.3f..%.3f] yellowRaw=[%.3f..%.3f]", tostring(player.UserId), tostring(session.debugId), session.greenCenter - (greenJudgeSize * 0.5), session.greenCenter + (greenJudgeSize * 0.5), session.greenCenter - (session.greenSize * 0.5), session.greenCenter + (session.greenSize * 0.5), session.yellowCenter - (yellowJudgeSize * 0.5), session.yellowCenter + (yellowJudgeSize * 0.5), session.yellowCenter - (session.yellowSize * 0.5), session.yellowCenter + (session.yellowSize * 0.5)))

	if not inGreen then
		judgePrint(string.format("[BURGLARY JUDGE][ServerResult] user=%s session=%s result=fail reason=Missed the timing", tostring(player.UserId), tostring(session.debugId)))
		resolveFailure(player, session, "Missed the timing", judgeInfo)
		return
	end

	local zone = inYellow and "yellow" or "green"
	judgePrint(string.format("[BURGLARY JUDGE][ServerResult] user=%s session=%s result=success zone=%s", tostring(player.UserId), tostring(session.debugId), tostring(zone)))
	resolveSuccess(player, session, zone, judgeInfo)
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "BeginClaim" then
		local pending = pendingRewardByUserId[player.UserId]
		if not pending then
			return
		end

		if pending.actionType == BurglaryConfig.ActionType.House and pending.stealLocked ~= true then
			local expiresAt = pending.stealExpiresAt
			if typeof(expiresAt) == "number" and now() > expiresAt then
				clearPendingReward(player)
				sendUpdate(player, {
					action = "Failed",
					actionType = BurglaryConfig.ActionType.House,
					reason = "Too slow",
				})
				return
			end

			pending.stealLocked = true
		end
		return
	end

	if action == "ClaimReward" then
		local pending = pendingRewardByUserId[player.UserId]
		if not pending then
			return
		end

		if pending.actionType == BurglaryConfig.ActionType.House and pending.stealLocked ~= true then
			local expiresAt = pending.stealExpiresAt
			if typeof(expiresAt) == "number" and now() > expiresAt then
				clearPendingReward(player)
				sendUpdate(player, {
					action = "Failed",
					actionType = BurglaryConfig.ActionType.House,
					reason = "Too slow",
				})
				return
			end
		end

		if pending.money and pending.money > 0 then
			MoneyService.AddMoney(player, pending.money)
		end
		if pending.xp and pending.xp > 0 then
			JobService.AddXp(player, pending.theftJobId or getTheftJobId(), pending.xp)
		end

		QuestService.NotifyObjectiveEvent(player, "house_robbed")
		InventoryService.SendNotice(player, string.format("Steal reward claimed: +$%d (+%d XP)", pending.money or 0, pending.xp or 0))
		sendUpdate(player, {
			action = "Claimed",
			money = pending.money or 0,
			xp = pending.xp or 0,
		})
		clearPendingReward(player)
		return
	end

	if action == "Stop" then
		judgePrint(string.format("[BURGLARY JUDGE][ServerRecv] user=%s name=%s submitted=%.3f", tostring(player.UserId), player.Name, payload.linePosition or -1))
		onStop(player, payload)
	elseif action == "Cancel" then
		resolveFailure(player, getSession(player), "Cancelled")
	end
end

local function heartbeatUpdate(dt)
	local timeNow = now()

	for _, player in ipairs(Players:GetPlayers()) do
		local session = getSession(player)
		if not session then
			continue
		end

		if session.phase ~= "running" then
			continue
		end

		session.linePosition += session.direction * session.speed * dt
		if session.linePosition >= 1 then
			session.linePosition = 1
			session.direction = -1
		elseif session.linePosition <= 0 then
			session.linePosition = 0
			session.direction = 1
		end

		local timeLeft = math.max(0, (session.displayEndsAt or session.endsAt) - timeNow)
		if (timeNow - session.lastUpdateSentAt) >= BurglaryConfig.Minigame.updateRate then
			session.lastUpdateSentAt = timeNow
			if isSyncTraceEnabled() then
				print(string.format("[BURGLARY DEBUG] Tick update: player=%s line=%.3f dir=%d speed=%.3f", player.Name, session.linePosition, session.direction, session.speed))
			end
			sendUpdate(player, {
				action = "MinigameUpdate",
				linePosition = session.linePosition,
				timeLeft = timeLeft,
			})
		end

		if timeNow >= session.endsAt then
			resolveFailure(player, session, "Too slow")
		end
	end
end

local function isNpcCandidate(model)
	if not model:IsA("Model") then
		print(string.format("[BURGLARY DEBUG] %s is not a Model", model.Name))
		return false
	end
	if Players:GetPlayerFromCharacter(model) then
		print(string.format("[BURGLARY DEBUG] %s is a player character, skipping", model.Name))
		return false
	end
	if not model:FindFirstChildOfClass("Humanoid") then
		print(string.format("[BURGLARY DEBUG] %s has no Humanoid, skipping", model.Name))
		return false
	end
	if CollectionService:HasTag(model, BurglaryConfig.Tags.PickpocketNpc) then
		print(string.format("[BURGLARY DEBUG] %s has PickpocketNpc tag ✓", model.Name))
		return true
	end
	if model:GetAttribute("IsPickpocketNpc") == true then
		print(string.format("[BURGLARY DEBUG] %s has IsPickpocketNpc attribute ✓", model.Name))
		return true
	end
	print(string.format("[BURGLARY DEBUG] %s is a Model with Humanoid but missing NPC tags/attributes", model.Name))
	return false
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
		prompt.ActionText = "Lockpick House"
		prompt.ObjectText = "Burglary"
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	else
		prompt.ActionText = "Lockpick House"
		prompt.ObjectText = "Burglary"
	end

	if doorPromptConnections[doorInstance] then
		return
	end

	doorPromptConnections[doorInstance] = prompt.Triggered:Connect(function(player)
		startHouseAttempt(player, doorInstance)
	end)
end

local function ensureNpcPickpocketPrompt(npcModel)
	print(string.format("[BURGLARY DEBUG] Checking NPC: %s", npcModel.Name))
	if not isNpcCandidate(npcModel) then
		print(string.format("[BURGLARY DEBUG] NPC %s is NOT a valid candidate (no humanoid or is player)", npcModel.Name))
		return
	end

	print(string.format("[BURGLARY DEBUG] NPC %s is a valid candidate", npcModel.Name))
	local promptPart = getPromptPart(npcModel)
	if not promptPart then
		print(string.format("[BURGLARY DEBUG] NPC %s has no prompt part", npcModel.Name))
		return
	end

	print(string.format("[BURGLARY DEBUG] Creating/updating pickpocket prompt on %s", npcModel.Name))
	local prompt = promptPart:FindFirstChild("BurglaryPickpocketPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "BurglaryPickpocketPrompt"
		prompt.ActionText = "Pickpocket"
		prompt.ObjectText = npcModel.Name
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.Parent = promptPart
		print(string.format("[BURGLARY DEBUG] Created new pickpocket prompt on %s (part: %s, prompt parent: %s)", npcModel.Name, promptPart.Name, prompt.Parent.Name))
	else
		prompt.ActionText = "Pickpocket"
		prompt.ObjectText = npcModel.Name
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		print(string.format("[BURGLARY DEBUG] Updated existing pickpocket prompt on %s", npcModel.Name))
	end

	-- Pickpocket prompts are routed through a single global ProximityPromptService hook.
	-- This avoids per-prompt connection edge cases when NPC rigs are rebuilt/reparented.
	if npcPromptConnections[npcModel] then
		print(string.format("[BURGLARY DEBUG] NPC %s already registered for global pickpocket handling", npcModel.Name))
		return
	end
	npcPromptConnections[npcModel] = true
	print(string.format("[BURGLARY DEBUG] Registered %s for global pickpocket handling", npcModel.Name))
end

local function ensureBurglaryDoors()
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.Door)) do
		ensureDoorPrompt(instance)
	end
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.TestDoor)) do
		ensureDoorPrompt(instance)
	end

	for _, descendant in ipairs(workspace:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant:GetAttribute("IsBurglaryDoor") == true then
			ensureDoorPrompt(descendant)
		end
	end

	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.Door):Connect(ensureDoorPrompt)
	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.TestDoor):Connect(ensureDoorPrompt)
end

local function ensurePickpocketNpcs()
	print("[BURGLARY DEBUG] Scanning for pickpocket NPCs...")
	
	local taggedCount = 0
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.PickpocketNpc)) do
		taggedCount = taggedCount + 1
		print(string.format("[BURGLARY DEBUG] Found tagged NPC: %s (isModel=%s)", instance.Name, tostring(instance:IsA("Model"))))
		if instance:IsA("Model") then
			ensureNpcPickpocketPrompt(instance)
		end
	end
	print(string.format("[BURGLARY DEBUG] Found %d tagged PickpocketNpc instances", taggedCount))

	local attributeCount = 0
	for _, descendant in ipairs(workspace:GetDescendants()) do
		if descendant:IsA("Model") and descendant:GetAttribute("IsPickpocketNpc") == true then
			attributeCount = attributeCount + 1
			print(string.format("[BURGLARY DEBUG] Found NPC by attribute: %s", descendant.Name))
			ensureNpcPickpocketPrompt(descendant)
		end
	end
	print(string.format("[BURGLARY DEBUG] Found %d NPCs by IsPickpocketNpc attribute", attributeCount))

	CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.PickpocketNpc):Connect(function(instance)
		print(string.format("[BURGLARY DEBUG] New PickpocketNpc tagged: %s", instance.Name))
		if instance:IsA("Model") then
			ensureNpcPickpocketPrompt(instance)
		end
	end)
	
	print("[BURGLARY DEBUG] Pickpocket NPC setup complete")
end

local function cleanupPlayer(player)
	local pending = pendingRewardByUserId[player.UserId]
	if pending then
		QuestService.EnqueueRecoveryClaim(player, {
			title = "Recovered Thief Reward",
			description = string.format("Claim your unclaimed burglary reward (+$%d, +%d XP).", pending.money or 0, pending.xp or 0),
			money = pending.money or 0,
			xp = pending.xp or 0,
			xpJobId = pending.theftJobId or getTheftJobId(),
		})
	end
	clearSession(player)
	clearPendingReward(player)
end

function BurglaryService.Init()
	local folder = ReplicatedStorage:FindFirstChild(BurglaryRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = BurglaryRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local actionRemote = folder:FindFirstChild(BurglaryRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = BurglaryRemotes.Action
		actionRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(BurglaryRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = BurglaryRemotes.Updated
		updatedRemote.Parent = folder
	end

	remotes.action = actionRemote
	remotes.updated = updatedRemote

	actionRemote.OnServerEvent:Connect(handleAction)
	RunService.Heartbeat:Connect(heartbeatUpdate)
	if not globalPickpocketPromptConnection then
		globalPickpocketPromptConnection = ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
			if not prompt or prompt.Name ~= "BurglaryPickpocketPrompt" then
				return
			end

			local npcModel = prompt:FindFirstAncestorOfClass("Model")
			if not npcModel then
				print("[BURGLARY DEBUG] Global pickpocket trigger ignored: no ancestor model")
				return
			end

			print(string.format("[BURGLARY DEBUG] Global pickpocket trigger on %s by %s", npcModel.Name, player.Name))
			startPickpocketAttempt(player, npcModel)
		end)
		print("[BURGLARY DEBUG] Global pickpocket prompt handler connected")
	end

	ensureBurglaryDoors()
	ensurePickpocketNpcs()

	Players.PlayerRemoving:Connect(cleanupPlayer)
end

return BurglaryService
