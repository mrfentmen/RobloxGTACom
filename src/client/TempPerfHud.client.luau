local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ContentProvider = game:GetService("ContentProvider")

local localPlayer = Players.LocalPlayer

local SHOW_IN_STUDIO_ONLY = false
local HUD_ATTRIBUTE_NAME = "EnableTempPerfHud"
local UPDATE_EVERY_SECONDS = 0.15

if SHOW_IN_STUDIO_ONLY and not RunService:IsStudio() then
	return
end

if workspace:GetAttribute(HUD_ATTRIBUTE_NAME) == false then
	return
end

local playerGui = localPlayer:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "TempPerfHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 9999
gui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0, 0)
panel.Position = UDim2.fromOffset(12, 12)
panel.Size = UDim2.fromOffset(290, 78)
panel.BackgroundColor3 = Color3.fromRGB(15, 18, 24)
panel.BackgroundTransparency = 0.2
panel.BorderSizePixel = 0
panel.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = panel

local stroke = Instance.new("UIStroke")
stroke.Thickness = 1
stroke.Color = Color3.fromRGB(78, 86, 103)
stroke.Transparency = 0.15
stroke.Parent = panel

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.new(1, -14, 0, 18)
title.Position = UDim2.fromOffset(8, 4)
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(200, 208, 226)
title.Text = "TEMP PERFORMANCE"
title.Parent = panel

local fpsLabel = Instance.new("TextLabel")
fpsLabel.BackgroundTransparency = 1
fpsLabel.Size = UDim2.new(1, -14, 0, 24)
fpsLabel.Position = UDim2.fromOffset(8, 24)
fpsLabel.Font = Enum.Font.GothamBold
fpsLabel.TextSize = 18
fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
fpsLabel.TextColor3 = Color3.fromRGB(88, 220, 131)
fpsLabel.Text = "FPS: --"
fpsLabel.Parent = panel

local loadLabel = Instance.new("TextLabel")
loadLabel.BackgroundTransparency = 1
loadLabel.Size = UDim2.new(1, -14, 0, 20)
loadLabel.Position = UDim2.fromOffset(8, 52)
loadLabel.Font = Enum.Font.Gotham
loadLabel.TextSize = 13
loadLabel.TextXAlignment = Enum.TextXAlignment.Left
loadLabel.TextColor3 = Color3.fromRGB(255, 201, 87)
loadLabel.Text = "Loading assets..."
loadLabel.Parent = panel

local fpsSmoothed = 60
local elapsed = 0

RunService.RenderStepped:Connect(function(deltaTime)
	if deltaTime <= 0 then
		return
	end

	local fpsInstant = 1 / deltaTime
	fpsSmoothed = fpsSmoothed * 0.9 + fpsInstant * 0.1
	elapsed += deltaTime

	if elapsed < UPDATE_EVERY_SECONDS then
		return
	end
	elapsed = 0

	fpsLabel.Text = string.format("FPS: %d", math.floor(fpsSmoothed + 0.5))

	local queue = ContentProvider.RequestQueueSize
	local loaded = game:IsLoaded()
	local stillLoading = (not loaded) or queue > 0

	if stillLoading then
		loadLabel.Text = string.format("Loading assets... (queue: %d)", queue)
		loadLabel.TextColor3 = Color3.fromRGB(255, 201, 87)
	else
		loadLabel.Text = "Assets ready"
		loadLabel.TextColor3 = Color3.fromRGB(88, 220, 131)
	end
end)
