local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ContentProvider = game:GetService("ContentProvider")

local localPlayer = Players.LocalPlayer

local SHOW_IN_STUDIO_ONLY = false
local HUD_ATTRIBUTE_NAME = "EnableTempPerfHud"
local UPDATE_EVERY_SECONDS = 0.15
local STREAM_STATS_PREFIX = "ChunkStream_"

if SHOW_IN_STUDIO_ONLY and not RunService:IsStudio() then
	return
end

local playerGui = localPlayer:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "TempPerfHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 9999
gui.Enabled = workspace:GetAttribute(HUD_ATTRIBUTE_NAME) ~= false
gui.Parent = playerGui

workspace:GetAttributeChangedSignal(HUD_ATTRIBUTE_NAME):Connect(function()
	gui.Enabled = workspace:GetAttribute(HUD_ATTRIBUTE_NAME) ~= false
end)

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0, 0)
panel.Position = UDim2.fromOffset(12, 12)
panel.Size = UDim2.fromOffset(320, 102)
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

local chunkLabel = Instance.new("TextLabel")
chunkLabel.BackgroundTransparency = 1
chunkLabel.Size = UDim2.new(1, -14, 0, 20)
chunkLabel.Position = UDim2.fromOffset(8, 74)
chunkLabel.Font = Enum.Font.Gotham
chunkLabel.TextSize = 13
chunkLabel.TextXAlignment = Enum.TextXAlignment.Left
chunkLabel.TextColor3 = Color3.fromRGB(149, 196, 255)
chunkLabel.Text = "Chunks: waiting for server stats..."
chunkLabel.Parent = panel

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

	local streamEnabled = workspace:GetAttribute(STREAM_STATS_PREFIX .. "Enabled")
	local engineStreamingEnabled = workspace.StreamingEnabled

	if streamEnabled == nil then
		if engineStreamingEnabled then
			chunkLabel.Text = "Chunks: waiting for runtime chunk stats..."
			chunkLabel.TextColor3 = Color3.fromRGB(149, 196, 255)
		else
			chunkLabel.Text = "Chunks: engine streaming disabled"
			chunkLabel.TextColor3 = Color3.fromRGB(178, 182, 191)
		end
		return
	end

	if streamEnabled ~= true then
		if engineStreamingEnabled then
			chunkLabel.Text = "Chunks: runtime chunk service disabled"
		else
			chunkLabel.Text = "Chunks: engine + runtime streaming disabled"
		end
		chunkLabel.TextColor3 = Color3.fromRGB(178, 182, 191)
		return
	end

	local playersInChunks = workspace:GetAttribute(STREAM_STATS_PREFIX .. "Players") or 0
	local totalChunks = workspace:GetAttribute(STREAM_STATS_PREFIX .. "TotalChunks") or 0
	local loadedFolders = workspace:GetAttribute(STREAM_STATS_PREFIX .. "LoadedFolders") or 0
	local storedFolders = workspace:GetAttribute(STREAM_STATS_PREFIX .. "StoredFolders") or 0
	local lastLoads = workspace:GetAttribute(STREAM_STATS_PREFIX .. "LastLoads") or 0
	local lastUnloads = workspace:GetAttribute(STREAM_STATS_PREFIX .. "LastUnloads") or 0

	chunkLabel.Text = string.format(
		"Chunks p:%d c:%d live:%d stored:%d (+%d/-%d)",
		playersInChunks,
		totalChunks,
		loadedFolders,
		storedFolders,
		lastLoads,
		lastUnloads
	)
	chunkLabel.TextColor3 = Color3.fromRGB(149, 196, 255)
end)
