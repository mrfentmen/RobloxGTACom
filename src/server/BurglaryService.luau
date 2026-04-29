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

-- State

local remotes = {}
local activeSessionsByUserId = {}
local pendingRewardByUserId = {}
local doorPromptConnections = {}
local npcPromptConnections = {}
local cooldownByKey = {}
local runtimeCooldownIdByInstance = setmetatable({}, { __mode = "k" })
local runtimeCooldownIdCounter = 0
local sessionDebugIdCounter = 0
local resolveSuccess
local MAX_CLIENT_STOP_DELTA = 0.08
local debugConfig = typeof(BurglaryConfig.Debug) == "table" and BurglaryConfig.Debug or {}
local syncTraceEnabled = RunService:IsStudio() and debugConfig.syncTrace == true
local trackEnabled = RunService:IsStudio() and debugConfig.continuousTrack == true
local judgeEnabled = RunService:IsStudio() and debugConfig.judgeVerbose == true

-- Helpers

local function now()
return os.clock()
end

local function syncLog(...)
if syncTraceEnabled then
print(...)
end
end

local function trackLog(...)
if trackEnabled then
print(...)
end
end

local function judgeLog(...)
if judgeEnabled then
print(...)
end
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

-- Job / Area checks

local function getTheftJobId()
if JobConfig.isValidJob("thief") then return "thief" end
return "burglary"
end

local function getTheftTreeDisplayName()
return getTheftJobId() == "thief" and "Thief" or "Burglary"
end

local function getJobTier(jobId)
for index, id in ipairs(JobConfig.JobOrder) do
if id == jobId then return index end
end
return 0
end

local function hasRequiredTheftTier(player)
return getJobTier(JobService.GetJobId(player)) >= getJobTier(getTheftJobId())
end

local function getAreaType(instance)
local attr = instance:GetAttribute("BurglaryAreaType")
if typeof(attr) == "string" then return BurglaryConfig.normalizeAreaType(attr) end
local fallback = instance:GetAttribute("AreaType")
if typeof(fallback) == "string" then return BurglaryConfig.normalizeAreaType(fallback) end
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

-- Instance / prompt utilities

local function getPromptPart(instance)
if instance:IsA("BasePart") then return instance end
if instance:IsA("Model") then
return instance:FindFirstChild("Head")
or instance:FindFirstChild("Torso")
or instance:FindFirstChild("UpperTorso")
or instance:FindFirstChildWhichIsA("BasePart", true)
or instance.PrimaryPart
end
return nil
end

local function getRoot(player)
if not player.Character then return nil end
return player.Character:FindFirstChild("HumanoidRootPart")
end

-- Cooldown utilities

local function getAttrValueFromHierarchy(instance, attrNames)
local current = instance
while current do
for _, attrName in ipairs(attrNames) do
local v = current:GetAttribute(attrName)
if typeof(v) == "string" and v ~= "" then return tostring(v), current end
if typeof(v) == "number" then return tostring(v), current end
end
if current == workspace then break end
current = current.Parent
end
return nil, nil
end

local function getRuntimeCooldownId(instance)
local attrValue = instance:GetAttribute("__BurglaryRuntimeId")
if typeof(attrValue) == "string" and attrValue ~= "" then return attrValue end
local existing = runtimeCooldownIdByInstance[instance]
if typeof(existing) == "string" and existing ~= "" then return existing end
runtimeCooldownIdCounter += 1
local created = string.format("inst-%d", runtimeCooldownIdCounter)
pcall(function() instance:SetAttribute("__BurglaryRuntimeId", created) end)
runtimeCooldownIdByInstance[instance] = created
return created
end

local function getStablePositionKey(instance)
local promptPart = getPromptPart(instance)
if not promptPart then return nil end
local p = promptPart.Position
local function r(v) return math.floor((v * 10) + 0.5) / 10 end
return string.format("%.1f,%.1f,%.1f", r(p.X), r(p.Y), r(p.Z))
end

local function getCooldownTargetKey(actionType, instance)
if not instance then return string.format("%s:nil", tostring(actionType)) end
local attrNames = actionType == BurglaryConfig.ActionType.House
and { "BurglaryId", "DoorId", "DoorID", "doorId", "doorID", "UniqueId", "UniqueID", "Id" }
or { "BurglaryId", "NpcId", "NpcID", "npcId", "npcID", "UniqueId", "UniqueID", "Id" }
local idValue = getAttrValueFromHierarchy(instance, attrNames)
if idValue then return string.format("%s:id:%s", tostring(actionType), idValue) end
local ok, debugId = pcall(function() return instance:GetDebugId(0) end)
if ok and typeof(debugId) == "string" and debugId ~= "" then
return string.format("%s:ref:%s", tostring(actionType), debugId)
end
local posKey = getStablePositionKey(instance)
if posKey then return string.format("%s:pos:%s", tostring(actionType), posKey) end
return string.format("%s:runtime:%s", tostring(actionType), getRuntimeCooldownId(instance))
end

local function isOnCooldown(key)
local expiresAt = cooldownByKey[key]
return typeof(expiresAt) == "number" and now() < expiresAt
end

local function getCooldownRemainingSeconds(key)
local expiresAt = cooldownByKey[key]
if typeof(expiresAt) ~= "number" then return 0 end
return math.max(0, expiresAt - now())
end

local function setCooldown(key, seconds)
cooldownByKey[key] = now() + seconds
end

local function getRandomCooldownSeconds(player, areaType)
local rng = Random.new(math.floor(now() * 1000) + player.UserId)
local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
local byArea = BurglaryConfig.Cooldowns.byArea or {}
local areaDef = byArea[normalizedArea] or byArea.low or { min = 60, max = 300 }
local minS = tonumber(areaDef.min) or 60
local maxS = math.max(minS, tonumber(areaDef.max) or minS)
return rng:NextInteger(minS, maxS)
end

-- Lockpick

local function isLockpickAvailable(player)
return InventoryService.GetCarriedCount(player, BurglaryConfig.LOCKPICK_ITEM_ID) > 0
end

local function consumeLockpick(player)
return InventoryService.TryConsumeCarried(player, BurglaryConfig.LOCKPICK_ITEM_ID, 1)
end

-- Session

local function getMinigameDuration(areaType)
local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
local byArea = BurglaryConfig.Minigame.durationByArea
if typeof(byArea) == "table" then
local candidate = byArea[normalizedArea] or byArea.low
if typeof(candidate) == "number" and candidate > 0 then return candidate end
end
return BurglaryConfig.Minigame.durationSeconds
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

local function failStart(player, reason)
sendUpdate(player, { action = "StartDenied", reason = reason })
end

local function startMinigame(player, actionType, sourceKey, areaType, sourceRef, cooldownKey)
if getSession(player) then
failStart(player, "Finish your current burglary attempt first")
return
end
local session = buildSession(player, actionType, sourceKey, areaType, sourceRef, cooldownKey)
activeSessionsByUserId[player.UserId] = session
trackLog(string.format(
"[BURGLARY TRACK][ServerStart] user=%s session=%s action=%s area=%s startLine=%.4f green=[%.4f..%.4f] yellow=[%.4f..%.4f]",
tostring(player.UserId),
tostring(session.debugId),
tostring(actionType),
tostring(areaType),
session.linePosition,
session.greenCenter - (session.greenSize * 0.5),
session.greenCenter + (session.greenSize * 0.5),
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

-- Resolve

local function resolveFailure(player, session, reason)
if not session then return end
clearSession(player)
sendUpdate(player, {
action = "Failed",
actionType = session.actionType,
reason = reason,
})
end

resolveSuccess = function(player, session, zone)
if session.actionType == BurglaryConfig.ActionType.House and session.cooldownKey then
setCooldown(session.cooldownKey, getRandomCooldownSeconds(player, session.areaType))
end
local luckBonus = zone == "yellow" and BurglaryConfig.Minigame.yellowLuckBonus or BurglaryConfig.Minigame.greenLuckBonus
local reward = BurglaryConfig.rollReward(session.actionType, session.areaType, luckBonus, session.rng)
local theftJobId = getTheftJobId()
local xp = BurglaryConfig.XP[session.actionType] or 25
pendingRewardByUserId[player.UserId] = {
money = reward.money,
xp = xp,
tierId = reward.tierId,
zone = zone,
actionType = session.actionType,
theftJobId = theftJobId,
}
judgeLog(string.format(
"[BURGLARY JUDGE][ServerResult] user=%s session=%s zone=%s money=%d xp=%d tier=%s",
tostring(player.UserId),
tostring(session.debugId),
tostring(zone),
reward.money or 0,
xp or 0,
tostring(reward.tierId)
))
clearSession(player)
sendUpdate(player, {
action = "Resolved",
actionType = session.actionType,
zone = zone,
tierId = reward.tierId,
money = reward.money,
xp = xp,
})
end

-- onStop: server judges using its own line position

local function onStop(player, payload)
local session = getSession(player)
if not session or session.phase ~= "running" then return end
local linePos = session.linePosition
local inGreen = BurglaryConfig.isInZone(linePos, session.greenCenter, session.greenSize)
local inYellow = inGreen and BurglaryConfig.isInZone(linePos, session.yellowCenter, session.yellowSize)

local clientDisplayLine = payload and payload.clientDisplayLine or nil
local clientLinePosition = payload and payload.clientLinePosition or nil
local clientRenderedLine = payload and payload.clientRenderedLine or nil
local meterWidth = payload and payload.meterWidth or nil
local markerCenterX = payload and payload.markerCenterX or nil

local function fmt(v, digits)
if typeof(v) == "number" then
return string.format("%." .. tostring(digits or 4) .. "f", v)
end
return "nil"
end

local deltaRendered = (typeof(clientRenderedLine) == "number") and math.abs(clientRenderedLine - linePos) or nil
local deltaDisplay = (typeof(clientDisplayLine) == "number") and math.abs(clientDisplayLine - linePos) or nil
local deltaClientLine = (typeof(clientLinePosition) == "number") and math.abs(clientLinePosition - linePos) or nil
local renderedInGreen = (typeof(clientRenderedLine) == "number") and BurglaryConfig.isInZone(clientRenderedLine, session.greenCenter, session.greenSize) or nil
local renderedInYellow = (typeof(clientRenderedLine) == "number") and BurglaryConfig.isInZone(clientRenderedLine, session.yellowCenter, session.yellowSize) or nil
local displayInGreen = (typeof(clientDisplayLine) == "number") and BurglaryConfig.isInZone(clientDisplayLine, session.greenCenter, session.greenSize) or nil
local displayInYellow = (typeof(clientDisplayLine) == "number") and BurglaryConfig.isInZone(clientDisplayLine, session.yellowCenter, session.yellowSize) or nil

local finalInGreen = inGreen
local finalInYellow = inYellow
local judgeSource = "server"
local candidateLine = nil

if typeof(clientLinePosition) == "number" then
candidateLine = clientLinePosition
judgeSource = "clientLine"
elseif typeof(clientRenderedLine) == "number" then
candidateLine = clientRenderedLine
judgeSource = "clientRendered"
elseif typeof(clientDisplayLine) == "number" then
candidateLine = clientDisplayLine
judgeSource = "clientDisplay"
end

if typeof(candidateLine) == "number" then
local delta = math.abs(candidateLine - linePos)
if delta <= MAX_CLIENT_STOP_DELTA then
local candInGreen = BurglaryConfig.isInZone(candidateLine, session.greenCenter, session.greenSize)
local candInYellow = candInGreen and BurglaryConfig.isInZone(candidateLine, session.yellowCenter, session.yellowSize)

-- Reconcile to the client click-frame when close enough to server state.
if candInGreen and (not finalInGreen or (candInYellow and not finalInYellow)) then
finalInGreen = true
finalInYellow = candInYellow
end
else
judgeSource = "server"
end
end
judgeLog(string.format(
"[BURGLARY JUDGE][ServerStop] user=%s session=%s line=%.4f inGreen=%s inYellow=%s finalInGreen=%s finalInYellow=%s judgeSource=%s green=[%.4f..%.4f] yellow=[%.4f..%.4f]",
tostring(player.UserId),
tostring(session.debugId),
linePos,
tostring(inGreen),
tostring(inYellow),
tostring(finalInGreen),
tostring(finalInYellow),
tostring(judgeSource),
session.greenCenter - (session.greenSize * 0.5),
session.greenCenter + (session.greenSize * 0.5),
session.yellowCenter - (session.yellowSize * 0.5),
session.yellowCenter + (session.yellowSize * 0.5)
))
judgeLog(string.format(
"[BURGLARY JUDGE][ServerStopClient] user=%s session=%s display=%s clientLine=%s rendered=%s meterWidth=%s markerCenterX=%s displayInGreen=%s displayInYellow=%s renderedInGreen=%s renderedInYellow=%s dRendered=%s dDisplay=%s dClientLine=%s",
tostring(player.UserId),
tostring(session.debugId),
fmt(clientDisplayLine, 4),
fmt(clientLinePosition, 4),
fmt(clientRenderedLine, 4),
fmt(meterWidth, 1),
fmt(markerCenterX, 1),
tostring(displayInGreen),
tostring(displayInYellow),
tostring(renderedInGreen),
tostring(renderedInYellow),
fmt(deltaRendered, 4),
fmt(deltaDisplay, 4),
fmt(deltaClientLine, 4)
))
if not finalInGreen then
resolveFailure(player, session, "Missed the timing")
return
end
resolveSuccess(player, session, finalInYellow and "yellow" or "green")
end

-- Action handler

local function handleAction(player, payload)
if typeof(payload) ~= "table" then return end
local action = payload.action
syncLog(string.format("[BURGLARY TRACE][ServerAction] user=%s action=%s", tostring(player.UserId), tostring(action)))
if action == "Stop" then
onStop(player, payload)
elseif action == "Claim" then
local pending = pendingRewardByUserId[player.UserId]
if not pending then
sendUpdate(player, { action = "Failed", actionType = "house", reason = "No pending reward" })
return
end
if pending.money and pending.money > 0 then
MoneyService.AddMoney(player, pending.money)
end
if pending.xp and pending.xp > 0 then
JobService.AddXp(player, pending.theftJobId or getTheftJobId(), pending.xp)
end
QuestService.NotifyObjectiveEvent(player, "house_robbed")
InventoryService.SendNotice(player, string.format("Steal reward claimed: +$%d (+%d XP)", pending.money or 0, pending.xp or 0))
trackLog(string.format("[BURGLARY TRACK][ServerClaim] user=%s money=%d xp=%d", tostring(player.UserId), pending.money or 0, pending.xp or 0))
sendUpdate(player, { action = "Claimed", money = pending.money or 0, xp = pending.xp or 0 })
clearPendingReward(player)
elseif action == "Cancel" then
resolveFailure(player, getSession(player), "Cancelled")
end
end

-- Heartbeat: line movement + timed updates

local function heartbeatUpdate(dt)
local timeNow = now()
for _, player in ipairs(Players:GetPlayers()) do
local session = getSession(player)
if not session or session.phase ~= "running" then continue end
session.linePosition += session.direction * session.speed * dt
if session.linePosition >= 1 then
session.linePosition = 1
session.direction = -1
elseif session.linePosition <= 0 then
session.linePosition = 0
session.direction = 1
end
if timeNow >= session.endsAt then
resolveFailure(player, session, "Too slow")
continue
end
if (timeNow - session.lastUpdateSentAt) >= BurglaryConfig.Minigame.updateRate then
session.lastUpdateSentAt = timeNow
local timeLeft = math.max(0, session.displayEndsAt - timeNow)
trackLog(string.format(
"[BURGLARY TRACK][ServerTick] user=%s session=%s line=%.4f dir=%d speed=%.4f tleft=%.3f",
tostring(player.UserId),
tostring(session.debugId),
session.linePosition,
session.direction,
session.speed,
timeLeft
))
sendUpdate(player, {
action = "MinigameUpdate",
linePosition = session.linePosition,
timeLeft = timeLeft,
})
end
end
end

-- NPC / Door candidates

local function isNpcCandidate(model)
if not model:IsA("Model") then return false end
if Players:GetPlayerFromCharacter(model) then return false end
if not model:FindFirstChildOfClass("Humanoid") then return false end
return CollectionService:HasTag(model, BurglaryConfig.Tags.PickpocketNpc)
or model:GetAttribute("IsPickpocketNpc") == true
end

local function validateHouseAttempt(player, doorInstance)
local root = getRoot(player)
if not root then return false, "No character" end
local promptPart = getPromptPart(doorInstance)
if not promptPart then return false, "Invalid door" end
if (promptPart.Position - root.Position).Magnitude > 14 then
return false, "Move closer"
end
local hasAccess, areaType, _, accessReason = hasAreaAccess(player, doorInstance)
if not hasAccess then
if accessReason == "inactive_job" then
return false, string.format("Need %s active to burgle", getTheftTreeDisplayName())
end
return false, string.format("Need %s level %d for this area", getTheftTreeDisplayName(), BurglaryConfig.getAreaUnlockLevel(areaType))
end
if not isLockpickAvailable(player) then
return false, "You need a lockpick"
end
local level = JobService.GetJobLevel(player, getTheftJobId())
if level < (BurglaryConfig.LOCKPICK_UNLOCK_LEVEL or 1) then
return false, string.format("Unlock %s level %d for lockpicks", getTheftTreeDisplayName(), BurglaryConfig.LOCKPICK_UNLOCK_LEVEL or 1)
end
return true, nil, areaType
end

local function startHouseAttempt(player, doorInstance)
local sourceKey = string.format("house:%s", doorInstance:GetFullName())
local cooldownKey = getCooldownTargetKey(BurglaryConfig.ActionType.House, doorInstance)
if isOnCooldown(cooldownKey) then
failStart(player, "Door is cooling down")
return
end
local ok, reason, areaType = validateHouseAttempt(player, doorInstance)
if not ok then
failStart(player, reason)
InventoryService.SendNotice(player, reason)
return
end
if hasPendingReward(player) then clearPendingReward(player) end
if not consumeLockpick(player) then
local msg = "You need a lockpick"
failStart(player, msg)
InventoryService.SendNotice(player, msg)
return
end
startMinigame(player, BurglaryConfig.ActionType.House, sourceKey, areaType, doorInstance, cooldownKey)
end

local function validatePickpocketAttempt(player, npcModel)
local root = getRoot(player)
if not root then return false, "No character" end
local promptPart = getPromptPart(npcModel)
if not promptPart then return false, "Invalid target" end
if (promptPart.Position - root.Position).Magnitude > 10 then
return false, "Move closer"
end
local hasAccess, areaType, _, accessReason = hasAreaAccess(player, npcModel)
if not hasAccess then
if accessReason == "inactive_job" then
return false, string.format("Need %s active to pickpocket", getTheftTreeDisplayName())
end
return false, string.format("Need %s level %d for this area", getTheftTreeDisplayName(), BurglaryConfig.getAreaUnlockLevel(areaType))
end
local level = JobService.GetJobLevel(player, getTheftJobId())
if level < (BurglaryConfig.PickpocketUnlockLevel or 1) then
return false, string.format("Need %s level %d to pickpocket", getTheftTreeDisplayName(), BurglaryConfig.PickpocketUnlockLevel or 1)
end
return true, nil, areaType
end

local function startPickpocketAttempt(player, npcModel)
local cooldownKey = getCooldownTargetKey(BurglaryConfig.ActionType.Pickpocket, npcModel)
if isOnCooldown(cooldownKey) then
failStart(player, "Target is cooling down")
return
end
local ok, reason, areaType = validatePickpocketAttempt(player, npcModel)
if not ok then
failStart(player, reason)
InventoryService.SendNotice(player, reason)
return
end
if hasPendingReward(player) then clearPendingReward(player) end
setCooldown(cooldownKey, getRandomCooldownSeconds(player, areaType))
local rng = Random.new(math.floor(now() * 1000) + player.UserId)
resolveSuccess(player, {
actionType = BurglaryConfig.ActionType.Pickpocket,
areaType = areaType,
cooldownKey = nil,
rng = rng,
}, "green")
end

-- Prompt builders

local function ensureDoorPrompt(doorInstance)
local promptPart = getPromptPart(doorInstance)
if not promptPart then return end
local prompt = promptPart:FindFirstChild("BurglaryDoorPrompt")
if prompt and not prompt:IsA("ProximityPrompt") then prompt:Destroy(); prompt = nil end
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
if doorPromptConnections[doorInstance] then return end
doorPromptConnections[doorInstance] = prompt.Triggered:Connect(function(player)
startHouseAttempt(player, doorInstance)
end)
end

local function ensureNpcPickpocketPrompt(npcModel)
if not isNpcCandidate(npcModel) then return end
local promptPart = getPromptPart(npcModel)
if not promptPart then return end
local prompt = promptPart:FindFirstChild("BurglaryPickpocketPrompt")
if prompt and not prompt:IsA("ProximityPrompt") then prompt:Destroy(); prompt = nil end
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
else
prompt.ActionText = "Pickpocket"
prompt.ObjectText = npcModel.Name
prompt.HoldDuration = 0
prompt.MaxActivationDistance = 8
prompt.KeyboardKeyCode = Enum.KeyCode.E
end
if npcPromptConnections[npcModel] then return end
npcPromptConnections[npcModel] = true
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
for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.PickpocketNpc)) do
if instance:IsA("Model") then ensureNpcPickpocketPrompt(instance) end
end
for _, descendant in ipairs(workspace:GetDescendants()) do
if descendant:IsA("Model") and descendant:GetAttribute("IsPickpocketNpc") == true then
ensureNpcPickpocketPrompt(descendant)
end
end
CollectionService:GetInstanceAddedSignal(BurglaryConfig.Tags.PickpocketNpc):Connect(function(instance)
if instance:IsA("Model") then ensureNpcPickpocketPrompt(instance) end
end)
end

-- Player cleanup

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

-- Init

function BurglaryService.Init()
local folder = ReplicatedStorage:FindFirstChild(BurglaryRemotes.FolderName)
if folder and not folder:IsA("Folder") then folder:Destroy(); folder = nil end
if not folder then
folder = Instance.new("Folder")
folder.Name = BurglaryRemotes.FolderName
folder.Parent = ReplicatedStorage
end

local function ensureRemote(name)
local r = folder:FindFirstChild(name)
if r and not r:IsA("RemoteEvent") then r:Destroy(); r = nil end
if not r then
r = Instance.new("RemoteEvent")
r.Name = name
r.Parent = folder
end
return r
end

remotes.action = ensureRemote(BurglaryRemotes.Action)
remotes.updated = ensureRemote(BurglaryRemotes.Updated)

remotes.action.OnServerEvent:Connect(handleAction)
RunService.Heartbeat:Connect(heartbeatUpdate)
Players.PlayerRemoving:Connect(cleanupPlayer)

ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
if prompt.Name == "BurglaryPickpocketPrompt" then
local npcModel = prompt.Parent and prompt.Parent.Parent
if npcModel and npcModel:IsA("Model") then
startPickpocketAttempt(player, npcModel)
end
end
end)

ensureBurglaryDoors()
ensurePickpocketNpcs()
end

return BurglaryService
