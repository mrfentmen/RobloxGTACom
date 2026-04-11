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

local SUPPORTED_AR_CATEGORIES = {
	ar = true,
	m4a1 = true,
	ak47 = true,
	scarl = true,
	uzi = true,
	mp5 = true,
	tec9 = true,
}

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

local function isSupportedARCategory(itemId)
	if typeof(itemId) ~= "string" then
		return false
	end
	return SUPPORTED_AR_CATEGORIES[itemId] == true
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
			if isSupportedARCategory(itemId) then
				return child
			end
		end
	end

	return nil
end

local function getAimRay(maxDistance)
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil, nil
	end

	local viewport = camera.ViewportSize
	local cursorX = (mouse and mouse.X) or (viewport.X * 0.5)
	local cursorY = (mouse and mouse.Y) or (viewport.Y * 0.5)
	local ray = camera:ViewportPointToRay(cursorX, cursorY)

	local direction = ray.Direction
	if direction.Magnitude <= 0.001 then
		direction = camera.CFrame.LookVector
	end
	direction = direction.Unit

	return ray.Origin + (direction * maxDistance), direction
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
	local aimPosition, aimDirection = getAimRay(300)

	actionRemote:FireServer({
		action = "ShootAR",
		aimPosition = aimPosition,
		aimDirection = aimDirection,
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

	if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonX then
		if localPlayer:GetAttribute("IsDowned") == true then
			return
		end
		if not getEquippedAR() then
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
