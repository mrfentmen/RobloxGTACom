-- ──────────────────────────────────────────────────────────────────────────────
-- Cellphone client
--
-- Phone UI :  PlayerGui > PhoneGUI (ScreenGui)
--               Frame
--                 UIAspectRatioConstraint
--                 PhoneModel (Frame)
--
-- HUD trigger:  PlayerGui > GUIHUD (ScreenGui)
--                 Frame > PhoneTrigger (ImageButton)
--
-- Hotkeys:  P = toggle  |  Escape = close
-- ──────────────────────────────────────────────────────────────────────────────

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

print("[Cellphone] Script started")

local ok_req, PhoneRemotes = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneRemotes"))
end)
if not ok_req then
	warn("[Cellphone] Failed to require PhoneRemotes:", PhoneRemotes)
	return
end
print("[Cellphone] PhoneRemotes loaded, FolderName =", PhoneRemotes.FolderName)

local ok_job, JobRemotes = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JobRemotes"))
end)
if not ok_job then
	warn("[Cellphone] Failed to require JobRemotes:", JobRemotes)
	return
end

local APP_BUTTON_MAP = {
	Contacts  = "contacts",
	Messenger = "messenger",
	Map       = "map",
	Phone     = "phone",
	Settings  = "settings",
}

local TAG_CONTACTS_BUTTON = "ContactsButton"
local TAG_CONTACTS_GUI = "ContactsGUI"
local TAG_MESSENGER_BUTTON = "MessengerButton"
local TAG_MESSENGER_GUI = "MessengerGUI"
local TAG_SETTINGS_BUTTON = "SettingsButton"
local TAG_SETTINGS_GUI = "SettingsGUI"
local TAG_PHONE_BACK_BUTTON = "PhoneBackButton"
local TAG_PHONE_HOME_BUTTON = "PhoneHomeButton"

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

-- ── Remotes (no character dependency — set up immediately) ────────────────────
print("[Cellphone] Waiting for remote folder:", PhoneRemotes.FolderName)
local remoteFolder      = ReplicatedStorage:WaitForChild(PhoneRemotes.FolderName, 10)
if not remoteFolder then
	warn("[Cellphone] Remote folder never appeared in ReplicatedStorage — is PhoneService.Init() running on the server?")
	return
end
print("[Cellphone] Remote folder found")
local getSnapshotRemote = remoteFolder:WaitForChild(PhoneRemotes.GetSnapshot)
local actionRemote      = remoteFolder:WaitForChild(PhoneRemotes.Action)
local updatedRemote     = remoteFolder:WaitForChild(PhoneRemotes.Updated)
local noticeRemote      = remoteFolder:WaitForChild(PhoneRemotes.Notice)
print("[Cellphone] All remotes ready")

local jobRemoteFolder = ReplicatedStorage:WaitForChild(JobRemotes.FolderName, 10)
if not jobRemoteFolder then
	warn("[Cellphone] Job remote folder never appeared in ReplicatedStorage")
	return
end
local jobActionRemote = jobRemoteFolder:WaitForChild(JobRemotes.Action)

local currentSnapshot = nil
local phoneGui        = nil  -- set once PhoneGUI is found below
local phoneRootFrame  = nil
local phoneModelFrame = nil
local phoneAppGrid    = nil
local appHistoryStack = {}
local lastKnownActiveApp = "home"
local taggedButtonConnections = setmetatable({}, { __mode = "k" })
local jobsGuiResetters = setmetatable({}, { __mode = "k" })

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
	if app == "contacts" then
		return "Contacts"
	end
	if app == "messenger" then
		return "Messenger"
	end
	if app == "map" then
		return "Map"
	end
	if app == "phone" then
		-- This project uses Calls/Calling pages for the phone app.
		return "Calls"
	end
	if app == "settings" then
		return "Settings"
	end
	return "Home"
end

local function applyPhoneVisualState(snapshot)
	if not phoneGui or typeof(snapshot) ~= "table" then
		return
	end

	-- Snapshot updates can arrive before UI refs are initialized in the setup coroutine.
	-- Resolve lazily here so open state always applies to the actual visible hierarchy.
	if not phoneRootFrame then
		local candidate = phoneGui:FindFirstChild("Frame")
		if candidate and candidate:IsA("GuiObject") then
			phoneRootFrame = candidate
		end
	end
	if not phoneModelFrame and phoneRootFrame then
		local candidate = phoneRootFrame:FindFirstChild("PhoneModel")
		if candidate and candidate:IsA("GuiObject") then
			phoneModelFrame = candidate
		end
	end
	if not phoneAppGrid and phoneModelFrame then
		local candidate = phoneModelFrame:FindFirstChild("Frame")
		if candidate and candidate:IsA("GuiObject") then
			phoneAppGrid = candidate
		end
	end

	local isOpen = snapshot.isOpen == true
	phoneGui.Enabled = isOpen
	setGuiObjectVisible(phoneRootFrame, isOpen)
	setGuiObjectVisible(phoneModelFrame, isOpen)
	setGuiObjectVisible(phoneAppGrid, isOpen)

	if phoneModelFrame and phoneModelFrame:IsA("GuiObject") then
		local targetPanelName = getActivePanelName(snapshot.activeApp)
		local foundAnyPanel = false

		for _, child in ipairs(phoneModelFrame:GetChildren()) do
			if child:IsA("GuiObject") then
				local name = child.Name
				if name == "Bg" or name == "Frame" then
					child.Visible = isOpen
				elseif name == "Home"
					or name == "Contacts"
					or name == "Messenger"
					or name == "Messages"
					or name == "Map"
					or name == "Phone"
					or name == "Calls"
					or name == "Calling"
					or name == "Settings" then
					local shouldShow = isOpen and (
						name == targetPanelName
						or (targetPanelName == "Calls" and (name == "Calls" or name == "Calling" or name == "Phone"))
						or (targetPanelName == "Messenger" and name == "Messages")
					)
					child.Visible = shouldShow
					foundAnyPanel = foundAnyPanel or shouldShow
				end
			end
		end

		if isOpen and not foundAnyPanel then
			local homePanel = phoneModelFrame:FindFirstChild("Home")
			if homePanel and homePanel:IsA("GuiObject") then
				homePanel.Visible = true
			end
		end
	end

	local contactsVisible = isOpen and normalizeAppId(snapshot.activeApp) == "contacts"
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_CONTACTS_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			setGuiVisible(tagged, contactsVisible)
		end
	end

	local messengerVisible = isOpen and normalizeAppId(snapshot.activeApp) == "messenger"
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_MESSENGER_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			setGuiVisible(tagged, messengerVisible)
		end
	end

	local settingsVisible = isOpen and normalizeAppId(snapshot.activeApp) == "settings"
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_SETTINGS_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			setGuiVisible(tagged, settingsVisible)
		end
	end

	print(string.format(
		"[Cellphone] visual state -> enabled=%s rootVisible=%s modelVisible=%s activeApp=%s",
		tostring(phoneGui.Enabled),
		tostring(phoneRootFrame and phoneRootFrame.Visible),
		tostring(phoneModelFrame and phoneModelFrame.Visible),
		tostring(snapshot.activeApp)
	))
end

local function fireAction(action, extra)
	local payload = extra or {}
	payload.action = action
	print(string.format("[Cellphone] fireAction → %s", action))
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

local function connectTaggedButton(instance, callback)
	if not instance or taggedButtonConnections[instance] then
		return
	end

	local connection = nil
	if instance:IsA("GuiButton") then
		connection = instance.Activated:Connect(callback)
	elseif instance:IsA("GuiObject") then
		instance.Active = true
		connection = instance.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				callback()
			end
		end)
	end

	if not connection then
		return
	end

	taggedButtonConnections[instance] = connection
	instance.Destroying:Connect(function()
		local existing = taggedButtonConnections[instance]
		if existing then
			existing:Disconnect()
			taggedButtonConnections[instance] = nil
		end
	end)
end

local function bindTaggedPhoneButtons()
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_CONTACTS_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then
			connectTaggedButton(tagged, function()
				openApp("contacts")
			end)
		end
	end

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_MESSENGER_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then
			connectTaggedButton(tagged, function()
				openApp("messenger")
			end)
		end
	end

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_SETTINGS_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then
			connectTaggedButton(tagged, function()
				openApp("settings")
			end)
		end
	end

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_PHONE_BACK_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then
			connectTaggedButton(tagged, function()
				goPhoneBack()
			end)
		end
	end

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_PHONE_HOME_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then
			connectTaggedButton(tagged, function()
				goPhoneHome()
			end)
		end
	end
end

local function applySnapshot(snapshot)
	currentSnapshot = snapshot
	if typeof(snapshot) ~= "table" then
		warn("[Cellphone] applySnapshot received non-table:", typeof(snapshot))
		return
	end
	syncHistoryFromSnapshot(snapshot)
	print(string.format("[Cellphone] applySnapshot → isOpen=%s activeApp=%s", tostring(snapshot.isOpen), tostring(snapshot.activeApp)))
	if phoneGui then
		applyPhoneVisualState(snapshot)
		print(string.format("[Cellphone] PhoneGUI.Enabled set to %s", tostring(phoneGui.Enabled)))
	else
		print("[Cellphone] applySnapshot — phoneGui not ready yet, will apply on GUI load")
	end
end

-- ── Remote listeners (registered immediately so no updates are missed) ────────
updatedRemote.OnClientEvent:Connect(function(snapshot)
	applySnapshot(snapshot)
end)

noticeRemote.OnClientEvent:Connect(function(message)
	if typeof(message) == "string" and message ~= "" then
		print(string.format("[Phone] %s", message))
	end
end)

-- ── Keyboard shortcuts (no character dependency) ──────────────────────────────
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if UserInputService:GetFocusedTextBox() then return end

	if input.KeyCode == Enum.KeyCode.P then
		fireAction("ToggleOpen")
	elseif input.KeyCode == Enum.KeyCode.Escape then
		if currentSnapshot and currentSnapshot.isOpen == true then
			fireAction("ClosePhone")
		end
	end
end)

-- ── UI setup (requires character so StarterGui is cloned into PlayerGui) ──────
task.spawn(function()
	print("[Cellphone] UI setup started — waiting for character")
	-- StarterGui instances land in PlayerGui only after the character loads.
	if not localPlayer.Character then
		localPlayer.CharacterAdded:Wait()
	end
	-- One frame for the clone to finish.
	task.wait()
	print("[Cellphone] Character ready — resolving GUI hierarchy")

	-- ── PhoneGUI ──────────────────────────────────────────────────────────────
	phoneGui = playerGui:WaitForChild("PhoneGUI") :: ScreenGui
	print("[Cellphone] PhoneGUI found:", phoneGui:GetFullName())
	phoneGui.ResetOnSpawn = false
	bindTaggedPhoneButtons()
	CollectionService:GetInstanceAddedSignal(TAG_CONTACTS_BUTTON):Connect(function(instance)
		if instance:IsDescendantOf(playerGui) then
			connectTaggedButton(instance, function()
				openApp("contacts")
			end)
		end
	end)
	CollectionService:GetInstanceAddedSignal(TAG_MESSENGER_BUTTON):Connect(function(instance)
		if instance:IsDescendantOf(playerGui) then
			connectTaggedButton(instance, function()
				openApp("messenger")
			end)
		end
	end)
	CollectionService:GetInstanceAddedSignal(TAG_SETTINGS_BUTTON):Connect(function(instance)
		if instance:IsDescendantOf(playerGui) then
			connectTaggedButton(instance, function()
				openApp("settings")
			end)
		end
	end)
	CollectionService:GetInstanceAddedSignal(TAG_PHONE_BACK_BUTTON):Connect(function(instance)
		if instance:IsDescendantOf(playerGui) then
			connectTaggedButton(instance, function()
				goPhoneBack()
			end)
		end
	end)
	CollectionService:GetInstanceAddedSignal(TAG_PHONE_HOME_BUTTON):Connect(function(instance)
		if instance:IsDescendantOf(playerGui) then
			connectTaggedButton(instance, function()
				goPhoneHome()
			end)
		end
	end)

	-- Apply any snapshot that arrived before the GUI was ready.
	if currentSnapshot then
		phoneGui.Enabled = currentSnapshot.isOpen == true
		print(string.format("[Cellphone] Applied pending snapshot → PhoneGUI.Enabled=%s", tostring(phoneGui.Enabled)))
	else
		phoneGui.Enabled = false
		print("[Cellphone] No pending snapshot — PhoneGUI hidden by default")
	end

	-- ── PhoneTrigger (GUIHUD > Frame > PhoneTrigger) ────────────────────────
	local guiHud       = playerGui:WaitForChild("GUIHUD")
	local hudFrame     = guiHud:WaitForChild("Frame")
	local startMenu    = hudFrame:FindFirstChild("StartMenu")
	local startMenuBtn = hudFrame:FindFirstChild("StartMenuButton")
	local phoneTrigger = hudFrame:WaitForChild("PhoneTrigger")
	print(string.format("[Cellphone] PhoneTrigger found: %s  ClassName=%s  Visible=%s", phoneTrigger:GetFullName(), phoneTrigger.ClassName, tostring(phoneTrigger.Visible)))
	phoneTrigger.MouseButton1Click:Connect(function()
		print("[Cellphone] PhoneTrigger clicked!")
		fireAction("ToggleOpen")
	end)

	if startMenu and startMenu:IsA("GuiObject") and startMenuBtn and (startMenuBtn:IsA("TextButton") or startMenuBtn:IsA("ImageButton")) then
		startMenuBtn.MouseButton1Click:Connect(function()
			startMenu.Visible = not startMenu.Visible
			print(string.format("[GUIHUD] StartMenu toggled: %s", tostring(startMenu.Visible)))
		end)
	else
		warn("[GUIHUD] StartMenu or StartMenuButton not found under GUIHUD.Frame")
	end

	local function resolveInventoryGui()
		for _, tagged in ipairs(CollectionService:GetTagged("Inventory")) do
			if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("Frame")) then
				return tagged
			end
		end

		local named = playerGui:FindFirstChild("Inventory", true)
		if named and (named:IsA("ScreenGui") or named:IsA("Frame")) then
			return named
		end

		return nil
	end

	local function setInventoryItemsHome(inventoryGui)
		if not inventoryGui then
			return
		end

		if inventoryGui:IsA("ScreenGui") then
			inventoryGui.Enabled = true
		elseif inventoryGui:IsA("GuiObject") then
			inventoryGui.Visible = true
		end

		local frame = inventoryGui:FindFirstChild("Frame")
		local roots = { inventoryGui }
		if frame then
			table.insert(roots, frame)
		end

		for _, root in ipairs(roots) do
			local itemsPanel = root:FindFirstChild("Items")
			if itemsPanel and itemsPanel:IsA("GuiObject") then
				itemsPanel.Visible = true
			end

			local vehiclesPanel = root:FindFirstChild("Vehicles")
			if vehiclesPanel and vehiclesPanel:IsA("GuiObject") then
				vehiclesPanel.Visible = false
			end

			local focusPanel = root:FindFirstChild("ItemFocus")
			if focusPanel and focusPanel:IsA("GuiObject") then
				focusPanel.Visible = false
			end
		end
	end

	if startMenu and startMenu:IsA("GuiObject") then
		local itemsButton = startMenu:FindFirstChild("Items")
		if itemsButton and (itemsButton:IsA("TextButton") or itemsButton:IsA("ImageButton")) then
			itemsButton.MouseButton1Click:Connect(function()
				local inventoryGui = resolveInventoryGui()
				if not inventoryGui then
					warn("[GUIHUD] Inventory GUI not found (tag/name = Inventory)")
					return
				end

				setInventoryItemsHome(inventoryGui)
				startMenu.Visible = false
				print("[GUIHUD] Items button opened Inventory on Items home")
			end)
		else
			warn("[GUIHUD] Items button not found under StartMenu")
		end
	end

	local function resolveFirstTaggedGui(tagName)
		for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
			if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("GuiObject")) then
				return tagged
			end
		end
		return nil
	end

	local function openTaggedGui(tagName)
		local targetGui = resolveFirstTaggedGui(tagName)
		if not targetGui then
			warn(string.format("[GUIHUD] Target GUI not found (tag = %s)", tagName))
			return nil
		end

		if targetGui:IsA("ScreenGui") then
			targetGui.Enabled = true
		elseif targetGui:IsA("GuiObject") then
			targetGui.Visible = true
		end

		return targetGui
	end

	local function bindTaggedGuiOpen(buttonTag, guiTag, onOpen)
		local function connectIfValid(instance)
			if not instance:IsDescendantOf(playerGui) then
				return
			end
			connectTaggedButton(instance, function()
				local openedGui = openTaggedGui(guiTag)
				if openedGui and onOpen then
					onOpen(openedGui)
				end
				if startMenu and startMenu:IsA("GuiObject") then
					startMenu.Visible = false
				end
				print(string.format("[GUIHUD] Opened GUI tag '%s' via button tag '%s'", guiTag, buttonTag))
			end)
		end

		for _, tagged in ipairs(CollectionService:GetTagged(buttonTag)) do
			connectIfValid(tagged)
		end

		CollectionService:GetInstanceAddedSignal(buttonTag):Connect(function(instance)
			connectIfValid(instance)
		end)
	end

	local function findFirstDescendantByName(root, childName)
		for _, descendant in ipairs(root:GetDescendants()) do
			if descendant.Name == childName then
				return descendant
			end
		end
		return nil
	end

	local function setupJobsGuiFlow(jobsGui)
		if not jobsGui then
			return
		end

		local existingReset = jobsGuiResetters[jobsGui]
		if existingReset then
			existingReset()
			return
		end

		local selectionFrame = findFirstDescendantByName(jobsGui, "Job Selection")
		local confirmFrame = findFirstDescendantByName(jobsGui, "Confirm Job")
		if not selectionFrame or not confirmFrame or not selectionFrame:IsA("GuiObject") or not confirmFrame:IsA("GuiObject") then
			warn("[JobsGUI] Missing 'Job Selection' or 'Confirm Job' frame")
			return
		end

		local confirmTitle = findFirstDescendantByName(confirmFrame, "Title")
		if not (confirmTitle and confirmTitle:IsA("TextLabel")) then
			confirmTitle = nil
		end

		local jobButtonNameToId = {
			Fishing = "fishing",
			Thief = "burglary",
			Hacking = "hacking",
		}
		local jobIdToConfirmName = {
			fishing = "Fishing",
			burglary = "Thief",
			hacking = "Hacking",
		}
		local jobIdToNpcTag = {
			fishing = "FishingJobGiver",
			burglary = "ThiefJobGiver",
			hacking = "HackingJobGiver",
		}
		local selectedJobId = nil
		local pendingNpcJobId = nil
		local confirmMode = "menu"
		local promptConnections = setmetatable({}, { __mode = "k" })
		local guideBeam = nil
		local guideFromAttachment = nil
		local guideToAttachment = nil

		local function findBasePartInInstance(instance)
			if not instance then
				return nil
			end
			if instance:IsA("BasePart") then
				return instance
			end
			if instance:IsA("Model") then
				if instance.PrimaryPart then
					return instance.PrimaryPart
				end
				return instance:FindFirstChildWhichIsA("BasePart", true)
			end
			return instance:FindFirstChildWhichIsA("BasePart", true)
		end

		local function clearGuideLine()
			if guideBeam then
				guideBeam:Destroy()
				guideBeam = nil
			end
			if guideFromAttachment then
				guideFromAttachment:Destroy()
				guideFromAttachment = nil
			end
			if guideToAttachment then
				guideToAttachment:Destroy()
				guideToAttachment = nil
			end
		end

		local function resolveJobGiverPart(jobId)
			local tagName = jobIdToNpcTag[jobId]
			if not tagName then
				return nil
			end

			for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
				if tagged:IsDescendantOf(workspace) then
					local basePart = findBasePartInInstance(tagged)
					if basePart then
						return basePart
					end
				end
			end

			return nil
		end

		local function createGuideLineToPart(targetPart)
			clearGuideLine()
			if not targetPart then
				return
			end

			local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
			local rootPart = character and character:FindFirstChild("HumanoidRootPart")
			if not rootPart or not rootPart:IsA("BasePart") then
				warn("[JobsGUI] Cannot create guide line: missing HumanoidRootPart")
				return
			end

			guideFromAttachment = Instance.new("Attachment")
			guideFromAttachment.Name = "JobGuideFromAttachment"
			guideFromAttachment.Parent = rootPart

			guideToAttachment = Instance.new("Attachment")
			guideToAttachment.Name = "JobGuideToAttachment"
			guideToAttachment.Parent = targetPart

			guideBeam = Instance.new("Beam")
			guideBeam.Name = "JobGuideBeam"
			guideBeam.Attachment0 = guideFromAttachment
			guideBeam.Attachment1 = guideToAttachment
			guideBeam.Width0 = 0.18
			guideBeam.Width1 = 0.18
			guideBeam.FaceCamera = true
			guideBeam.LightEmission = 1
			guideBeam.Transparency = NumberSequence.new(0.1)
			guideBeam.Color = ColorSequence.new(Color3.fromRGB(255, 214, 102))
			guideBeam.Parent = rootPart
		end

		local confirmJobButtons = {}
		for _, confirmName in pairs(jobIdToConfirmName) do
			local candidate = findFirstDescendantByName(confirmFrame, confirmName)
			if candidate and candidate:IsA("GuiObject") then
				confirmJobButtons[confirmName] = candidate
			end
		end

		local function showOnlySelectedInConfirm(jobId)
			local showName = jobIdToConfirmName[jobId]
			for confirmName, guiObject in pairs(confirmJobButtons) do
				guiObject.Visible = (confirmName == showName)
			end

			if confirmTitle then
				if showName then
					confirmTitle.Text = string.format("Confirm %s Job", showName)
				else
					confirmTitle.Text = "Confirm Job"
				end
			end
		end

		local function showJobSelection()
			selectionFrame.Visible = true
			confirmFrame.Visible = false
			selectedJobId = nil
			confirmMode = "menu"
			showOnlySelectedInConfirm(nil)
		end

		local function showConfirmFor(jobId, mode)
			selectedJobId = jobId
			if mode then
				confirmMode = mode
			end
			selectionFrame.Visible = false
			confirmFrame.Visible = true
			showOnlySelectedInConfirm(jobId)
		end

		local function openNpcConfirmFor(jobId)
			if pendingNpcJobId and pendingNpcJobId ~= jobId then
				print(string.format("[JobsGUI] Prompt switched pending job from '%s' to '%s'", tostring(pendingNpcJobId), tostring(jobId)))
			end

			pendingNpcJobId = jobId
			selectedJobId = jobId

			setGuiVisible(jobsGui, true)
			showConfirmFor(jobId, "npc")
		end

		local function ensureJobGiverPrompt(instance, jobId)
			local giverPart = findBasePartInInstance(instance)
			if not giverPart then
				return
			end

			local prompt = giverPart:FindFirstChild("JobChangePrompt")
			if not (prompt and prompt:IsA("ProximityPrompt")) then
				prompt = Instance.new("ProximityPrompt")
				prompt.Name = "JobChangePrompt"
				prompt.HoldDuration = 0
				prompt.MaxActivationDistance = 10
				prompt.RequiresLineOfSight = false
				prompt.Parent = giverPart
			end

			local displayName = jobIdToConfirmName[jobId] or jobId
			prompt.ActionText = string.format("Confirm %s Job", displayName)
			prompt.ObjectText = "Job Giver"
			prompt.Enabled = true

			if not promptConnections[prompt] then
				promptConnections[prompt] = prompt.Triggered:Connect(function(triggeringPlayer)
					if triggeringPlayer and triggeringPlayer ~= localPlayer then
						return
					end
					openNpcConfirmFor(jobId)
				end)
			end
		end

		for jobId, tagName in pairs(jobIdToNpcTag) do
			for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
				if tagged:IsDescendantOf(workspace) then
					ensureJobGiverPrompt(tagged, jobId)
				end
			end

			CollectionService:GetInstanceAddedSignal(tagName):Connect(function(instance)
				if instance:IsDescendantOf(workspace) then
					ensureJobGiverPrompt(instance, jobId)
				end
			end)
		end

		for buttonName, jobId in pairs(jobButtonNameToId) do
			local selectButton = findFirstDescendantByName(selectionFrame, buttonName)
			if selectButton and selectButton:IsA("GuiObject") then
				local capturedJobId = jobId
				connectTaggedButton(selectButton, function()
					showConfirmFor(capturedJobId, "menu")
				end)
			end
		end

		local yesButton = findFirstDescendantByName(confirmFrame, "Yes")
		if yesButton and yesButton:IsA("GuiObject") then
			connectTaggedButton(yesButton, function()
				if not selectedJobId then
					warn("[JobsGUI] No job selected for confirmation")
					return
				end

				if confirmMode == "npc" then
					jobActionRemote:FireServer({
						action = "PlayerSetActiveJob",
						jobId = selectedJobId,
					})
					print(string.format("[JobsGUI] Final confirm complete: %s", selectedJobId))
					pendingNpcJobId = nil
					clearGuideLine()
					setGuiVisible(jobsGui, false)
					showJobSelection()
					return
				end

				pendingNpcJobId = selectedJobId
				local targetPart = resolveJobGiverPart(selectedJobId)
				if targetPart then
					createGuideLineToPart(targetPart)
					print(string.format("[JobsGUI] Pending job '%s' - follow guide line to NPC", selectedJobId))
				else
					warn(string.format("[JobsGUI] No NPC found for selected job '%s'", selectedJobId))
				end
				setGuiVisible(jobsGui, false)
				showJobSelection()
			end)
		end

		local noButton = findFirstDescendantByName(confirmFrame, "No")
		if noButton and noButton:IsA("GuiObject") then
			connectTaggedButton(noButton, function()
				showJobSelection()
			end)
		end

		local selectionCloseButton = findFirstDescendantByName(selectionFrame, "CloseButton")
		if selectionCloseButton and selectionCloseButton:IsA("GuiObject") then
			connectTaggedButton(selectionCloseButton, function()
				setGuiVisible(jobsGui, false)
				showJobSelection()
			end)
		end

		local confirmCloseButton = findFirstDescendantByName(confirmFrame, "CloseButton")
		if confirmCloseButton and confirmCloseButton:IsA("GuiObject") then
			connectTaggedButton(confirmCloseButton, function()
				setGuiVisible(jobsGui, false)
				showJobSelection()
			end)
		end

		jobsGuiResetters[jobsGui] = showJobSelection
		showJobSelection()
	end

	bindTaggedGuiOpen("JobsButton", "JobsGUI", setupJobsGuiFlow)
	for _, taggedJobsGui in ipairs(CollectionService:GetTagged("JobsGUI")) do
		if taggedJobsGui:IsDescendantOf(playerGui) then
			setupJobsGuiFlow(taggedJobsGui)
		end
	end
	CollectionService:GetInstanceAddedSignal("JobsGUI"):Connect(function(taggedJobsGui)
		if taggedJobsGui:IsDescendantOf(playerGui) then
			setupJobsGuiFlow(taggedJobsGui)
		end
	end)
	bindTaggedGuiOpen("QuestButton", "QuestGUI")

	-- ── App icon buttons (PhoneGUI > Frame > PhoneModel > Frame) ─────────────
	local rootFrame  = phoneGui:WaitForChild("Frame")
	local phoneModel = rootFrame:WaitForChild("PhoneModel")
	local appGrid    = phoneModel:WaitForChild("Frame")
	phoneRootFrame = rootFrame
	phoneModelFrame = phoneModel
	phoneAppGrid = appGrid
	if currentSnapshot then
		applyPhoneVisualState(currentSnapshot)
	else
		setGuiObjectVisible(phoneRootFrame, phoneGui.Enabled)
		setGuiObjectVisible(phoneModelFrame, phoneGui.Enabled)
		setGuiObjectVisible(phoneAppGrid, phoneGui.Enabled)
	end

	local homeBtn = appGrid:FindFirstChild("Home")
	if homeBtn and (homeBtn:IsA("TextButton") or homeBtn:IsA("ImageButton")) then
		homeBtn.MouseButton1Click:Connect(function()
			goPhoneHome()
		end)
	end

	for buttonName, appId in pairs(APP_BUTTON_MAP) do
		local btn = appGrid:FindFirstChild(buttonName)
		if btn and (btn:IsA("TextButton") or btn:IsA("ImageButton")) then
			local capturedId = appId
			btn.MouseButton1Click:Connect(function()
				openApp(capturedId)
			end)
		else
			warn(string.format("[Cellphone] App button '%s' not found in appGrid", buttonName))
		end
	end

	-- ── Initial server sync (inside spawn so it doesn't block anything) ───────
	print("[Cellphone] Requesting initial snapshot from server")
	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok and typeof(snapshot) == "table" then
		print(string.format("[Cellphone] Got initial snapshot → isOpen=%s", tostring(snapshot.isOpen)))
		applySnapshot(snapshot)
	else
		warn("[Cellphone] Failed to fetch initial phone snapshot — falling back to RequestSync")
		fireAction("RequestSync")
	end
	print("[Cellphone] UI setup complete")
end)