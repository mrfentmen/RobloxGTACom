local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

local LOCAL_GRENADE_COOLDOWN = 1.0
local nextThrowAt = 0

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

local function getEquippedGrenade()
	local character = localPlayer.Character
	if not character then
		return nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local itemId = normalizeItemId(child:GetAttribute("ItemId"))
				or normalizeItemId(child:GetAttribute("InventoryItemId"))
				or normalizeItemId(child.Name)
			if itemId == "grenade" then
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
		return camera.CFrame.Position + (camera.CFrame.LookVector * 120)
	end

	return nil
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end

	local isThrowInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if not isThrowInput then
		return
	end

	if localPlayer:GetAttribute("IsDowned") == true then
		return
	end

	if not getEquippedGrenade() then
		return
	end

	local now = os.clock()
	if now < nextThrowAt then
		return
	end
	nextThrowAt = now + LOCAL_GRENADE_COOLDOWN

	actionRemote:FireServer({
		action = "ThrowGrenade",
		aimPosition = getAimPosition(),
	})
end)
