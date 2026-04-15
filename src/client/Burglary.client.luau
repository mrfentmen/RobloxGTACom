local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local BurglaryRemotes = require(ReplicatedStorage.Shared.BurglaryRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local burglaryFolder = ReplicatedStorage:WaitForChild(BurglaryRemotes.FolderName)
local burglaryActionRemote = burglaryFolder:WaitForChild(BurglaryRemotes.Action)
local burglaryUpdatedRemote = burglaryFolder:WaitForChild(BurglaryRemotes.Updated)

local minigameActive = false
local minigameDuration = 0
local linePosition = 0.5
local displayLinePosition = 0.5
local targetLinePosition = 0.5
local estimatedLineVelocity = 0
local minigameStartedAt = 0
local lastServerUpdateAt = 0
local lastServerLineAt = 0
local sessionCancelSent = false

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "BurglaryHud"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(360, 146)
panel.Position = UDim2.new(0.5, -180, 1, -220)
panel.BackgroundColor3 = Color3.fromRGB(35, 23, 19)
panel.BackgroundTransparency = 0.08
panel.BorderSizePixel = 0
panel.Parent = screenGui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -16, 0, 24)
titleLabel.Position = UDim2.fromOffset(8, 6)
titleLabel.BackgroundTransparency = 1
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextColor3 = Color3.fromRGB(247, 231, 214)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 14
titleLabel.Text = "Burglary"
titleLabel.Parent = panel

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -16, 0, 18)
statusLabel.Position = UDim2.fromOffset(8, 30)
statusLabel.BackgroundTransparency = 1
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextColor3 = Color3.fromRGB(214, 196, 176)
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.Text = "Wait for a burglary attempt..."
statusLabel.Parent = panel

local barBack = Instance.new("Frame")
barBack.Size = UDim2.new(1, -16, 0, 24)
barBack.Position = UDim2.fromOffset(8, 56)
barBack.BackgroundColor3 = Color3.fromRGB(74, 50, 37)
barBack.BorderSizePixel = 0
barBack.Parent = panel
Instance.new("UICorner", barBack).CornerRadius = UDim.new(0, 8)

local greenZone = Instance.new("Frame")
greenZone.Size = UDim2.new(0.3, 0, 1, 0)
greenZone.Position = UDim2.new(0.35, 0, 0, 0)
greenZone.BackgroundColor3 = Color3.fromRGB(99, 188, 102)
greenZone.BackgroundTransparency = 0.18
greenZone.BorderSizePixel = 0
greenZone.Parent = barBack
Instance.new("UICorner", greenZone).CornerRadius = UDim.new(0, 8)

local yellowZone = Instance.new("Frame")
yellowZone.Size = UDim2.new(0.1, 0, 1, 0)
yellowZone.Position = UDim2.new(0.45, 0, 0, 0)
yellowZone.BackgroundColor3 = Color3.fromRGB(243, 206, 67)
yellowZone.BackgroundTransparency = 0.1
yellowZone.BorderSizePixel = 0
yellowZone.Parent = barBack
Instance.new("UICorner", yellowZone).CornerRadius = UDim.new(0, 8)

local lineMarker = Instance.new("Frame")
lineMarker.Size = UDim2.fromOffset(6, 30)
lineMarker.AnchorPoint = Vector2.new(0.5, 0.5)
lineMarker.Position = UDim2.new(0.5, 0, 0.5, 0)
lineMarker.BackgroundColor3 = Color3.fromRGB(245, 241, 236)
lineMarker.BorderSizePixel = 0
lineMarker.Parent = barBack
Instance.new("UICorner", lineMarker).CornerRadius = UDim.new(0, 4)

local progressBack = Instance.new("Frame")
progressBack.Size = UDim2.new(1, -16, 0, 10)
progressBack.Position = UDim2.fromOffset(8, 90)
progressBack.BackgroundColor3 = Color3.fromRGB(68, 44, 34)
progressBack.BorderSizePixel = 0
progressBack.Parent = panel
Instance.new("UICorner", progressBack).CornerRadius = UDim.new(0, 6)

local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.new(0, 0, 1, 0)
progressFill.BackgroundColor3 = Color3.fromRGB(233, 126, 81)
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBack
Instance.new("UICorner", progressFill).CornerRadius = UDim.new(0, 6)

local hintLabel = Instance.new("TextLabel")
hintLabel.Size = UDim2.new(1, -16, 0, 36)
hintLabel.Position = UDim2.fromOffset(8, 106)
hintLabel.BackgroundTransparency = 1
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.TextYAlignment = Enum.TextYAlignment.Top
hintLabel.TextWrapped = true
hintLabel.TextColor3 = Color3.fromRGB(214, 182, 156)
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 11
hintLabel.Text = "Press LMB while the line is in green or yellow. Yellow gives more luck."
hintLabel.Parent = panel

local function setVisible(visible)
	screenGui.Enabled = visible
end

local function beginMinigame(payload)
	minigameActive = true
	minigameDuration = math.max(0.1, payload.duration or 3)
	linePosition = payload.linePosition or 0.5
	displayLinePosition = linePosition
	targetLinePosition = linePosition
	estimatedLineVelocity = 0
	minigameStartedAt = os.clock()
	lastServerUpdateAt = minigameStartedAt
	lastServerLineAt = minigameStartedAt
	sessionCancelSent = false

	greenZone.Size = UDim2.new(payload.greenSize or 0.3, 0, 1, 0)
	greenZone.Position = UDim2.new((payload.greenCenter or 0.5) - ((payload.greenSize or 0.3) * 0.5), 0, 0, 0)
	yellowZone.Size = UDim2.new(payload.yellowSize or 0.1, 0, 1, 0)
	yellowZone.Position = UDim2.new((payload.yellowCenter or 0.5) - ((payload.yellowSize or 0.1) * 0.5), 0, 0, 0)
	lineMarker.Position = UDim2.new(linePosition, 0, 0.5, 0)
	progressFill.Size = UDim2.new(0, 0, 1, 0)

	if payload.actionType == "house" then
		titleLabel.Text = "Lockpick House"
	else
		titleLabel.Text = "Pickpocket"
	end
	statusLabel.Text = "Click to stop the line"
	setVisible(true)
end

local function finishMinigame(text)
	minigameActive = false
	statusLabel.Text = text
	task.delay(1.25, function()
		if not minigameActive then
			setVisible(false)
		end
	end)
end

local function onBurglaryUpdate(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "StartDenied" then
		finishMinigame(payload.reason or "Cannot start burglary")
		return
	end

	if action == "MinigameStarted" then
		beginMinigame(payload)
		return
	end

	if action == "MinigameUpdate" then
		if not minigameActive then
			return
		end
		local nowTs = os.clock()
		local incoming = math.clamp(payload.linePosition or linePosition, 0, 1)
		local dt = math.max(1 / 240, nowTs - lastServerLineAt)
		estimatedLineVelocity = math.clamp((incoming - targetLinePosition) / dt, -3, 3)
		targetLinePosition = incoming
		linePosition = incoming
		lastServerLineAt = nowTs
		lastServerUpdateAt = nowTs

		local timeLeft = math.max(0, payload.timeLeft or 0)
		local elapsedRatio = minigameDuration > 0 and math.clamp(1 - (timeLeft / minigameDuration), 0, 1) or 0
		progressFill.Size = UDim2.new(elapsedRatio, 0, 1, 0)
		statusLabel.Text = string.format("Click now (%.1fs)", timeLeft)
		return
	end

	if action == "Resolved" then
		local zone = payload.zone == "yellow" and "YELLOW" or "GREEN"
		finishMinigame(string.format("%s success: +$%d (+%d XP)", zone, payload.money or 0, payload.xp or 0))
		return
	end

	if action == "Failed" then
		finishMinigame(payload.reason or "Failed")
		return
	end
end

burglaryUpdatedRemote.OnClientEvent:Connect(onBurglaryUpdate)

RunService.RenderStepped:Connect(function(dt)
	if not minigameActive then
		return
	end

	local nowTs = os.clock()

	-- Predict a tiny amount between server packets, then smooth toward it.
	local predicted = targetLinePosition + (estimatedLineVelocity * (nowTs - lastServerLineAt))
	predicted = math.clamp(predicted, 0, 1)
	local smoothAlpha = math.clamp(dt * 16, 0, 1)
	displayLinePosition += (predicted - displayLinePosition) * smoothAlpha
	lineMarker.Position = UDim2.new(displayLinePosition, 0, 0.5, 0)

	-- Keep progress smooth even if a packet arrives late.
	if minigameDuration > 0 then
		local elapsedRatio = math.clamp((nowTs - minigameStartedAt) / minigameDuration, 0, 1)
		progressFill.Size = UDim2.new(elapsedRatio, 0, 1, 0)
	end

	-- Watchdog: if updates stall, cancel locally and tell server once.
	if (nowTs - lastServerUpdateAt) > 0.75 and not sessionCancelSent then
		sessionCancelSent = true
		burglaryActionRemote:FireServer({ action = "Cancel" })
		finishMinigame("Attempt interrupted, try again")
		return
	end

	-- Absolute max runtime safety in case no terminal packet arrives.
	if (nowTs - minigameStartedAt) > (minigameDuration + 1.5) and not sessionCancelSent then
		sessionCancelSent = true
		burglaryActionRemote:FireServer({ action = "Cancel" })
		finishMinigame("Attempt ended, retry")
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if not minigameActive then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	burglaryActionRemote:FireServer({ action = "Stop" })
end)
