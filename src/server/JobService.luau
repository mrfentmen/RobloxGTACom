local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local JobRemotes = require(ReplicatedStorage.Shared.JobRemotes)
local AdminConfig = require(ReplicatedStorage.Shared.AdminConfig)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

local JobService = {}

local DATASTORE_NAME = "PlayerJobs_v2"
local AUTOSAVE_SECONDS = 60

local jobStore = DataStoreAdapter.GetDataStore(DATASTORE_NAME)
local playerData = {}
local isDirty    = {}
local remotes: any = {}
local starterRewardClaimHandlers = {}

-- ── Helpers ─────────────────────────────────────────────────────────────────

local function keyForPlayer(player)
	return string.format("u_%d", player.UserId)
end

local function defaultData()
	return {
		activeJobId = JobConfig.JobOrder[1],
		starterRewardsClaimed = {},
		jobs = {
			fishing = { totalXp = 0 },
			burglary = { totalXp = 0 },
			hacking = { totalXp = 0 },
		},
	}
end

local function sanitizeData(raw)
	local data = defaultData()
	if typeof(raw) ~= "table" then
		return data
	end

	local activeJobId = raw.activeJobId
	if typeof(activeJobId) == "string" and JobConfig.isValidJob(activeJobId) then
		data.activeJobId = activeJobId
	end

	if typeof(raw.jobs) == "table" then
		for _, jobId in ipairs(JobConfig.JobOrder) do
			local entry = raw.jobs[jobId]
			local totalXp = 0
			if typeof(entry) == "table" and typeof(entry.totalXp) == "number" then
				totalXp = math.max(0, math.floor(entry.totalXp))
			end
			data.jobs[jobId] = { totalXp = totalXp }
		end
	elseif typeof(raw.totalXp) == "number" then
		local legacyJobId = typeof(raw.jobId) == "string" and raw.jobId or data.activeJobId
		if not JobConfig.isValidJob(legacyJobId) then
			legacyJobId = data.activeJobId
		end
		data.activeJobId = legacyJobId
		data.jobs[legacyJobId] = { totalXp = math.max(0, math.floor(raw.totalXp)) }
	end

	if typeof(raw.starterRewardsClaimed) == "table" then
		for jobId, claimed in pairs(raw.starterRewardsClaimed) do
			if JobConfig.isValidJob(jobId) and claimed == true then
				data.starterRewardsClaimed[jobId] = true
			end
		end
	end

	return data
end

local function loadPlayer(player)
	local key = keyForPlayer(player)
	local ok, result = pcall(function() return jobStore:GetAsync(key) end)
	if ok then
		playerData[player] = sanitizeData(result)
	else
		warn("[JobService] Load failed for", player.Name, "-", result)
		playerData[player] = defaultData()
	end
	isDirty[player] = false
end

local function savePlayer(player)
	if not isDirty[player] then return end
	local data = playerData[player]
	if not data then return end
	local ok, err = pcall(function()
		jobStore:SetAsync(keyForPlayer(player), {
			activeJobId = data.activeJobId,
			starterRewardsClaimed = data.starterRewardsClaimed,
			jobs = data.jobs,
		})
	end)
	if ok then
		isDirty[player] = false
	else
		warn("[JobService] Save failed for", player.Name, "-", err)
	end
end

local function buildJobProgress(jobId, totalXp)
	local level, xpProgress = JobConfig.levelFromTotalXp(totalXp)
	return {
		jobId = jobId,
		totalXp = totalXp,
		level = level,
		xpProgress = xpProgress,
		xpForNextLevel = JobConfig.xpBetweenLevels(level),
		payoutBonusPercent = JobConfig.getPayoutBonusPercent(jobId, level),
		unlockedSkills = JobConfig.getUnlockedSkills(jobId, level),
		progressSummary = JobConfig.getProgressSummary(jobId, level),
	}

	end

local function buildSnapshot(player)
	local data = playerData[player]
	if not data then return nil end

	local jobs = {}
	for _, jobId in ipairs(JobConfig.JobOrder) do
		jobs[jobId] = buildJobProgress(jobId, data.jobs[jobId].totalXp)
	end

	return {
		activeJobId = data.activeJobId,
		activeJob = jobs[data.activeJobId],
		starterRewardsClaimed = data.starterRewardsClaimed,
		jobs = jobs,
	}
end

local function fireUpdated(player)
	local snapshot = buildSnapshot(player)
	if snapshot then
		remotes.Updated:FireClient(player, snapshot)
	end
end

local function resolveTarget(sender, targetName)
	if targetName == "me" or targetName == "" then return sender end
	local lower = string.lower(targetName)
	for _, p in ipairs(Players:GetPlayers()) do
		if string.lower(p.Name):sub(1, #lower) == lower then return p end
	end
	return nil
end

local function tryClaimStarterReward(player, jobId, data)
	if not data or typeof(jobId) ~= "string" or data.starterRewardsClaimed[jobId] == true then
		return
	end

	for _, handler in ipairs(starterRewardClaimHandlers) do
		local ok, claimed = pcall(handler, player, jobId, data)
		if ok and claimed == true then
			data.starterRewardsClaimed[jobId] = true
			return
		end
	end
end

-- ── Action handler ───────────────────────────────────────────────────────────

local function handleAction(sender, payload)
	if typeof(payload) ~= "table" then return end

	local action = payload.action
	if action == "PlayerSetActiveJob" then
		local data = playerData[sender]
		if not data then
			return
		end

		local requestedJobId = typeof(payload.jobId) == "string" and payload.jobId or data.activeJobId
		if not JobConfig.isValidJob(requestedJobId) then
			requestedJobId = data.activeJobId
		end

		data.activeJobId = requestedJobId
		tryClaimStarterReward(sender, requestedJobId, data)
		isDirty[sender] = true
		fireUpdated(sender)
		-- Notify QuestService so locked quests re-evaluate their job requirement.
		local ok, QuestService = pcall(function() return require(script.Parent.QuestService) end)
		if ok then
			QuestService.NotifyJobChanged(sender)
		end
		return
	end

	if not RunService:IsStudio() and not AdminConfig.isAdmin(sender.UserId) then return end

	local targetName = typeof(payload.targetName) == "string" and payload.targetName or "me"
	local target = resolveTarget(sender, targetName)
	if not target then return end
	local data = playerData[target]
	if not data then return end

	local jobId = typeof(payload.jobId) == "string" and payload.jobId or data.activeJobId
	if not JobConfig.isValidJob(jobId) then
		jobId = data.activeJobId
	end

	if action == "SetActiveJob" or action == "SetJob" then
		data.activeJobId = jobId
		isDirty[target] = true
		fireUpdated(target)

	elseif action == "SetJobLevel" or action == "SetLevel" then
		local level = payload.level
		if typeof(level) ~= "number" then return end
		level = math.clamp(math.floor(level), 1, JobConfig.MAX_LEVEL)
		data.jobs[jobId].totalXp = JobConfig.totalXpForLevel(level)
		isDirty[target] = true
		fireUpdated(target)

	elseif action == "AddJobXP" or action == "AddXP" then
		local amount = payload.amount
		if typeof(amount) ~= "number" or amount <= 0 then return end
		data.jobs[jobId].totalXp += math.floor(amount)
		isDirty[target] = true
		fireUpdated(target)
	end
end

-- ── Public API ───────────────────────────────────────────────────────────────

function JobService.GetJobId(player)
	local data = playerData[player]
	return data and data.activeJobId or JobConfig.JobOrder[1]
end

function JobService.GetJobLevel(player, jobId)
	local data = playerData[player]
	if not data then
		return 1
	end
	jobId = jobId or data.activeJobId
	if not JobConfig.isValidJob(jobId) then
		return 1
	end
	local level = JobConfig.levelFromTotalXp(data.jobs[jobId].totalXp)
	return level
end

function JobService.HasClaimedStarterReward(player, jobId)
	local data = playerData[player]
	if not data or typeof(jobId) ~= "string" then
		return false
	end
	return data.starterRewardsClaimed[jobId] == true
end

function JobService.HasSkill(player, skillId, jobId)
	local data = playerData[player]
	if not data or typeof(skillId) ~= "string" then
		return false
	end
	jobId = jobId or data.activeJobId
	if not JobConfig.isValidJob(jobId) then
		return false
	end
	for _, unlockedSkillId in ipairs(JobConfig.getUnlockedSkills(jobId, JobService.GetJobLevel(player, jobId))) do
		if unlockedSkillId == skillId then
			return true
		end
	end
	return false
end

function JobService.AddXp(player, jobIdOrAmount, maybeAmount)
	local data = playerData[player]
	if not data then return end

	local jobId = data.activeJobId
	local amount = maybeAmount
	if amount == nil then
		amount = jobIdOrAmount
	else
		jobId = jobIdOrAmount
	end

	if not JobConfig.isValidJob(jobId) or typeof(amount) ~= "number" or amount <= 0 then
		return
	end

	data.jobs[jobId].totalXp += math.floor(amount)
	isDirty[player] = true
	fireUpdated(player)
end

function JobService.RegisterStarterRewardClaimHandler(handler)
	if typeof(handler) ~= "function" then
		return
	end
	table.insert(starterRewardClaimHandlers, handler)
end

-- ── Init ─────────────────────────────────────────────────────────────────────

function JobService.Init()
	local remoteFolder = Instance.new("Folder")
	remoteFolder.Name = JobRemotes.FolderName
	remoteFolder.Parent = ReplicatedStorage

	local getSnapshotRemote = Instance.new("RemoteFunction")
	getSnapshotRemote.Name = JobRemotes.GetSnapshot
	getSnapshotRemote.Parent = remoteFolder

	local actionRemote = Instance.new("RemoteEvent")
	actionRemote.Name = JobRemotes.Action
	actionRemote.Parent = remoteFolder

	local updatedRemote = Instance.new("RemoteEvent")
	updatedRemote.Name = JobRemotes.Updated
	updatedRemote.Parent = remoteFolder

	remotes.GetSnapshot = getSnapshotRemote
	remotes.Action      = actionRemote
	remotes.Updated     = updatedRemote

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
		isDirty[player]    = nil
	end)

	-- Catch players already in-game when running in Studio
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			loadPlayer(player)
			fireUpdated(player)
		end)
	end

	-- Autosave loop
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				task.spawn(savePlayer, player)
			end
		end
	end)
end

return JobService
