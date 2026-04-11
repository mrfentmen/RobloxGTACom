local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

local LOCAL_SNIPER_COOLDOWN = 1.5
local ZOOM_FOV = 25
local DEFAULT_FOV = 70
local nextShotAt = 0
local isZoomed = false
local zoomTween = nil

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

local function getEquippedSniper()
	local character = localPlayer.Character
	if not character then
		return nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local itemId = normalizeItemId(child:GetAttribute("ItemId"))
				or normalizeItemId(child:GetAttribute("InventoryItemId"))
				or normalizeItemId(child.Name)
			if itemId == "sniper" then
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

local function setZoom(zoomed)
	if zoomed == isZoomed then
		return
	end
	isZoomed = zoomed

	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local targetFov = zoomed and ZOOM_FOV or DEFAULT_FOV
	if zoomTween then
		zoomTween:Cancel()
	end
	zoomTween = TweenService:Create(
		camera,
		TweenInfo.new(0.12, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ FieldOfView = targetFov }
	)
	zoomTween:Play()
end

-- Unzoom when sniper is unequipped
localPlayer.CharacterAdded:Connect(function(character)
	setZoom(false)
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end

	if not getEquippedSniper() then
		return
	end

	if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonX then
		if localPlayer:GetAttribute("IsDowned") == true then
			return
		end
		actionRemote:FireServer({
			action = "ReloadWeapon",
		})
		return
	end

	-- Right click / aim button = zoom toggle
	if input.UserInputType == Enum.UserInputType.MouseButton2
		or input.KeyCode == Enum.KeyCode.ButtonL2 then
		setZoom(not isZoomed)
		return
	end

	-- Left click / fire button = shoot
	local isShootInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if not isShootInput then
		return
	end

	if localPlayer:GetAttribute("IsDowned") == true then
		return
	end

	local now = os.clock()
	if now < nextShotAt then
		return
	end
	nextShotAt = now + LOCAL_SNIPER_COOLDOWN
	local aimPosition, aimDirection = getAimRay(800)

	actionRemote:FireServer({
		action = "ShootSniper",
		aimPosition = aimPosition,
		aimDirection = aimDirection,
	})
end)

UserInputService.InputEnded:Connect(function(input)
	-- Unzoom if sniper is no longer equipped when releasing aim
	if input.UserInputType == Enum.UserInputType.MouseButton2
		or input.KeyCode == Enum.KeyCode.ButtonL2 then
		if not getEquippedSniper() then
			setZoom(false)
		end
	end
end)
