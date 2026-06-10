-- ──────────────────────────────────────────────────────────────────────────────
-- PhoneHud client
--
-- Handles all GUIHUD wiring that is independent of phone content:
--   • PhoneTrigger button  (ToggleOpen action)
--   • StartMenu toggle button
--   • EmotesGUI, QuestGUI, SettingsGUI open / close bindings
--   • Keyboard shortcuts  (P = toggle phone, Escape = close phone)
--
-- Does NOT render any phone panel content — that is PhonePanels.client.luau.
-- ──────────────────────────────────────────────────────────────────────────────

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local UserInputService  = game:GetService("UserInputService")

local PhoneRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneRemotes"))

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(PhoneRemotes.FolderName, 10)
if not remoteFolder then
	warn("[PhoneHud] Remote folder not found — is PhoneService running?")
	return
end

local actionRemote      = remoteFolder:WaitForChild(PhoneRemotes.Action)
local getSnapshotRemote = remoteFolder:WaitForChild(PhoneRemotes.GetSnapshot)
local updatedRemote     = remoteFolder:WaitForChild(PhoneRemotes.Updated)

local taggedButtonConnections = setmetatable({}, { __mode = "k" })
local guiHudConnections = setmetatable({}, { __mode = "k" })
local HUD_EXCLUSIVE_GUI_TAGS = {
	"EmotesGUI",
	"QuestGUI",
	"JobsGUI",
	"LevelsGUI",
	"SettingsGUI",
	"GameSettingsGUI",
}

-- ── Helpers ───────────────────────────────────────────────────────────────────
local function fireAction(action, extra)
	local payload = extra or {}
	payload.action = action
	actionRemote:FireServer(payload)
end

local function connectButton(instance, callback)
	if not instance or taggedButtonConnections[instance] then return end
	local connection
	if instance:IsA("GuiButton") then
		connection = instance.Activated:Connect(callback)
	elseif instance:IsA("GuiObject") then
		instance.Active = true
		connection = instance.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				callback()
			end
		end)
	end
	if not connection then return end
	taggedButtonConnections[instance] = connection
	instance.Destroying:Connect(function()
		local c = taggedButtonConnections[instance]
		if c then c:Disconnect(); taggedButtonConnections[instance] = nil end
	end)
end

local function connectHudButton(instance, callback)
	if not instance or guiHudConnections[instance] then return end
	local connection = nil
	if instance:IsA("GuiButton") then
		connection = instance.Activated:Connect(callback)
	elseif instance:IsA("GuiObject") then
		instance.Active = true
		connection = instance.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				callback()
			end
		end)
	end
	if not connection then return end
	guiHudConnections[instance] = connection
	instance.Destroying:Connect(function()
		local existing = guiHudConnections[instance]
		if existing then
			existing:Disconnect()
			guiHudConnections[instance] = nil
		end
	end)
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
	local gui = resolveFirstTaggedGui(tagName)
	if not gui then return end
	if gui:IsA("ScreenGui") then
		gui.Enabled = true
	elseif gui:IsA("GuiObject") then
		gui.Visible = true
	end
end

local function closeTaggedGui(tagName)
	local gui = resolveFirstTaggedGui(tagName)
	if not gui then return end
	if gui:IsA("ScreenGui") then
		gui.Enabled = false
	elseif gui:IsA("GuiObject") then
		gui.Visible = false
	end
end

local function closeExclusiveHudGuis(exceptTag)
	for _, tagName in ipairs(HUD_EXCLUSIVE_GUI_TAGS) do
		if tagName ~= exceptTag then
			closeTaggedGui(tagName)
		end
	end
end

local function bindTaggedGuiOpen(buttonTag, guiTag)
	local function connectIfValid(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			closeExclusiveHudGuis(guiTag)
			openTaggedGui(guiTag)
		end)
	end
	for _, tagged in ipairs(CollectionService:GetTagged(buttonTag)) do
		connectIfValid(tagged)
	end
	CollectionService:GetInstanceAddedSignal(buttonTag):Connect(connectIfValid)
end

local function bindTaggedGuiClose(buttonTag, guiTag)
	local function connectIfValid(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			closeTaggedGui(guiTag)
		end)
	end
	for _, tagged in ipairs(CollectionService:GetTagged(buttonTag)) do
		connectIfValid(tagged)
	end
	CollectionService:GetInstanceAddedSignal(buttonTag):Connect(connectIfValid)
end

local function findInHudSections(guiHud, targetName)
	if not guiHud then
		return nil
	end

	local sections = {
		guiHud,
		guiHud:FindFirstChild("Frame"),
		guiHud:FindFirstChild("Bottom"),
		guiHud:FindFirstChild("Right"),
		guiHud:FindFirstChild("Top"),
	}

	for _, section in ipairs(sections) do
		if section and section.Name == targetName then
			return section
		end
		if section then
			local direct = section:FindFirstChild(targetName)
			if direct then
				return direct
			end
		end
	end

	for _, section in ipairs(sections) do
		if section then
			local found = section:FindFirstChild(targetName, true)
			if found then
				return found
			end
		end
	end

	return nil
end

-- ── Keyboard shortcuts ────────────────────────────────────────────────────────
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if UserInputService:GetFocusedTextBox() then return end
	if input.KeyCode == Enum.KeyCode.P then
		fireAction("ToggleOpen")
	elseif input.KeyCode == Enum.KeyCode.Escape then
		fireAction("ClosePhone")
	end
end)

-- ── HUD setup ─────────────────────────────────────────────────────────────────

local function bindGuiHud()
	-- Hide PhoneGUI immediately; Cellphone.client will manage it from snapshots.
	-- We still watch updatedRemote here to hide badges before first real snapshot arrives.
	local phoneGui = playerGui:WaitForChild("PhoneGUI")
	phoneGui.ResetOnSpawn = false
	phoneGui.Enabled = false

	-- Hide MessageCount badges at startup so Studio default text isn't visible.
	for _, badge in ipairs(CollectionService:GetTagged("MessageCount")) do
		if badge:IsDescendantOf(playerGui) and badge:IsA("GuiObject") then
			badge.Visible = false
		end
	end
	CollectionService:GetInstanceAddedSignal("MessageCount"):Connect(function(badge)
		if badge:IsDescendantOf(playerGui) and badge:IsA("GuiObject") then
			badge.Visible = false
		end
	end)

	-- Initial snapshot to set correct open state (avoids flicker).
	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok and typeof(snapshot) == "table" then
		local callInfo = typeof(snapshot.call) == "table" and snapshot.call or nil
		local isRinging = callInfo and callInfo.status == "ringing" and callInfo.direction == "incoming"
		phoneGui.Enabled = snapshot.isOpen == true or isRinging == true
	end

	-- Keep in sync with server-pushed snapshots so badge visibility stays up to date.
	updatedRemote.OnClientEvent:Connect(function(snap)
		if typeof(snap) ~= "table" then return end
		for _, badge in ipairs(CollectionService:GetTagged("MessageCount")) do
			if badge:IsDescendantOf(playerGui) and badge:IsA("GuiObject") then
				local unreadTotal = 0
				for _, convo in ipairs(snap.conversations or {}) do
					unreadTotal += math.max(0, tonumber(convo.unread) or 0)
				end
				badge.Visible = unreadTotal > 0
				if badge:IsA("TextLabel") or badge:IsA("TextButton") then
					badge.Text = tostring(unreadTotal)
				else
					local textObj = badge:FindFirstChildWhichIsA("TextLabel", true)
						or badge:FindFirstChildWhichIsA("TextButton", true)
					if textObj then
						textObj.Text = tostring(unreadTotal)
						textObj.Visible = unreadTotal > 0
					end
				end
			end
		end
	end)

	-- ── GUIHUD ────────────────────────────────────────────────────────────────
	local guiHud       = playerGui:WaitForChild("GUIHUD")
	if guiHud:IsA("ScreenGui") then
		guiHud.ResetOnSpawn = false
	end
	local startMenu    = findInHudSections(guiHud, "StartMenu")
	local startMenuBtn = findInHudSections(guiHud, "StartMenuButton")
	local phoneTrigger = findInHudSections(guiHud, "PhoneTrigger")

	if phoneTrigger and phoneTrigger:IsA("GuiObject") then
		connectHudButton(phoneTrigger, function()
			fireAction("ToggleOpen")
		end)
	else
		warn("[PhoneHud] PhoneTrigger not found in GUIHUD sections")
	end

	if startMenu and startMenu:IsA("GuiObject")
		and startMenuBtn and startMenuBtn:IsA("GuiObject")
	then
		connectHudButton(startMenuBtn, function()
			startMenu.Visible = not startMenu.Visible
		end)
	else
		warn("[PhoneHud] StartMenu or StartMenuButton not found in GUIHUD sections")
	end

	-- ── Non-phone HUD GUIs ────────────────────────────────────────────────────
	bindTaggedGuiOpen("EmotesButton", "EmotesGUI")
	bindTaggedGuiClose("CloseEmotes", "EmotesGUI")
	bindTaggedGuiOpen("QuestButton", "QuestGUI")
	bindTaggedGuiOpen("SettingGUIButton", "SettingsGUI")       -- phone settings
	bindTaggedGuiOpen("GameSettingsButton", "GameSettingsGUI") -- game/start-menu settings
	bindTaggedGuiClose("CloseGameSettings", "GameSettingsGUI")

	print("[PhoneHud] Ready")
end

task.spawn(function()
	if not localPlayer.Character then
		localPlayer.CharacterAdded:Wait()
	end
	task.wait()
	bindGuiHud()
end)

localPlayer.CharacterAdded:Connect(function()
	task.defer(bindGuiHud)
end)

playerGui.ChildAdded:Connect(function(child)
	if child.Name == "GUIHUD" then
		task.defer(bindGuiHud)
	end
end)
