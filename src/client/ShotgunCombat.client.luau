local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

local LOCAL_SHOTGUN_COOLDOWN = 0.65
local nextShotAt = 0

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

local function getEquippedShotgun()
	local character = localPlayer.Character
	if not character then
		return nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local itemId = normalizeItemId(child:GetAttribute("ItemId"))
				or normalizeItemId(child:GetAttribute("InventoryItemId"))
				or normalizeItemId(child.Name)
			if itemId == "shotgun" then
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
		return camera.CFrame.Position + (camera.CFrame.LookVector * 80)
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

	if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonX then
		if localPlayer:GetAttribute("IsDowned") == true then
			return
		end
		if not getEquippedShotgun() then
			return
		end
		actionRemote:FireServer({
			action = "ReloadWeapon",
		})
		return
	end

	local isShootInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if not isShootInput then
		return
	end

	if localPlayer:GetAttribute("IsDowned") == true then
		return
	end

	if not getEquippedShotgun() then
		return
	end

	local now = os.clock()
	if now < nextShotAt then
		return
	end
	nextShotAt = now + LOCAL_SHOTGUN_COOLDOWN

	actionRemote:FireServer({
		action = "ShootShotgun",
		aimPosition = getAimPosition(),
	})
end)
