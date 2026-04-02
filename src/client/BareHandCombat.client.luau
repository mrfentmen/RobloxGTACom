local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

local PUNCH_REQUEST_COOLDOWN = 0.33
local nextPunchAt = 0

local function canRequestPunch()
	local character = localPlayer.Character
	if not character then
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end

	if localPlayer:GetAttribute("IsDowned") == true then
		return false
	end

	if character:FindFirstChildOfClass("Tool") then
		return false
	end

	return true
end

UserInputService.InputBegan:Connect(function(input, gameProcessedEvent)
	if gameProcessedEvent then
		return
	end

	local isPunchInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if not isPunchInput then
		return
	end

	local now = os.clock()
	if now < nextPunchAt then
		return
	end
	if not canRequestPunch() then
		return
	end

	nextPunchAt = now + PUNCH_REQUEST_COOLDOWN
	actionRemote:FireServer({ action = "Punch" })
end)
