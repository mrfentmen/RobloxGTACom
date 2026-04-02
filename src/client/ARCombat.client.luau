local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

-- Slightly longer than server cooldown to avoid flooding
local LOCAL_AR_COOLDOWN = 0.075
local nextShotAt = 0
local isTriggerHeld = false

local function normalizeItemId(raw)
	if typeof(raw) ~= "string" then
		return nil
	end
	local stripped = string.gsub(raw, "^%s*(.-)%s*$", "%1")
	local trimmed = string.lower(stripped)
	if trimmed == "" then
		return nil
	end
	return trimmed
end

local function getEquippedAR()
	local character = localPlayer.Character
	if not character then
		return nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local itemId = normalizeItemId(child:GetAttribute("ItemId"))
				or normalizeItemId(child:GetAttribute("InventoryItemId"))
				or normalizeItemId(child.Name)
			if itemId == "ar" then
				return child
			end
		end
	end

	return nil
end

local function getAimPosition()
	if mouse and mouse.Hit then
		return mouse.Hit.Position
	end

	local camera = Workspace.CurrentCamera
	if camera then
		return camera.CFrame.Position + (camera.CFrame.LookVector * 300)
	end

	return nil
end

local function tryFireOnce()
	if localPlayer:GetAttribute("IsDowned") == true then
		return
	end
	if not getEquippedAR() then
		return
	end

	local now = os.clock()
	if now < nextShotAt then
		return
	end
	nextShotAt = now + LOCAL_AR_COOLDOWN

	actionRemote:FireServer({
		action = "ShootAR",
		aimPosition = getAimPosition(),
	})
end

-- Auto-fire while mouse button held
task.spawn(function()
	while true do
		if isTriggerHeld then
			tryFireOnce()
		end
		task.wait(LOCAL_AR_COOLDOWN)
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end

	local isShootInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if not isShootInput then
		return
	end

	if not getEquippedAR() then
		return
	end

	isTriggerHeld = true
	tryFireOnce()
end)

UserInputService.InputEnded:Connect(function(input)
	local isShootInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if isShootInput then
		isTriggerHeld = false
	end
end)
