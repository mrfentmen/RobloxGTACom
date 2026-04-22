local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local PhoneRemotes = require(ReplicatedStorage.Shared.PhoneRemotes)

local MoneyService = require(script.Parent:WaitForChild("MoneyService"))
local JobService = require(script.Parent:WaitForChild("JobService"))

local PhoneService = {}

local REFRESH_SECONDS = 15

local APP_DEFINITIONS = {
	{ id = "home",      displayName = "Home",      starter = true },
	{ id = "contacts",  displayName = "Contacts"  },
	{ id = "messenger", displayName = "Messenger" },
	{ id = "map",       displayName = "Map"       },
	{ id = "phone",     displayName = "Phone"     },
	{ id = "settings",  displayName = "Settings"  },
}

local APP_LOOKUP = {}
for _, app in ipairs(APP_DEFINITIONS) do
	APP_LOOKUP[app.id] = app
end

local playerState = {}
local remotes = {}

local function getState(player)
	local state = playerState[player]
	if state then
		return state
	end

	state = {
		isOpen = false,
		activeApp = "home",
	}
	playerState[player] = state
	return state
end

local function getClockText()
	return os.date("%H:%M")
end

local function buildAppsSnapshot(activeApp)
	local apps = table.create(#APP_DEFINITIONS)
	for _, app in ipairs(APP_DEFINITIONS) do
		table.insert(apps, {
			id = app.id,
			displayName = app.displayName,
			isActive = app.id == activeApp,
			isStarter = app.starter == true,
		})
	end
	return apps
end

local function buildSnapshot(player)
	local state = getState(player)
	local moneySnapshot = MoneyService.GetSnapshot(player)
	local activeJobId = JobService.GetJobId(player)
	local activeJobLevel = JobService.GetJobLevel(player, activeJobId)
	local activeJobConfig = JobConfig.Jobs[activeJobId]

	return {
		isOpen = state.isOpen,
		activeApp = state.activeApp,
		clockText = getClockText(),
		walletMoney = moneySnapshot.walletMoney or 0,
		bankMoney = moneySnapshot.bankMoney or 0,
		activeJobId = activeJobId,
		activeJobName = activeJobConfig and activeJobConfig.displayName or activeJobId,
		activeJobLevel = activeJobLevel,
		activeJobSummary = JobConfig.getProgressSummary(activeJobId, activeJobLevel),
		apps = buildAppsSnapshot(state.activeApp),
	}
end

local function fireUpdated(player)
	if not remotes.updated then
		return
	end
	remotes.updated:FireClient(player, buildSnapshot(player))
end

local function hookPlayer(player)
	getState(player)
	player.CharacterRemoving:Connect(function()
		local state = playerState[player]
		if state then
			state.isOpen = false
		end
	end)
	player.CharacterAdded:Connect(function()
		fireUpdated(player)
	end)
	fireUpdated(player)
end

local function sendNotice(player, message)
	if remotes.notice then
		remotes.notice:FireClient(player, message)
	end
end

local function setActiveApp(player, appId)
	local state = getState(player)
	if not APP_LOOKUP[appId] then
		sendNotice(player, "That app is not available yet")
		return false
	end
	state.activeApp = appId
	state.isOpen = true
	fireUpdated(player)
	return true
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	local state = getState(player)

	if action == "ToggleOpen" then
		state.isOpen = not state.isOpen
		if state.isOpen and not APP_LOOKUP[state.activeApp] then
			state.activeApp = "home"
		end
		fireUpdated(player)
		return
	end

	if action == "SetOpen" then
		state.isOpen = payload.isOpen == true
		if state.isOpen and not APP_LOOKUP[state.activeApp] then
			state.activeApp = "home"
		end
		fireUpdated(player)
		return
	end

	if action == "ClosePhone" then
		state.isOpen = false
		fireUpdated(player)
		return
	end

	if action == "ReturnHome" then
		state.isOpen = true
		state.activeApp = "home"
		fireUpdated(player)
		return
	end

	if action == "OpenApp" then
		local appId = typeof(payload.appId) == "string" and string.lower(payload.appId) or ""
		if appId ~= "" then
			setActiveApp(player, appId)
		end
		return
	end

	if action == "RequestSync" then
		fireUpdated(player)
		return
	end
end

local function ensureRemote(folder, className, remoteName)
	local remote = folder:FindFirstChild(remoteName)
	if remote and not remote:IsA(className) then
		remote:Destroy()
		remote = nil
	end
	if not remote then
		remote = Instance.new(className)
		remote.Name = remoteName
		remote.Parent = folder
	end
	return remote
end

function PhoneService.GetSnapshot(player)
	return buildSnapshot(player)
end

function PhoneService.OpenApp(player, appId)
	if typeof(appId) ~= "string" then
		return false
	end
	return setActiveApp(player, string.lower(appId))
end

function PhoneService.SetOpen(player, isOpen)
	local state = getState(player)
	state.isOpen = isOpen == true
	fireUpdated(player)
end

function PhoneService.Init()
	local folder = ReplicatedStorage:FindFirstChild(PhoneRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = PhoneRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local getSnapshotRemote = ensureRemote(folder, "RemoteFunction", PhoneRemotes.GetSnapshot)
	local actionRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Action)
	local updatedRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Updated)
	local noticeRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Notice)

	remotes.getSnapshot = getSnapshotRemote
	remotes.action = actionRemote
	remotes.updated = updatedRemote
	remotes.notice = noticeRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return buildSnapshot(player)
	end

	actionRemote.OnServerEvent:Connect(handleAction)

	Players.PlayerAdded:Connect(function(player)
		hookPlayer(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		playerState[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end

	task.spawn(function()
		while true do
			task.wait(REFRESH_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				local state = playerState[player]
				if state and state.isOpen then
					fireUpdated(player)
				end
			end
		end
	end)
end

return PhoneService