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

print("[Cellphone] Script started")

local ok_req, PhoneRemotes = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneRemotes"))
end)
if not ok_req then
	warn("[Cellphone] Failed to require PhoneRemotes:", PhoneRemotes)
	return
end
print("[Cellphone] PhoneRemotes loaded, FolderName =", PhoneRemotes.FolderName)

local APP_BUTTON_MAP = {
	Contacts  = "contacts",
	Messenger = "messenger",
	Map       = "map",
	Phone     = "phone",
	Settings  = "settings",
}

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

local currentSnapshot = nil
local phoneGui        = nil  -- set once PhoneGUI is found below

local function fireAction(action, extra)
	local payload = extra or {}
	payload.action = action
	print(string.format("[Cellphone] fireAction → %s", action))
	actionRemote:FireServer(payload)
end

local function applySnapshot(snapshot)
	currentSnapshot = snapshot
	if typeof(snapshot) ~= "table" then
		warn("[Cellphone] applySnapshot received non-table:", typeof(snapshot))
		return
	end
	print(string.format("[Cellphone] applySnapshot → isOpen=%s activeApp=%s", tostring(snapshot.isOpen), tostring(snapshot.activeApp)))
	if phoneGui then
		phoneGui.Enabled = snapshot.isOpen == true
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
	local phoneTrigger = hudFrame:WaitForChild("PhoneTrigger")
	print(string.format("[Cellphone] PhoneTrigger found: %s  ClassName=%s  Visible=%s", phoneTrigger:GetFullName(), phoneTrigger.ClassName, tostring(phoneTrigger.Visible)))
	phoneTrigger.MouseButton1Click:Connect(function()
		print("[Cellphone] PhoneTrigger clicked!")
		fireAction("ToggleOpen")
	end)

	-- ── App icon buttons (PhoneGUI > Frame > PhoneModel > Frame) ─────────────
	local rootFrame  = phoneGui:WaitForChild("Frame")
	local phoneModel = rootFrame:WaitForChild("PhoneModel")
	local appGrid    = phoneModel:WaitForChild("Frame")

	local homeBtn = appGrid:FindFirstChild("Home")
	if homeBtn and (homeBtn:IsA("TextButton") or homeBtn:IsA("ImageButton")) then
		homeBtn.MouseButton1Click:Connect(function()
			fireAction("ReturnHome")
		end)
	end

	for buttonName, appId in pairs(APP_BUTTON_MAP) do
		local btn = appGrid:FindFirstChild(buttonName)
		if btn and (btn:IsA("TextButton") or btn:IsA("ImageButton")) then
			local capturedId = appId
			btn.MouseButton1Click:Connect(function()
				fireAction("OpenApp", { appId = capturedId })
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