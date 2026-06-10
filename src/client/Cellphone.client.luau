--[[
	CELLPHONE CLIENT (Thin Controller)
	
	Responsibilities:
	  - Phone open/close state and snapshot sync
	  - Panel visibility and app routing
	  - Navigation history stack
	  - Diagnostics reporting
	
	Other modules:
	  - PhonePanels.client.luau: all phone panel rendering and phone button wiring
	  - PhoneHud.client.luau: HUD-level wiring (PhoneTrigger, StartMenu, keyboard shortcuts)
	  - PhoneMap.client.luau: map minimap and heading updates
	  - PhoneService.luau: server-side phone state, calls, messaging, settings
--]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService        = game:GetService("RunService")

local ENABLE_PHONE_DIAGNOSTICS = RunService:IsStudio()

print("[Cellphone] Initializing...")

local ok_req, PhoneRemotes = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneRemotes"))
end)
if not ok_req then
	warn("[Cellphone] Failed to require PhoneRemotes:", PhoneRemotes)
	return
end
print("[Cellphone] PhoneRemotes loaded")

-- GUI tags used for panel visibility toggling
local TAG_PROFILE_GUI = "ProfileGUI"
local TAG_MESSAGES_GUI = "MessagesGUI"
local TAG_MESSENGER_GUI = "MessengerGUI"
local TAG_SETTINGS_GUI = "SettingsGUI"
local TAG_MAP_GUI = "MapGUI"
local TAG_REALTY_GUI = "RealtyGUI"

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(PhoneRemotes.FolderName, 10)
if not remoteFolder then
	warn("[Cellphone] Remote folder not found - is PhoneService.Init() running on server?")
	return
end
print("[Cellphone] Remote folder found, wiring remotes...")

local getSnapshotRemote = remoteFolder:WaitForChild(PhoneRemotes.GetSnapshot)
local actionRemote = remoteFolder:WaitForChild(PhoneRemotes.Action)
local updatedRemote = remoteFolder:WaitForChild(PhoneRemotes.Updated)
local noticeRemote = remoteFolder:WaitForChild(PhoneRemotes.Notice)
local diagnosticsRemote = remoteFolder:FindFirstChild(PhoneRemotes.Diagnostics)
print("[Cellphone] All remotes ready")

-- Runtime state
local currentSnapshot = nil
local phoneGui = nil
local phoneRootFrame = nil
local phoneModelFrame = nil
local phoneAppGrid = nil
local appHistoryStack = {}
local lastKnownActiveApp = "home"
local lastDiagnosticsHeartbeatAt = 0
local lastDiagnosticsSnapshotAt = 0
local lastMessengerFrameLogKey = ""
local chromeEnforcerBound = false
local CLOCK_TEXT_LIGHT = Color3.fromRGB(255, 255, 255)
local CLOCK_TEXT_DARK = Color3.fromRGB(0, 0, 0)

-- ============================================================================
-- Helpers
-- ============================================================================

local function findFirstDescendantByName(root, childName)
	if not root then
		return nil
	end
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == childName then
			return descendant
		end
	end
	return nil
end

local function setTaggedGuiVisible(tagName, visible)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(playerGui) then
			if tagged:IsA("ScreenGui") then
				tagged.Enabled = visible
			elseif tagged:IsA("GuiObject") then
				tagged.Visible = visible
			end
		end
	end
end

local function setGuiObjectVisible(instance, visible)
	if instance and instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function setGuiVisible(instance, visible)
	if not instance then
		return
	end
	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
	elseif instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function getPhoneModelFrames()
	local results = {}
	local seen = {}

	local function addModel(instance)
		if not instance or seen[instance] then
			return
		end
		if instance:IsA("GuiObject") and (not phoneRootFrame or instance:IsDescendantOf(phoneRootFrame)) then
			seen[instance] = true
			table.insert(results, instance)
		end
	end

	addModel(phoneModelFrame)
	if phoneRootFrame then
		addModel(phoneRootFrame:FindFirstChild("PhoneModel"))
	end
	for _, tagged in ipairs(CollectionService:GetTagged("PhoneModel")) do
		addModel(tagged)
	end

	return results
end

local function isAnyTaggedUiVisible(tagName)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(playerGui) then
			if tagged:IsA("ScreenGui") then
				if tagged.Enabled then
					return true
				end
			elseif tagged:IsA("GuiObject") then
				if tagged.Visible then
					return true
				end
			elseif tagged:IsA("LayerCollector") then
				if tagged.Enabled then
					return true
				end
			end
		end
	end
	return false
end

local function isClockTextGui(instance)
	return instance and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox"))
end

local function normalizeAppId(appId)
	if typeof(appId) ~= "string" then
		return "home"
	end
	local folded = string.lower(appId)
	if folded == "" then
		return "home"
	end
	return folded
end

local function normalizeUserId(value)
	local n = tonumber(value)
	if not n then
		return nil
	end
	n = math.floor(n)
	if RunService:IsStudio() then
		if n == 0 then
			return nil
		end
		return n
	end
	if n <= 0 then
		return nil
	end
	return n
end

local function pushHistory(appId)
	local normalized = normalizeAppId(appId)
	if appHistoryStack[#appHistoryStack] == normalized then
		return
	end
	table.insert(appHistoryStack, normalized)
end

local function popHistoryFor(currentApp)
	local current = normalizeAppId(currentApp)
	while #appHistoryStack > 0 do
		local previous = table.remove(appHistoryStack)
		if previous ~= current then
			return previous
		end
	end
	return nil
end

local function syncHistoryFromSnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	local newApp = normalizeAppId(snapshot.activeApp)
	if newApp ~= lastKnownActiveApp then
		pushHistory(lastKnownActiveApp)
		lastKnownActiveApp = newApp
	end
end

local function getActivePanelName(activeApp)
	local app = string.lower(tostring(activeApp or "home"))
	if app == "home" then
		return "Home"
	end
	if app == "profile" then
		return "Profile"
	end
	if app == "messenger" then
		return "Messenger"
	end
	if app == "map" then
		return "MiniMap"
	end
	if app == "phone" then
		return "Calls"
	end
	if app == "settings" then
		return "Settings"
	end
	return "Home"
end

local function applySharedTimeColor(targetPanelName, snapshot)
	if not phoneModelFrame then
		return
	end
	local callInfo = typeof(snapshot) == "table" and typeof(snapshot.call) == "table" and snapshot.call or nil
	local callActive = callInfo and callInfo.status ~= "idle"
	local hasConversation = typeof(snapshot) == "table" and normalizeUserId(snapshot.activeConversationUserId) ~= nil
	local realtyPanel = phoneModelFrame:FindFirstChild("Realty")
	local realtyVisible = realtyPanel and realtyPanel:IsA("GuiObject") and realtyPanel.Visible
	local desiredColor = CLOCK_TEXT_DARK

	if targetPanelName == "Home" and not realtyVisible
		or targetPanelName == "MiniMap"
		or targetPanelName == "StartCall"
		or targetPanelName == "Calling"
		or (targetPanelName == "Messenger" and hasConversation)
		or (targetPanelName == "Calls" and callActive)
	then
		desiredColor = CLOCK_TEXT_LIGHT
	end

	for _, desc in ipairs(phoneModelFrame:GetDescendants()) do
		if desc.Name == "Time" and isClockTextGui(desc) then
			desc.TextColor3 = desiredColor
		end
	end
end

local function applyPhoneVisualState(snapshot)
	if not phoneGui or typeof(snapshot) ~= "table" then
		return
	end

	if not phoneRootFrame then
		local candidate = phoneGui:FindFirstChild("Frame")
		if candidate and candidate:IsA("GuiObject") then phoneRootFrame = candidate end
	end
	if not phoneModelFrame and phoneRootFrame then
		local modelFrames = getPhoneModelFrames()
		phoneModelFrame = modelFrames[1]
	end
	if not phoneAppGrid and phoneModelFrame then
		local candidate = phoneModelFrame:FindFirstChild("Frame")
		if candidate and candidate:IsA("GuiObject") then phoneAppGrid = candidate end
	end

	local isOpen = snapshot.isOpen == true
	local callInfo = typeof(snapshot.call) == "table" and snapshot.call or nil
	local activeConversationUserId = normalizeUserId(snapshot.activeConversationUserId)
	local hasActiveConversation = activeConversationUserId ~= nil
	local isIncomingRinging = callInfo
		and callInfo.status == "ringing"
		and callInfo.direction == "incoming"
	local uiEnabled      = isOpen or isIncomingRinging == true
	local showPhoneModel = isOpen
	local targetPanelName = getActivePanelName(snapshot.activeApp)
	local phoneModelFrames = getPhoneModelFrames()
	if not phoneModelFrame then
		phoneModelFrame = phoneModelFrames[1]
	end

	phoneGui.Enabled = uiEnabled
	setGuiObjectVisible(phoneRootFrame,  uiEnabled)
	for _, frame in ipairs(phoneModelFrames) do
		setGuiObjectVisible(frame, showPhoneModel)
	end
	setGuiObjectVisible(phoneAppGrid,    showPhoneModel)

	if not uiEnabled then return end

	-- Panel switching
	if phoneModelFrame then
		local foundAnyPanel   = false
		local inCall = callInfo and callInfo.status ~= "idle"
		local onHomePanel = targetPanelName == "Home"
		local realtyOverlayVisible = showPhoneModel and isAnyTaggedUiVisible(TAG_REALTY_GUI)
		local suppressNavForHome = onHomePanel and not realtyOverlayVisible
		for _, child in ipairs(phoneModelFrame:GetChildren()) do
			if child:IsA("GuiObject") then
				local name = child.Name
				if CollectionService:HasTag(child, "PhoneBackButton") or CollectionService:HasTag(child, "PhoneHomeButton") then
					child.Visible = showPhoneModel and not inCall and not suppressNavForHome
				elseif name == "Bg" or name == "Frame" then
					child.Visible = showPhoneModel
				elseif name == "Home" or name == "Profile" or name == "Messenger"
					or name == "Messages" or name == "Map" or name == "MiniMap" or name == "Phone"
					or name == "Calls" or name == "Calling" or name == "Settings"
					or name == "BlockUser" or name == "StartCall"
				then
					local isMessengerList = targetPanelName == "Messenger" and not hasActiveConversation and name == "Messages"
					local isMessengerThread = targetPanelName == "Messenger" and hasActiveConversation and name == "Messenger"
					local isMapPanel = targetPanelName == "MiniMap" and (name == "MiniMap" or name == "Map")
					local isHomeUnderRealty = targetPanelName == "Home" and name == "Home" and realtyOverlayVisible
					local shouldShow = showPhoneModel and (
						(targetPanelName ~= "Messenger" and name == targetPanelName)
						or isMapPanel
						or isMessengerList
						or isMessengerThread
						or (targetPanelName == "Calls" and (name == "Calls" or name == "Calling" or name == "Phone" or name == "StartCall"))
					) and not isHomeUnderRealty
					child.Visible  = shouldShow
					foundAnyPanel  = foundAnyPanel or shouldShow
				end
			end
		end
		if showPhoneModel and not foundAnyPanel and not realtyOverlayVisible then
			local homePanel = phoneModelFrame:FindFirstChild("Home")
			if homePanel and homePanel:IsA("GuiObject") then homePanel.Visible = true end
		end

		-- Calls app uses two top-level containers. Keep them mutually exclusive
		-- to avoid overlap/flicker during snapshot transitions.
		if targetPanelName == "Calls" then
			local callsContainer = phoneModelFrame:FindFirstChild("Calls")
			local startCallContainer = phoneModelFrame:FindFirstChild("StartCall")
			if callsContainer and callsContainer:IsA("GuiObject") then
				callsContainer.Visible = showPhoneModel and not inCall
			end
			if startCallContainer and startCallContainer:IsA("GuiObject") then
				startCallContainer.Visible = showPhoneModel and inCall
			end
		end
	end

	applySharedTimeColor(targetPanelName, snapshot)

	-- Tagged overlay GUIs
	local app = normalizeAppId(snapshot.activeApp)

	local profileVisible = showPhoneModel and app == "profile"
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_PROFILE_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, profileVisible) end
	end

	local messagesVisible = showPhoneModel and app == "messenger" and not hasActiveConversation
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_MESSAGES_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, messagesVisible) end
	end

	local messengerVisible = showPhoneModel and app == "messenger" and hasActiveConversation
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_MESSENGER_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, messengerVisible) end
	end

	-- Messaging frame route diagnostics (deduplicated to avoid log spam)
	do
		local modelMessagesVisible = false
		local modelMessengerVisible = false
		if phoneModelFrame then
			local modelMessages = phoneModelFrame:FindFirstChild("Messages")
			local modelMessenger = phoneModelFrame:FindFirstChild("Messenger")
			modelMessagesVisible = modelMessages and modelMessages:IsA("GuiObject") and modelMessages.Visible or false
			modelMessengerVisible = modelMessenger and modelMessenger:IsA("GuiObject") and modelMessenger.Visible or false
		end
		local logKey = table.concat({
			tostring(snapshot.activeApp),
			tostring(activeConversationUserId),
			tostring(targetPanelName),
			tostring(messagesVisible),
			tostring(messengerVisible),
			tostring(modelMessagesVisible),
			tostring(modelMessengerVisible),
		}, "|")
		if logKey ~= lastMessengerFrameLogKey then
			lastMessengerFrameLogKey = logKey
			if ENABLE_PHONE_DIAGNOSTICS then
				print(string.format(
					"[MessengerFrameDiag] activeApp=%s activeConversationUserId=%s targetPanel=%s tagged(MessagesGUI)=%s tagged(MessengerGUI)=%s model(Messages)=%s model(Messenger)=%s",
					tostring(snapshot.activeApp),
					tostring(activeConversationUserId),
					tostring(targetPanelName),
					tostring(messagesVisible),
					tostring(messengerVisible),
					tostring(modelMessagesVisible),
					tostring(modelMessengerVisible)
				))
			end
		end
	end

	local settingsVisible = showPhoneModel and app == "settings"
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_SETTINGS_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, settingsVisible) end
	end

	local mapVisible = showPhoneModel and app == "map"
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_MAP_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			setGuiVisible(tagged, mapVisible)
			if mapVisible then
				local fn = playerGui:FindFirstChild("MapEnsureInit")
				if fn and fn:IsA("BindableFunction") then
					fn:Invoke(tagged)
				end
			end
		end
	end
end

-- ============================================================================
-- Actions & State
-- ============================================================================

local function sendDiagnostics(kind, summary)
	if not ENABLE_PHONE_DIAGNOSTICS then
		return
	end
	if not diagnosticsRemote then
		return
	end
	if typeof(summary) ~= "string" then
		summary = tostring(summary)
	end
	diagnosticsRemote:FireServer({
		kind = kind,
		summary = summary,
	})
end

local function fireAction(action, extra)
	local payload = extra or {}
	payload.action = action
	sendDiagnostics("action", action)
	if ENABLE_PHONE_DIAGNOSTICS then
		print(string.format("[Cellphone] fireAction → %s", action))
	end
	actionRemote:FireServer(payload)
end

local function openApp(appId)
	fireAction("OpenApp", { appId = normalizeAppId(appId) })
end

local function goPhoneHome()
	fireAction("ReturnHome")
end

local function goPhoneBack()
	local currentApp = currentSnapshot and currentSnapshot.activeApp or lastKnownActiveApp
	local previousApp = popHistoryFor(currentApp)
	if previousApp then
		openApp(previousApp)
		return
	end
	goPhoneHome()
end

local function applySnapshot(snapshot)
	currentSnapshot = snapshot
	if typeof(snapshot) ~= "table" then
		warn("[Cellphone] applySnapshot received non-table:", typeof(snapshot))
		return
	end
	snapshot.activeConversationUserId = normalizeUserId(snapshot.activeConversationUserId)
	syncHistoryFromSnapshot(snapshot)
	local nowClock = os.clock()
	if (nowClock - lastDiagnosticsSnapshotAt) >= 1.5 then
		lastDiagnosticsSnapshotAt = nowClock
		sendDiagnostics("snapshot", string.format("open=%s app=%s", tostring(snapshot.isOpen == true), tostring(snapshot.activeApp)))
	end
	local callInfo = (typeof(snapshot.call) == "table") and snapshot.call or nil
	local isIncomingRinging = callInfo and callInfo.status == "ringing" and callInfo.direction == "incoming"
	if snapshot.isOpen ~= true and not isIncomingRinging then
		if phoneGui then
			phoneGui.Enabled = false
		end
		return
	end
	if phoneGui then
		applyPhoneVisualState(snapshot)
	end
end

local function bindPhoneGuiRefs()
	local resolvedPhoneGui = playerGui:FindFirstChild("PhoneGUI")
	if not (resolvedPhoneGui and resolvedPhoneGui:IsA("ScreenGui")) then
		return false
	end

	resolvedPhoneGui.ResetOnSpawn = false
	phoneGui = resolvedPhoneGui

	local rootFrame = phoneGui:FindFirstChild("Frame")
	if not (rootFrame and rootFrame:IsA("GuiObject")) then
		return false
	end

	local phoneModel = rootFrame:FindFirstChild("PhoneModel")
	if not (phoneModel and phoneModel:IsA("GuiObject")) then
		return false
	end

	local appGrid = phoneModel:FindFirstChild("Frame")
	if not (appGrid and appGrid:IsA("GuiObject")) then
		appGrid = phoneModel
	end

	phoneRootFrame = rootFrame
	phoneModelFrame = phoneModel
	phoneAppGrid = appGrid

	if currentSnapshot then
		applyPhoneVisualState(currentSnapshot)
	else
		setGuiObjectVisible(phoneRootFrame, false)
		setGuiObjectVisible(phoneModelFrame, false)
		setGuiObjectVisible(phoneAppGrid, false)
	end

	return true
end

task.spawn(function()
	if not ENABLE_PHONE_DIAGNOSTICS then
		return
	end
	while true do
		task.wait(1)
		if diagnosticsRemote then
			local nowClock = os.clock()
			if (nowClock - lastDiagnosticsHeartbeatAt) >= 1 then
				lastDiagnosticsHeartbeatAt = nowClock
				local snap = currentSnapshot
				local appName = (typeof(snap) == "table" and snap.activeApp) or "nil"
				sendDiagnostics("heartbeat", string.format("app=%s", tostring(appName)))
			end
		end
	end
end)

-- ============================================================================
-- Remote Event Listeners
-- ============================================================================

updatedRemote.OnClientEvent:Connect(function(snapshot)
	applySnapshot(snapshot)
end)

noticeRemote.OnClientEvent:Connect(function(message)
	if typeof(message) == "string" and message ~= "" then
		print(string.format("[Phone] %s", message))
	end
end)

-- ============================================================================
-- Startup Bootstrap
-- ============================================================================

print("[Cellphone] Starting UI bootstrap...")

local function bootstrapPhoneUi()
	if not localPlayer.Character then
		localPlayer.CharacterAdded:Wait()
	end
	task.wait()

	print("[Cellphone] Waiting for PhoneGUI...")
	phoneGui = playerGui:WaitForChild("PhoneGUI") :: ScreenGui
	if not bindPhoneGuiRefs() then
		warn("[Cellphone] Failed to resolve PhoneGUI refs")
		return
	end

	if not chromeEnforcerBound then
		chromeEnforcerBound = true
		local elapsed = 0
		RunService.RenderStepped:Connect(function(dt)
			elapsed += dt
			if elapsed < 0.1 then
				return
			end
			elapsed = 0
			if phoneGui and typeof(currentSnapshot) == "table" then
				applyPhoneVisualState(currentSnapshot)
			end
		end)
	end

	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok and typeof(snapshot) == "table" then
		print("[Cellphone] Initial snapshot received")
		applySnapshot(snapshot)
	else
		warn("[Cellphone] Failed to fetch initial snapshot, requesting sync")
		fireAction("RequestSync")
	end
	
	print("[Cellphone] Ready chrome-enforcer-v1")
end

task.spawn(bootstrapPhoneUi)

localPlayer.CharacterAdded:Connect(function()
	task.defer(function()
		bindPhoneGuiRefs()
		if typeof(currentSnapshot) == "table" then
			applyPhoneVisualState(currentSnapshot)
		end
	end)
end)

playerGui.ChildAdded:Connect(function(child)
	if child.Name == "PhoneGUI" then
		task.defer(function()
			if bindPhoneGuiRefs() and typeof(currentSnapshot) == "table" then
				applyPhoneVisualState(currentSnapshot)
			end
		end)
	end
end)