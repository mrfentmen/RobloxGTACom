local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local AdminConfig = require(ReplicatedStorage.Shared.AdminConfig)

local localPlayer = Players.LocalPlayer

-- Check if player is admin or in Studio
if not RunService:IsStudio() and not AdminConfig.isAdmin(localPlayer.UserId) then
	return
end
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(InventoryRemotes.Action)

local moneyRemoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local moneyActionRemote = moneyRemoteFolder:WaitForChild(MoneyRemotes.Action)

local function themeColor(r, g, b)
	return Color3.fromRGB(r, g, b)
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "DevAdminPanel"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.Size = UDim2.fromOffset(420, 420)
root.Position = UDim2.new(0.5, -210, 0.5, -210)
root.BackgroundColor3 = themeColor(22, 27, 34)
root.BorderSizePixel = 0
root.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = root

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 30)
title.Position = UDim2.fromOffset(10, 8)
title.BackgroundTransparency = 1
title.Text = "Dev Admin Panel (F8)"
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = themeColor(230, 238, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.Parent = root

local subtitle = Instance.new("TextLabel")
subtitle.Size = UDim2.new(1, -20, 0, 20)
subtitle.Position = UDim2.fromOffset(10, 36)
subtitle.BackgroundTransparency = 1
subtitle.Text = "Admins and Studio. Target by player name, or leave as me."
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.TextColor3 = themeColor(160, 170, 190)
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 12
subtitle.Parent = root

local function createLabel(text, y)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -20, 0, 18)
	label.Position = UDim2.fromOffset(10, y)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = themeColor(205, 215, 230)
	label.Font = Enum.Font.GothamSemibold
	label.TextSize = 13
	label.Parent = root
	return label
end

local function createTextBox(placeholder, y, width)
	local box = Instance.new("TextBox")
	box.Size = UDim2.fromOffset(width, 30)
	box.Position = UDim2.fromOffset(10, y)
	box.BackgroundColor3 = themeColor(35, 42, 53)
	box.TextColor3 = themeColor(240, 245, 255)
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = themeColor(140, 155, 180)
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.Font = Enum.Font.Gotham
	box.TextSize = 13
	box.ClearTextOnFocus = false
	box.BorderSizePixel = 0
	box.Parent = root

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 6)
	boxCorner.Parent = box

	return box
end

local function createButton(text, x, y, width, color)
	local button = Instance.new("TextButton")
	button.Size = UDim2.fromOffset(width, 30)
	button.Position = UDim2.fromOffset(x, y)
	button.BackgroundColor3 = color
	button.TextColor3 = themeColor(245, 250, 255)
	button.Text = text
	button.Font = Enum.Font.GothamSemibold
	button.TextSize = 13
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Parent = root

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 6)
	buttonCorner.Parent = button

	return button
end

createLabel("Target Player", 70)
local targetBox = createTextBox("me", 92, 400)
targetBox.Text = "me"

createLabel("Spawn Item", 132)
local itemBox = createTextBox("item id", 154, 250)
itemBox.Text = "cash"
local itemAmountBox = createTextBox("amount", 154, 70)
itemAmountBox.Position = UDim2.fromOffset(270, 154)
itemAmountBox.Text = "1"
local spawnItemButton = createButton("Spawn", 345, 154, 65, themeColor(58, 119, 208))

createLabel("Money", 194)
local moneyAmountBox = createTextBox("money amount", 216, 190)
moneyAmountBox.Text = "100"
local addMoneyButton = createButton("Add Money", 210, 216, 95, themeColor(47, 155, 91))

createLabel("States", 256)
local normalButton = createButton("Normal", 10, 278, 75, themeColor(58, 119, 208))
local injuredButton = createButton("Injured", 90, 278, 75, themeColor(194, 133, 42))
local downedButton = createButton("Downed", 170, 278, 75, themeColor(176, 89, 55))
local frozenButton = createButton("Frozen", 250, 278, 75, themeColor(68, 144, 180))
local killButton = createButton("Kill", 330, 278, 80, themeColor(170, 58, 58))

createLabel("Quick Items", 318)
local quickItemNames = {}
for itemId, _ in pairs(InventoryConfig.Items) do
	table.insert(quickItemNames, itemId)
end
table.sort(quickItemNames)

local quickItemsText = table.concat(quickItemNames, ", ")
local quickItemsLabel = Instance.new("TextLabel")
quickItemsLabel.Size = UDim2.new(1, -20, 0, 32)
quickItemsLabel.Position = UDim2.fromOffset(10, 340)
quickItemsLabel.BackgroundColor3 = themeColor(35, 42, 53)
quickItemsLabel.TextColor3 = themeColor(205, 215, 230)
quickItemsLabel.TextXAlignment = Enum.TextXAlignment.Left
quickItemsLabel.Text = " " .. quickItemsText
quickItemsLabel.Font = Enum.Font.Gotham
quickItemsLabel.TextSize = 12
quickItemsLabel.BorderSizePixel = 0
quickItemsLabel.Parent = root

local quickItemsCorner = Instance.new("UICorner")
quickItemsCorner.CornerRadius = UDim.new(0, 6)
quickItemsCorner.Parent = quickItemsLabel

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -20, 0, 24)
statusLabel.Position = UDim2.fromOffset(10, 380)
statusLabel.BackgroundTransparency = 1
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextColor3 = themeColor(145, 220, 145)
statusLabel.Text = "Ready"
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.Parent = root

local function parseAmount(text, fallback)
	local value = tonumber(text)
	if value == nil then
		return fallback
	end
	value = math.floor(value)
	if value < 1 then
		return fallback
	end
	return value
end

local function getTargetName()
	local text = string.gsub(targetBox.Text, "^%s+", "")
	text = string.gsub(text, "%s+$", "")
	if text == "" then
		return "me"
	end
	return text
end

local function sendAction(payload)
	actionRemote:FireServer(payload)
	statusLabel.Text = "Sent: " .. payload.action
end

local function sendMoneyAction(payload)
	moneyActionRemote:FireServer(payload)
	statusLabel.Text = "Sent: " .. payload.action
end

spawnItemButton.MouseButton1Click:Connect(function()
	local itemId = string.lower(itemBox.Text)
	if not InventoryConfig.isValidItem(itemId) then
		statusLabel.Text = "Invalid item id"
		return
	end
	if itemId == "cash" then
		local cashAmount = parseAmount(moneyAmountBox.Text, 100)
		sendMoneyAction({
			action = "DebugSpawnCash",
			targetName = getTargetName(),
			amount = cashAmount,
		})
	else
		local amount = parseAmount(itemAmountBox.Text, 1)
		sendAction({
			action = "DebugGrant",
			targetName = getTargetName(),
			itemId = itemId,
			amount = amount,
		})
	end
end)

addMoneyButton.MouseButton1Click:Connect(function()
	local amount = parseAmount(moneyAmountBox.Text, 100)
	sendMoneyAction({
		action = "DebugGainMoney",
		targetName = getTargetName(),
		amount = amount,
	})
end)

local function bindStateButton(button, stateName)
	button.MouseButton1Click:Connect(function()
		sendAction({
			action = "DebugSetState",
			targetName = getTargetName(),
			stateName = stateName,
		})
	end)
end

bindStateButton(normalButton, "normal")
bindStateButton(injuredButton, "injured")
bindStateButton(downedButton, "downed")
bindStateButton(frozenButton, "frozen")
bindStateButton(killButton, "kill")

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F8 then
		screenGui.Enabled = not screenGui.Enabled
	end
end)
