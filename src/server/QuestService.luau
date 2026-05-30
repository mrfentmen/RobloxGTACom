local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local QuestConfig = require(ReplicatedStorage.Shared.QuestConfig)
local QuestRemotes = require(ReplicatedStorage.Shared.QuestRemotes)
local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

local QuestService = {}

local DATASTORE_NAME = "PlayerQuests_v2"
local AUTOSAVE_SECONDS = 60
local NPC_VISIT_DISTANCE = 20

local JOB_GIVER_TAG_BY_JOB = {
	burglary = "ThiefJobGiver",
	fishing = "FishingJobGiver",
	hacking = "HackingJobGiver",
}

local SIZE_TIER_BY_ID = {
	small = 1,
	healthy = 2,
	large = 3,
	huge = 4,
	trophy = 5,
}

local RARITY_TIER = {
	common = 1,
	uncommon = 2,
	rare = 3,
	epic = 4,
	legendary = 5,
}

local questStore = DataStoreAdapter.GetDataStore(DATASTORE_NAME)
local playerData = {}
local isDirty = {}
local remotes: any = {}

local function newRecoveryClaimId(player)
	local stamp = math.floor(os.clock() * 1000)
	local salt = math.random(1000, 9999)
	return string.format("%d_%d_%d", player.UserId, stamp, salt)
end

local function getJobId(player)
	local ok, JobService = pcall(function()
		return require(script.Parent.JobService)
	end)
	if not ok then
		return nil
	end
	local ok2, id = pcall(function()
		return JobService.GetJobId(player)
	end)
	if not ok2 then
		return nil
	end
	return id
end

local function keyFor(player)
	return string.format("q_%d", player.UserId)
end

local function defaultData()
	local stageByChain = {}
	for _, chainId in ipairs(QuestConfig.getChainIds()) do
		stageByChain[chainId] = QuestConfig.getFirstStageIndex(chainId)
	end
	return {
		stageByChain = stageByChain,
		completed = {}, -- [questId] = true
		progressByQuest = {}, -- [questId] = number
		recoveryClaims = {}, -- array of pending stale rewards to claim in Quest UI
	}
end

local function sanitize(raw)
	local data = defaultData()
	if typeof(raw) ~= "table" then
		return data
	end

	if typeof(raw.stageByChain) == "table" then
		for chainId, stageIndex in pairs(raw.stageByChain) do
			if typeof(chainId) == "string" and typeof(stageIndex) == "number" then
				local stage = QuestConfig.getStageQuestIds(chainId, math.floor(stageIndex))
				if stage ~= nil then
					data.stageByChain[chainId] = math.floor(stageIndex)
				end
			end
		end
	end

	if typeof(raw.completed) == "table" then
		for questId, v in pairs(raw.completed) do
			if typeof(questId) == "string" and v == true and QuestConfig.getQuest(questId) then
				data.completed[questId] = true
			end
		end
	end

	if typeof(raw.progressByQuest) == "table" then
		for questId, v in pairs(raw.progressByQuest) do
			if typeof(questId) == "string" and typeof(v) == "number" and QuestConfig.getQuest(questId) then
				data.progressByQuest[questId] = math.max(0, math.floor(v))
			end
		end
	end

	if typeof(raw.recoveryClaims) == "table" then
		for _, claim in ipairs(raw.recoveryClaims) do
			if typeof(claim) == "table" and typeof(claim.id) == "string" then
				table.insert(data.recoveryClaims, claim)
			end
		end
	end

	return data
end

local function loadPlayer(player)
	local ok, result = pcall(function()
		return questStore:GetAsync(keyFor(player))
	end)
	playerData[player] = sanitize(ok and result or nil)
	isDirty[player] = false
end

local function savePlayer(player)
	if not isDirty[player] then
		return
	end
	local data = playerData[player]
	if not data then
		return
	end

	local ok, err = pcall(function()
		questStore:SetAsync(keyFor(player), {
			stageByChain = data.stageByChain,
			completed = data.completed,
			progressByQuest = data.progressByQuest,
			recoveryClaims = data.recoveryClaims,
		})
	end)

	if ok then
		isDirty[player] = false
	else
		warn("[QuestService] Save failed for", player.Name, "-", err)
	end
end

local function isQuestActive(data, questId)
	if data.completed[questId] then
		return false
	end

	local quest = QuestConfig.getQuest(questId)
	if not quest then
		return false
	end

	local chainId = quest.chainId
	local stageIndex = data.stageByChain[chainId]
	if not stageIndex then
		return false
	end

	local stageQuestIds = QuestConfig.getStageQuestIds(chainId, stageIndex)
	if not stageQuestIds then
		return false
	end

	for _, id in ipairs(stageQuestIds) do
		if id == questId then
			return true
		end
	end

	return false
end

local function getActiveQuestIds(data)
	local active = {}
	for _, chainId in ipairs(QuestConfig.getChainIds()) do
		local stageIndex = data.stageByChain[chainId]
		if stageIndex then
			local stageQuestIds = QuestConfig.getStageQuestIds(chainId, stageIndex)
			if stageQuestIds then
				for _, questId in ipairs(stageQuestIds) do
					if not data.completed[questId] then
						table.insert(active, questId)
					end
				end
			end
		end
	end
	return active
end

local function isQuestLocked(player, quest)
	if not quest or not quest.requiredJob then
		return false, nil
	end
	local activeJob = getJobId(player)
	if activeJob ~= quest.requiredJob then
		local label = quest.requiredJob:sub(1, 1):upper() .. quest.requiredJob:sub(2)
		return true, string.format("Requires %s job", label)
	end
	return false, nil
end

local function buildQuestState(player, data, questId)
	local quest = QuestConfig.getQuest(questId)
	if not quest then
		return nil
	end

	local goal = QuestConfig.getObjectiveGoal(questId)
	local progress = math.clamp(data.progressByQuest[questId] or 0, 0, goal)
	local locked, lockedReason = isQuestLocked(player, quest)
	local claimable = progress >= goal

	return {
		id = questId,
		chainId = quest.chainId,
		title = quest.title,
		description = quest.description,
		rewardMoney = (quest.reward and quest.reward.money) or 0,
		progress = progress,
		goal = goal,
		claimable = claimable,
		locked = locked,
		lockedReason = lockedReason,
		objectiveType = quest.objective and quest.objective.type or nil,
		objectiveTag = quest.objective and quest.objective.tag or nil,
	}
end

local function buildRecoveryQuestState(claim)
	local title = claim.title or "Recovered Reward"
	local description = claim.description or "Claim this recovered reward."
	return {
		id = "recovery_" .. claim.id,
		claimType = "recovery",
		claimId = claim.id,
		chainId = "recovery",
		title = title,
		description = description,
		rewardMoney = tonumber(claim.money) or 0,
		progress = 1,
		goal = 1,
		claimable = true,
		locked = false,
		lockedReason = nil,
		objectiveType = nil,
		objectiveTag = nil,
	}
end

local function buildSnapshot(player)
	local data = playerData[player]
	if not data then
		return nil
	end

	local activeQuestIds = getActiveQuestIds(data)
	local activeQuests = {}
	for _, questId in ipairs(activeQuestIds) do
		local state = buildQuestState(player, data, questId)
		if state then
			table.insert(activeQuests, state)
		end
	end

	for _, claim in ipairs(data.recoveryClaims or {}) do
		local state = buildRecoveryQuestState(claim)
		if state then
			table.insert(activeQuests, state)
		end
	end

	return {
		activeQuests = activeQuests,
		allDone = (#activeQuests == 0),
		completed = data.completed,
	}
end

local function fireUpdated(player)
	local snap = buildSnapshot(player)
	if snap and remotes.Updated then
		remotes.Updated:FireClient(player, snap)
	end
end

local function tryAdvanceChainStage(data, chainId)
	local stageIndex = data.stageByChain[chainId]
	if not stageIndex then
		return
	end

	local stageQuestIds = QuestConfig.getStageQuestIds(chainId, stageIndex)
	if not stageQuestIds then
		return
	end

	for _, questId in ipairs(stageQuestIds) do
		if not data.completed[questId] then
			return
		end
	end

	data.stageByChain[chainId] = QuestConfig.getNextStageIndex(chainId, stageIndex)
end

local function claimReward(player, questId)
	local data = playerData[player]
	if not data then
		return
	end
	if typeof(questId) ~= "string" then
		return
	end
	if not isQuestActive(data, questId) then
		return
	end
	if data.completed[questId] then
		return
	end

	local quest = QuestConfig.getQuest(questId)
	if not quest then
		return
	end

	local goal = QuestConfig.getObjectiveGoal(questId)
	local progress = data.progressByQuest[questId] or 0
	if progress < goal then
		return
	end

	if quest.reward and quest.reward.money and quest.reward.money > 0 then
		local ok, MoneyService = pcall(function()
			return require(script.Parent.MoneyService)
		end)
		if ok then
			MoneyService.AddMoney(player, quest.reward.money, "quest")
		end
	end

	data.completed[questId] = true
	isDirty[player] = true
	tryAdvanceChainStage(data, quest.chainId)
	fireUpdated(player)
end

local function claimRecoveryReward(player, claimId)
	local data = playerData[player]
	if not data or typeof(claimId) ~= "string" then
		return
	end

	local index = nil
	local claim = nil
	for i, entry in ipairs(data.recoveryClaims) do
		if entry.id == claimId then
			index = i
			claim = entry
			break
		end
	end
	if not index or not claim then
		return
	end

	-- If this recovery requires granting an item, validate inventory first.
	if typeof(claim.itemId) == "string" and (tonumber(claim.itemAmount) or 1) > 0 then
		local okInventory, InventoryService = pcall(function()
			return require(script.Parent.InventoryService)
		end)
		if not okInventory then
			return
		end
		local granted = InventoryService.GrantCarriedItem(player, claim.itemId, tonumber(claim.itemAmount) or 1)
		if granted <= 0 then
			return
		end
	end

	if (tonumber(claim.money) or 0) > 0 then
		local okMoney, MoneyService = pcall(function()
			return require(script.Parent.MoneyService)
		end)
		if okMoney then
			MoneyService.AddMoney(player, tonumber(claim.money) or 0, "quest")
		end
	end

	if (tonumber(claim.xp) or 0) > 0 and typeof(claim.xpJobId) == "string" then
		local okJob, JobService = pcall(function()
			return require(script.Parent.JobService)
		end)
		if okJob then
			JobService.AddXp(player, claim.xpJobId, tonumber(claim.xp) or 0)
		end
	end

	table.remove(data.recoveryClaims, index)
	isDirty[player] = true
	fireUpdated(player)
end

function QuestService.EnqueueRecoveryClaim(player, claim)
	if not player or typeof(claim) ~= "table" then
		return false
	end

	if not playerData[player] then
		loadPlayer(player)
	end
	local data = playerData[player]
	if not data then
		return false
	end

	local claimId = newRecoveryClaimId(player)
	table.insert(data.recoveryClaims, {
		id = claimId,
		title = typeof(claim.title) == "string" and claim.title or "Recovered Reward",
		description = typeof(claim.description) == "string" and claim.description or "Claim this recovered reward.",
		money = tonumber(claim.money) or 0,
		xp = tonumber(claim.xp) or 0,
		xpJobId = typeof(claim.xpJobId) == "string" and claim.xpJobId or nil,
		itemId = typeof(claim.itemId) == "string" and claim.itemId or nil,
		itemAmount = math.max(1, math.floor(tonumber(claim.itemAmount) or 1)),
	})
	isDirty[player] = true

	-- Save immediately for disconnect safety, since PlayerRemoving order across services is not guaranteed.
	savePlayer(player)
	fireUpdated(player)
	return true
end

local function matchesFilters(objective, eventData)
	if typeof(objective) ~= "table" then
		return false
	end
	local filters = objective.filters
	if typeof(filters) ~= "table" then
		return true
	end

	if typeof(filters.minSizeTier) == "number" then
		local sizeId = eventData and eventData.sizeId
		local tier = sizeId and SIZE_TIER_BY_ID[sizeId] or 0
		if tier < filters.minSizeTier then
			return false
		end
	end

	if typeof(filters.minRarityTier) == "number" then
		local rarity = eventData and eventData.rarity
		if not rarity and eventData and typeof(eventData.fishItemId) == "string" then
			local fishMeta = FishingConfig.FishByItemId[eventData.fishItemId]
			rarity = fishMeta and fishMeta.rarity or nil
		end
		local tier = rarity and RARITY_TIER[rarity] or 0
		if tier < filters.minRarityTier then
			return false
		end
	end

	if typeof(filters.fishItemIds) == "table" then
		local fishItemId = eventData and eventData.fishItemId
		local allowed = false
		if fishItemId then
			for _, allowedId in ipairs(filters.fishItemIds) do
				if allowedId == fishItemId then
					allowed = true
					break
				end
			end
		end
		if not allowed then
			return false
		end
	end

	return true
end

local function advanceQuestProgress(player, questId, delta, allowInactive, ignoreJobLock)
	local data = playerData[player]
	if not data then
		return
	end
	if not allowInactive and not isQuestActive(data, questId) then
		return
	end
	if data.completed[questId] then
		return
	end

	local quest = QuestConfig.getQuest(questId)
	if not quest then
		return
	end

	if not ignoreJobLock then
		local locked = isQuestLocked(player, quest)
		if locked then
			return
		end
	end

	if typeof(quest.objective) ~= "table" then
		return
	end

	local goal = QuestConfig.getObjectiveGoal(questId)
	local current = data.progressByQuest[questId] or 0
	local updated = math.clamp(current + math.max(0, math.floor(delta or 1)), 0, goal)
	if updated ~= current then
		data.progressByQuest[questId] = updated
		isDirty[player] = true
	end
end

local handleVisitNpcObjective

function QuestService.NotifyObjectiveEvent(player, eventType, eventData)
	local data = playerData[player]
	if not data then
		return
	end

	local changed = false
	for questId, quest in pairs(QuestConfig.Quests) do
		if data.completed[questId] then
			continue
		end
		local quest = QuestConfig.getQuest(questId)
		local objective = quest and quest.objective
		if objective then
			if objective.type == "count" and objective.event == eventType and matchesFilters(objective, eventData) then
				local before = data.progressByQuest[questId] or 0
				advanceQuestProgress(player, questId, 1, true, true)
				if (data.progressByQuest[questId] or 0) ~= before then
					changed = true
				end
			elseif objective.type == "time" and eventType == "time_tick" then
				local before = data.progressByQuest[questId] or 0
				advanceQuestProgress(player, questId, 1, true, true)
				if (data.progressByQuest[questId] or 0) ~= before then
					changed = true
				end
			end
		end
	end

	if changed then
		fireUpdated(player)
	end
end

function QuestService.NotifyJobChanged(player)
	local jobId = getJobId(player)
	local giverTag = jobId and JOB_GIVER_TAG_BY_JOB[jobId] or nil
	if giverTag then
		handleVisitNpcObjective(player, {
			tag = giverTag,
			skipDistanceCheck = true,
		})
	end
	fireUpdated(player)
end

handleVisitNpcObjective = function(player, payload)

	local tag = payload.tag
	if typeof(tag) ~= "string" then
		return
	end

	local skipDistanceCheck = payload.skipDistanceCheck == true

	if not skipDistanceCheck then
		local character = player.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if not rootPart then
			return
		end

		local close = false
		for _, tagged in ipairs(CollectionService:GetTagged(tag)) do
			if tagged:IsDescendantOf(workspace) then
				local basePart = tagged:IsA("BasePart") and tagged
					or (tagged:IsA("Model") and (tagged.PrimaryPart or tagged:FindFirstChildWhichIsA("BasePart", true)))
					or tagged:FindFirstChildWhichIsA("BasePart", true)
				if basePart then
					local dist = (rootPart.Position - basePart.Position).Magnitude
					if dist <= NPC_VISIT_DISTANCE then
						close = true
						break
					end
				end
			end
		end

		if not close then
			return
		end
	end

	local data = playerData[player]
	if not data then
		return
	end

	local activeQuestIds = getActiveQuestIds(data)
	local changed = false
	for _, questId in ipairs(activeQuestIds) do
		local quest = QuestConfig.getQuest(questId)
		local objective = quest and quest.objective
		if objective and objective.type == "visit_npc" and objective.tag == tag then
			local before = data.progressByQuest[questId] or 0
			advanceQuestProgress(player, questId, 1)
			if (data.progressByQuest[questId] or 0) ~= before then
				changed = true
			end
		end
	end

	if changed then
		fireUpdated(player)
	end
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "ClaimReward" then
		if payload.claimType == "recovery" then
			claimRecoveryReward(player, payload.claimId)
		else
			claimReward(player, payload.questId)
		end
		return
	end

	if action == "ObjectiveEvent" and payload.eventType == "visit_npc" then
		handleVisitNpcObjective(player, payload)
		return
	end
end

local function startTimeTicker()
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in ipairs(Players:GetPlayers()) do
				QuestService.NotifyObjectiveEvent(player, "time_tick", nil)
			end
		end
	end)
end

function QuestService.Init()
	local folder = Instance.new("Folder")
	folder.Name = QuestRemotes.FolderName
	folder.Parent = ReplicatedStorage

	local getSnapshotRemote = Instance.new("RemoteFunction")
	getSnapshotRemote.Name = QuestRemotes.GetSnapshot
	getSnapshotRemote.Parent = folder

	local actionRemote = Instance.new("RemoteEvent")
	actionRemote.Name = QuestRemotes.Action
	actionRemote.Parent = folder

	local updatedRemote = Instance.new("RemoteEvent")
	updatedRemote.Name = QuestRemotes.Updated
	updatedRemote.Parent = folder

	remotes.GetSnapshot = getSnapshotRemote
	remotes.Action = actionRemote
	remotes.Updated = updatedRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return buildSnapshot(player)
	end

	actionRemote.OnServerEvent:Connect(handleAction)

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
		fireUpdated(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		savePlayer(player)
		playerData[player] = nil
		isDirty[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			loadPlayer(player)
			fireUpdated(player)
		end)
	end

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				task.spawn(savePlayer, player)
			end
		end
	end)

	startTimeTicker()
end

return QuestService
