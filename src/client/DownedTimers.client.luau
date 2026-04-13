local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local DownedRemotes = require(ReplicatedStorage.Shared.DownedRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(DownedRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(DownedRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(DownedRemotes.Updated)
local actionRemote = remoteFolder:WaitForChild(DownedRemotes.Action)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "DownedTimers"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Size = UDim2.fromOffset(320, 86)
root.Position = UDim2.new(0.5, -160, 1, -130)
root.BackgroundColor3 = Color3.fromRGB(28, 16, 16)
root.BackgroundTransparency = 0.1
root.BorderSizePixel = 0
root.Visible = false
root.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = root

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -16, 0, 22)
title.Position = UDim2.fromOffset(8, 6)
title.BackgroundTransparency = 1
title.Text = "YOU ARE DOWNED"
title.TextColor3 = Color3.fromRGB(255, 204, 204)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 15
title.Parent = root

local autoReviveLabel = Instance.new("TextLabel")
autoReviveLabel.Size = UDim2.new(1, -16, 0, 24)
autoReviveLabel.Position = UDim2.fromOffset(8, 30)
autoReviveLabel.BackgroundTransparency = 1
autoReviveLabel.Text = "Auto Revive: --"
autoReviveLabel.TextColor3 = Color3.fromRGB(224, 235, 255)
autoReviveLabel.TextXAlignment = Enum.TextXAlignment.Left
autoReviveLabel.Font = Enum.Font.Gotham
autoReviveLabel.TextSize = 14
autoReviveLabel.Parent = root

local bleedoutLabel = Instance.new("TextLabel")
bleedoutLabel.Size = UDim2.new(1, -16, 0, 24)
bleedoutLabel.Position = UDim2.fromOffset(8, 54)
bleedoutLabel.BackgroundTransparency = 1
bleedoutLabel.Text = "Official Death: stomp or use Give Up"
bleedoutLabel.TextColor3 = Color3.fromRGB(255, 175, 175)
bleedoutLabel.TextXAlignment = Enum.TextXAlignment.Left
bleedoutLabel.Font = Enum.Font.Gotham
bleedoutLabel.TextSize = 14
bleedoutLabel.Parent = root

local function secondsText(value)
	if value == nil then
		return "--"
	end
	if value < 0 then
		return "disabled"
	end
	return string.format("%.1fs", math.max(0, value))
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" or not snapshot.isDowned then
		root.Visible = false
		return
	end

	root.Visible = true
	autoReviveLabel.Text = "Auto Revive: " .. secondsText(snapshot.autoReviveRemaining)
	if snapshot.officialDeathRemaining ~= nil and snapshot.officialDeathRemaining >= 0 then
		bleedoutLabel.Text = "Official Death: " .. secondsText(snapshot.officialDeathRemaining)
	else
		bleedoutLabel.Text = "Official Death: stomp or use Give Up"
	end
end

updatedRemote.OnClientEvent:Connect(applySnapshot)

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applySnapshot(snapshot)
end

-- K key self-kill: ProximityPrompts on the local character cannot be triggered by
-- the owning player, so we use direct input instead.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.KeyCode ~= Enum.KeyCode.K then return end
	if localPlayer:GetAttribute("IsDowned") ~= true then return end
	if actionRemote then
		actionRemote:FireServer({ action = "GiveUp" })
	end
end)
