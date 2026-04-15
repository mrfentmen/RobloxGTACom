local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local HackingRemotes = require(ReplicatedStorage.Shared.HackingRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local folder = ReplicatedStorage:WaitForChild(HackingRemotes.FolderName)
local actionRemote = folder:WaitForChild(HackingRemotes.Action)
local updatedRemote = folder:WaitForChild(HackingRemotes.Updated)

local active = false
local phase = "idle"
local sequence = {}
local sequenceLength = 0
local inputProgress = 0
local revealEndsAt = 0
local inputEndsAt = 0
local statusColorIdle = Color3.fromRGB(176, 192, 218)
local statusColorOk = Color3.fromRGB(176, 242, 188)
local statusColorFail = Color3.fromRGB(255, 171, 171)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "HackingHud"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(460, 224)
panel.Position = UDim2.new(0.5, -230, 0.5, -112)
panel.BackgroundColor3 = Color3.fromRGB(16, 25, 37)
panel.BorderSizePixel = 0
panel.Parent = screenGui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(14, 10)
title.Size = UDim2.new(1, -28, 0, 24)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.TextColor3 = Color3.fromRGB(230, 244, 255)
title.Text = "Hacking Sequence"
title.Parent = panel

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Position = UDim2.fromOffset(14, 38)
status.Size = UDim2.new(1, -28, 0, 20)
status.TextXAlignment = Enum.TextXAlignment.Left
status.Font = Enum.Font.Gotham
status.TextSize = 13
status.TextColor3 = statusColorIdle
status.Text = "Waiting..."
status.Parent = panel

local codeBox = Instance.new("Frame")
codeBox.Position = UDim2.fromOffset(14, 68)
codeBox.Size = UDim2.new(1, -28, 0, 68)
codeBox.BackgroundColor3 = Color3.fromRGB(30, 44, 62)
codeBox.BorderSizePixel = 0
codeBox.Parent = panel
Instance.new("UICorner", codeBox).CornerRadius = UDim.new(0, 8)

local codeLabel = Instance.new("TextLabel")
codeLabel.BackgroundTransparency = 1
codeLabel.Size = UDim2.new(1, -20, 1, 0)
codeLabel.Position = UDim2.fromOffset(10, 0)
codeLabel.Font = Enum.Font.Code
codeLabel.TextSize = 34
codeLabel.TextColor3 = Color3.fromRGB(136, 231, 173)
codeLabel.Text = "----"
codeLabel.Parent = codeBox

local inputHint = Instance.new("TextLabel")
inputHint.BackgroundTransparency = 1
inputHint.Position = UDim2.fromOffset(14, 144)
inputHint.Size = UDim2.new(1, -28, 0, 18)
inputHint.TextXAlignment = Enum.TextXAlignment.Left
inputHint.Font = Enum.Font.Gotham
inputHint.TextSize = 12
inputHint.TextColor3 = Color3.fromRGB(155, 178, 205)
inputHint.Text = "Press 1-4 in order"
inputHint.Parent = panel

local progressBack = Instance.new("Frame")
progressBack.Position = UDim2.fromOffset(14, 170)
progressBack.Size = UDim2.new(1, -28, 0, 12)
progressBack.BackgroundColor3 = Color3.fromRGB(41, 57, 80)
progressBack.BorderSizePixel = 0
progressBack.Parent = panel
Instance.new("UICorner", progressBack).CornerRadius = UDim.new(0, 6)

local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.new(0, 0, 1, 0)
progressFill.BackgroundColor3 = Color3.fromRGB(104, 199, 136)
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBack
Instance.new("UICorner", progressFill).CornerRadius = UDim.new(0, 6)

local function show(activeState)
	screenGui.Enabled = activeState
end

local function closeWithDelay(text, color)
	active = false
	phase = "idle"
	status.Text = text
	status.TextColor3 = color or statusColorIdle
	task.delay(1.25, function()
		if not active then
			show(false)
		end
	end)
end

local function updateProgressBar()
	if sequenceLength <= 0 then
		progressFill.Size = UDim2.new(0, 0, 1, 0)
		return
	end
	local ratio = math.clamp(inputProgress / sequenceLength, 0, 1)
	progressFill.Size = UDim2.new(ratio, 0, 1, 0)
end

local function begin(payload)
	active = true
	phase = "revealing"
	sequence = {}
	inputProgress = 0
	for _, value in ipairs(payload.sequence or {}) do
		table.insert(sequence, tostring(value))
	end
	sequenceLength = #sequence
	updateProgressBar()
	revealEndsAt = os.clock() + (payload.revealSeconds or 2)
	inputEndsAt = 0

	codeLabel.Text = table.concat(sequence, " - ")
	status.Text = "Memorize the sequence"
	status.TextColor3 = statusColorOk
	show(true)
end

local function startInput(payload)
	if not active then
		return
	end
	phase = "input"
	inputProgress = 0
	updateProgressBar()
	inputEndsAt = os.clock() + (payload.inputWindowSeconds or 8)
	codeLabel.Text = string.rep("? ", math.max(1, sequenceLength))
	status.Text = "Repeat it now"
	status.TextColor3 = statusColorIdle
end

local function onUpdate(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "MinigameStarted" then
		begin(payload)
		return
	end

	if action == "InputStart" then
		startInput(payload)
		return
	end

	if action == "Progress" then
		if not active then
			return
		end
		inputProgress = math.max(0, (payload.nextIndex or 1) - 1)
		updateProgressBar()
		return
	end

	if action == "Resolved" then
		closeWithDelay(string.format("Hack success: +$%d (+%d XP)", payload.money or 0, payload.xp or 0), statusColorOk)
		return
	end

	if action == "Failed" then
		closeWithDelay(payload.reason or "Hack failed", statusColorFail)
		return
	end
end

updatedRemote.OnClientEvent:Connect(onUpdate)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not active then
		return
	end

	if input.KeyCode == Enum.KeyCode.Escape then
		actionRemote:FireServer({ action = "Cancel" })
		return
	end

	if phase ~= "input" then
		return
	end

	local digit = nil
	if input.KeyCode == Enum.KeyCode.One or input.KeyCode == Enum.KeyCode.KeypadOne then
		digit = 1
	elseif input.KeyCode == Enum.KeyCode.Two or input.KeyCode == Enum.KeyCode.KeypadTwo then
		digit = 2
	elseif input.KeyCode == Enum.KeyCode.Three or input.KeyCode == Enum.KeyCode.KeypadThree then
		digit = 3
	elseif input.KeyCode == Enum.KeyCode.Four or input.KeyCode == Enum.KeyCode.KeypadFour then
		digit = 4
	end

	if digit then
		actionRemote:FireServer({ action = "InputStep", digit = digit })
	end
end)

RunService.RenderStepped:Connect(function()
	if not active then
		return
	end

	if phase == "revealing" then
		local remaining = math.max(0, revealEndsAt - os.clock())
		status.Text = string.format("Memorize (%.1fs)", remaining)
		return
	end

	if phase == "input" then
		local remaining = math.max(0, inputEndsAt - os.clock())
		status.Text = string.format("Repeat now (%.1fs)", remaining)
	end
end)
