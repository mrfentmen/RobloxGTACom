local CollectionService = game:GetService("CollectionService")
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
local inputBuffer = {}
local inputSubmitted = false
local revealEndsAt = 0
local inputEndsAt = 0
local canDismissPromptOnClick = false
local statusColorIdle = Color3.fromRGB(176, 192, 218)
local statusColorOk = Color3.fromRGB(176, 242, 188)
local statusColorFail = Color3.fromRGB(255, 171, 171)
local numPadConnections = {}
local lastNumPadPressAt = 0
local lastNumPadPressKey = ""
local updateProgressBar
local handleDigitInput
local handleDeleteInput
local status

local function findTaggedGui(tagName)
	for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
		if instance:IsDescendantOf(playerGui) then
			return instance
		end
	end
	return nil
end

local function getHackPromptStartGui()
	local prompt = findTaggedGui("HackPromptStart")
	if prompt and prompt:IsA("GuiObject") then
		return prompt
	end
	return nil
end

local function getHackCodeGui()
	local codeGui = findTaggedGui("HackCode")
	if codeGui and (codeGui:IsA("TextLabel") or codeGui:IsA("TextButton") or codeGui:IsA("TextBox")) then
		return codeGui
	end
	return nil
end

local function getHackMinigameGui()
	local miniGame = findTaggedGui("BankHackMiniGame")
	if miniGame and miniGame:IsA("GuiObject") then
		return miniGame
	end
	return nil
end

local function getHackInputGui()
	local inputGui = findTaggedGui("HackInput")
	if inputGui and (inputGui:IsA("TextLabel") or inputGui:IsA("TextButton") or inputGui:IsA("TextBox")) then
		return inputGui
	end
	return nil
end

local function getHackSuccessGui()
	local successGui = findTaggedGui("HackSuccess")
	if successGui and successGui:IsA("GuiObject") then
		return successGui
	end
	return nil
end

local function getHackFailGui()
	local failGui = findTaggedGui("HackFail")
	if failGui and failGui:IsA("GuiObject") then
		return failGui
	end
	return nil
end

local function getNumPadGui()
	local numPad = findTaggedGui("NumPad")
	if numPad and numPad:IsA("GuiObject") then
		return numPad
	end
	return nil
end

local function hasTaggedHackUi()
	return getHackPromptStartGui() ~= nil or getHackCodeGui() ~= nil or getHackMinigameGui() ~= nil
end

local function setHackPromptVisible(isVisible)
	local prompt = getHackPromptStartGui()
	if prompt then
		prompt.Visible = isVisible
	end
end

local function setHackCodeText(text)
	local codeGui = getHackCodeGui()
	if codeGui then
		codeGui.Text = text
		codeGui.Visible = true
		return true
	end
	return false
end

local function setResultTextBackground(color)
	local codeGui = getHackCodeGui()
	if codeGui and codeGui:IsA("GuiObject") then
		if color then
			codeGui.BackgroundColor3 = color
			codeGui.BackgroundTransparency = 0.25
		else
			codeGui.BackgroundTransparency = 1
		end
	end

	if status then
		if color then
			status.BackgroundColor3 = color
			status.BackgroundTransparency = 0.25
		else
			status.BackgroundTransparency = 1
		end
	end
end

local function setHackMinigameVisible(isVisible)
	local miniGame = getHackMinigameGui()
	if miniGame then
		miniGame.Visible = isVisible
	end
end

local function setHackInputText(text)
	local inputGui = getHackInputGui()
	if inputGui then
		inputGui.Text = text
		inputGui.Visible = true
	end
end

local function setResultVisible(successVisible, failVisible)
	local successGui = getHackSuccessGui()
	if successGui then
		successGui.Visible = successVisible
	end
	local failGui = getHackFailGui()
	if failGui then
		failGui.Visible = failVisible
	end
end

local function disconnectNumPadConnections()
	for _, connection in ipairs(numPadConnections) do
		connection:Disconnect()
	end
	table.clear(numPadConnections)
end

local function getNumPadActionFromName(rawName)
	if typeof(rawName) ~= "string" then
		return nil, nil
	end

	local lowered = string.lower(rawName)
	if lowered == "del" then
		return "delete", nil
	end
	if lowered == "empty" then
		return "empty", nil
	end

	local digit = tonumber(lowered)
	if digit ~= nil then
		return "digit", math.floor(digit)
	end

	return nil, nil
end

local function triggerNumPadAction(actionKind, digit, actionKey)
	local nowTs = os.clock()
	if actionKey == lastNumPadPressKey and (nowTs - lastNumPadPressAt) < 0.06 then
		return
	end
	lastNumPadPressAt = nowTs
	lastNumPadPressKey = actionKey

	if actionKind == "delete" then
		handleDeleteInput()
		return
	end
	if actionKind == "digit" and digit ~= nil then
		handleDigitInput(digit)
	end
end

local function renderInputBuffer()
	local parts = {}
	for index = 1, math.max(sequenceLength, 1) do
		if inputBuffer[index] ~= nil then
			table.insert(parts, tostring(inputBuffer[index]))
		else
			table.insert(parts, "_")
		end
	end
	setHackInputText(table.concat(parts, " "))
end

local function submitInputBuffer()
	if inputSubmitted or #inputBuffer ~= sequenceLength or sequenceLength <= 0 then
		return
	end
	inputSubmitted = true
	status.Text = "Checking sequence..."
	actionRemote:FireServer({ action = "InputSequence", digits = table.clone(inputBuffer) })
end

handleDigitInput = function(digit)
	if not active or phase ~= "input" or inputSubmitted then
		return
	end
	if #inputBuffer >= sequenceLength then
		return
	end

	table.insert(inputBuffer, digit)
	inputProgress = #inputBuffer
	updateProgressBar()
	renderInputBuffer()

	if #inputBuffer >= sequenceLength then
		submitInputBuffer()
	end
end

handleDeleteInput = function()
	if not active or phase ~= "input" or inputSubmitted then
		return
	end
	if #inputBuffer <= 0 then
		return
	end

	table.remove(inputBuffer, #inputBuffer)
	inputProgress = #inputBuffer
	updateProgressBar()
	renderInputBuffer()
end

local function connectNumPadGuiObject(guiObject, actionKind, digit, actionKey)
	if not guiObject or not guiObject:IsA("GuiObject") then
		return false
	end

	if guiObject:IsA("GuiButton") then
		table.insert(numPadConnections, guiObject.Activated:Connect(function()
			triggerNumPadAction(actionKind, digit, actionKey)
		end))
		return true
	end

	guiObject.Active = true
	table.insert(numPadConnections, guiObject.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			triggerNumPadAction(actionKind, digit, actionKey)
		end
	end))
	return true
end

local function bindTaggedNumPadButtons()
	local boundAny = false

	for digit = 1, 9 do
		local tagName = "numpad" .. tostring(digit)
		local tagged = findTaggedGui(tagName)
		if connectNumPadGuiObject(tagged, "digit", digit, tagName) then
			boundAny = true
		end
	end

	local deleteTagged = findTaggedGui("numpaddel")
	if connectNumPadGuiObject(deleteTagged, "delete", nil, "numpaddel") then
		boundAny = true
	end

	return boundAny
end

local function bindNumPadButtons()
	disconnectNumPadConnections()
	if bindTaggedNumPadButtons() then
		return
	end

	local numPad = getNumPadGui()
	if not numPad then
		return
	end

	for _, descendant in ipairs(numPad:GetDescendants()) do
		if descendant:IsA("GuiObject") then
			local actionKind, digit = getNumPadActionFromName(descendant.Name)
			if actionKind and actionKind ~= "empty" then
				local actionKey = string.lower(descendant.Name)
				connectNumPadGuiObject(descendant, actionKind, digit, actionKey)
			end
		end
	end
end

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

status = Instance.new("TextLabel")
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
	if hasTaggedHackUi() then
		screenGui.Enabled = false
		return
	end
	screenGui.Enabled = activeState
end

local function closeWithDelay(text, color)
	active = false
	phase = "idle"
	inputSubmitted = false
	canDismissPromptOnClick = false
	status.Text = text
	status.TextColor3 = color or statusColorIdle
	setResultTextBackground(color)
	setHackCodeText(text)
	setHackMinigameVisible(false)
	setHackInputText("")
	setResultVisible(color == statusColorOk, color == statusColorFail)
	disconnectNumPadConnections()
	task.delay(1.25, function()
		if not active then
			setHackPromptVisible(true)
			setResultVisible(false, false)
			canDismissPromptOnClick = true
			show(false)
		end
	end)
end

updateProgressBar = function()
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
	canDismissPromptOnClick = false
	sequence = {}
	inputProgress = 0
	inputBuffer = {}
	inputSubmitted = false
	for _, value in ipairs(payload.sequence or {}) do
		table.insert(sequence, tostring(value))
	end
	sequenceLength = #sequence
	updateProgressBar()
	revealEndsAt = os.clock() + (payload.revealSeconds or 2)
	inputEndsAt = 0

	codeLabel.Text = table.concat(sequence, " - ")
	setHackPromptVisible(false)
	setHackMinigameVisible(false)
	setResultVisible(false, false)
	setHackInputText("")
	setResultTextBackground(nil)
	setHackCodeText(table.concat(sequence, " - "))
	status.Text = "Memorize the sequence"
	status.TextColor3 = statusColorOk
	show(true)
end

local function startInput(payload)
	if not active then
		return
	end
	phase = "input"
	canDismissPromptOnClick = false
	inputProgress = 0
	inputBuffer = {}
	inputSubmitted = false
	updateProgressBar()
	inputEndsAt = os.clock() + (payload.inputWindowSeconds or 8)
	codeLabel.Text = string.rep("? ", math.max(1, sequenceLength))
	setHackCodeText(string.rep("? ", math.max(1, sequenceLength)))
	setHackMinigameVisible(true)
	setResultVisible(false, false)
	setResultTextBackground(nil)
	renderInputBuffer()
	bindNumPadButtons()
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
	if gameProcessed then
		return
	end

	if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
		and not active
		and canDismissPromptOnClick then
		setHackPromptVisible(false)
		setHackMinigameVisible(false)
		setResultVisible(false, false)
		setHackCodeText("")
		setHackInputText("")
		canDismissPromptOnClick = false
		return
	end

	if not active then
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
	elseif input.KeyCode == Enum.KeyCode.Zero or input.KeyCode == Enum.KeyCode.KeypadZero then
		digit = 0
	elseif input.KeyCode == Enum.KeyCode.Two or input.KeyCode == Enum.KeyCode.KeypadTwo then
		digit = 2
	elseif input.KeyCode == Enum.KeyCode.Three or input.KeyCode == Enum.KeyCode.KeypadThree then
		digit = 3
	elseif input.KeyCode == Enum.KeyCode.Four or input.KeyCode == Enum.KeyCode.KeypadFour then
		digit = 4
	elseif input.KeyCode == Enum.KeyCode.Five or input.KeyCode == Enum.KeyCode.KeypadFive then
		digit = 5
	elseif input.KeyCode == Enum.KeyCode.Six or input.KeyCode == Enum.KeyCode.KeypadSix then
		digit = 6
	elseif input.KeyCode == Enum.KeyCode.Seven or input.KeyCode == Enum.KeyCode.KeypadSeven then
		digit = 7
	elseif input.KeyCode == Enum.KeyCode.Eight or input.KeyCode == Enum.KeyCode.KeypadEight then
		digit = 8
	elseif input.KeyCode == Enum.KeyCode.Nine or input.KeyCode == Enum.KeyCode.KeypadNine then
		digit = 9
	elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
		handleDeleteInput()
		return
	end

	if digit then
		handleDigitInput(digit)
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
