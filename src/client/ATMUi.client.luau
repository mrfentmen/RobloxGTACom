local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local actionRemote = remoteFolder:WaitForChild(MoneyRemotes.Action)
local updatedRemote = remoteFolder:WaitForChild(MoneyRemotes.Updated)
local atmOpenedRemote = remoteFolder:WaitForChild(MoneyRemotes.ATMOpened)
local noticeRemote = remoteFolder:WaitForChild(MoneyRemotes.Notice)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "ATMUi"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(360, 286)
root.BackgroundColor3 = Color3.fromRGB(24, 31, 43)
root.BorderSizePixel = 0
root.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = root

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(14, 10)
title.Size = UDim2.new(1, -120, 0, 28)
title.Text = "ATM"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(228, 240, 255)
title.Parent = root

local closeButton = Instance.new("TextButton")
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -14, 0, 10)
closeButton.Size = UDim2.fromOffset(84, 30)
closeButton.BackgroundColor3 = Color3.fromRGB(62, 75, 100)
closeButton.BorderSizePixel = 0
closeButton.Text = "Close"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 12
closeButton.TextColor3 = Color3.fromRGB(240, 245, 255)
closeButton.Parent = root

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeButton

local walletLabel = Instance.new("TextLabel")
walletLabel.BackgroundTransparency = 1
walletLabel.Position = UDim2.fromOffset(14, 54)
walletLabel.Size = UDim2.new(1, -28, 0, 20)
walletLabel.Text = "Wallet: $0"
walletLabel.TextXAlignment = Enum.TextXAlignment.Left
walletLabel.Font = Enum.Font.GothamBold
walletLabel.TextSize = 16
walletLabel.TextColor3 = Color3.fromRGB(188, 255, 196)
walletLabel.Parent = root

local bankLabel = Instance.new("TextLabel")
bankLabel.BackgroundTransparency = 1
bankLabel.Position = UDim2.fromOffset(14, 78)
bankLabel.Size = UDim2.new(1, -28, 0, 20)
bankLabel.Text = "Bank: $0"
bankLabel.TextXAlignment = Enum.TextXAlignment.Left
bankLabel.Font = Enum.Font.GothamBold
bankLabel.TextSize = 16
bankLabel.TextColor3 = Color3.fromRGB(184, 224, 255)
bankLabel.Parent = root

local amountBox = Instance.new("TextBox")
amountBox.Position = UDim2.fromOffset(14, 114)
amountBox.Size = UDim2.fromOffset(332, 34)
amountBox.BackgroundColor3 = Color3.fromRGB(41, 51, 69)
amountBox.BorderSizePixel = 0
amountBox.Text = "100"
amountBox.PlaceholderText = "Amount"
amountBox.ClearTextOnFocus = false
amountBox.Font = Enum.Font.Gotham
amountBox.TextSize = 14
amountBox.TextColor3 = Color3.fromRGB(239, 245, 255)
amountBox.Parent = root

local amountCorner = Instance.new("UICorner")
amountCorner.CornerRadius = UDim.new(0, 6)
amountCorner.Parent = amountBox

local depositButton = Instance.new("TextButton")
depositButton.Position = UDim2.fromOffset(14, 158)
depositButton.Size = UDim2.fromOffset(160, 36)
depositButton.BackgroundColor3 = Color3.fromRGB(48, 132, 81)
depositButton.BorderSizePixel = 0
depositButton.Text = "Deposit"
depositButton.Font = Enum.Font.GothamBold
depositButton.TextSize = 13
depositButton.TextColor3 = Color3.fromRGB(240, 252, 243)
depositButton.Parent = root

local depositCorner = Instance.new("UICorner")
depositCorner.CornerRadius = UDim.new(0, 6)
depositCorner.Parent = depositButton

local withdrawButton = Instance.new("TextButton")
withdrawButton.Position = UDim2.fromOffset(186, 158)
withdrawButton.Size = UDim2.fromOffset(160, 36)
withdrawButton.BackgroundColor3 = Color3.fromRGB(55, 104, 158)
withdrawButton.BorderSizePixel = 0
withdrawButton.Text = "Withdraw"
withdrawButton.Font = Enum.Font.GothamBold
withdrawButton.TextSize = 13
withdrawButton.TextColor3 = Color3.fromRGB(238, 246, 255)
withdrawButton.Parent = root

local withdrawCorner = Instance.new("UICorner")
withdrawCorner.CornerRadius = UDim.new(0, 6)
withdrawCorner.Parent = withdrawButton

local hackButton = Instance.new("TextButton")
hackButton.Position = UDim2.fromOffset(14, 202)
hackButton.Size = UDim2.fromOffset(332, 36)
hackButton.BackgroundColor3 = Color3.fromRGB(154, 73, 42)
hackButton.BorderSizePixel = 0
hackButton.Text = "Hack"
hackButton.Font = Enum.Font.GothamBold
hackButton.TextSize = 13
hackButton.TextColor3 = Color3.fromRGB(255, 240, 232)
hackButton.Visible = false
hackButton.Parent = root

local hackCorner = Instance.new("UICorner")
hackCorner.CornerRadius = UDim.new(0, 6)
hackCorner.Parent = hackButton

local statusLabel = Instance.new("TextLabel")
statusLabel.BackgroundTransparency = 1
statusLabel.Position = UDim2.fromOffset(14, 248)
statusLabel.Size = UDim2.new(1, -28, 0, 20)
statusLabel.Text = "Use ATM prompt to open"
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.TextColor3 = Color3.fromRGB(171, 191, 220)
statusLabel.Parent = root

local noticeToken = 0
local canHackCurrentATM = false

local function withCommas(numberValue)
	local valueText = tostring(math.max(0, math.floor(numberValue or 0)))
	while true do
		local nextText, count = string.gsub(valueText, "^(%-?%d+)(%d%d%d)", "%1,%2")
		valueText = nextText
		if count == 0 then
			break
		end
	end
	return valueText
end

local function parseAmount()
	local amount = tonumber(amountBox.Text)
	if not amount then
		return nil
	end
	amount = math.floor(amount)
	if amount <= 0 then
		return nil
	end
	return amount
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	walletLabel.Text = "Wallet: $" .. withCommas(snapshot.walletMoney or 0)
	bankLabel.Text = "Bank: $" .. withCommas(snapshot.bankMoney or 0)
end

local function applyATMOpenPayload(payload)
	local snapshot = payload
	canHackCurrentATM = false
	hackButton.Visible = false
	hackButton.Text = "Hack"

	if typeof(payload) == "table" and typeof(payload.snapshot) == "table" then
		snapshot = payload.snapshot
		if payload.canHack == true then
			canHackCurrentATM = true
			hackButton.Visible = true
			if typeof(payload.hackButtonText) == "string" and payload.hackButtonText ~= "" then
				hackButton.Text = payload.hackButtonText
			end
		end
	end

	applySnapshot(snapshot)
end

local function closeUi()
	screenGui.Enabled = false
end

closeButton.MouseButton1Click:Connect(closeUi)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape and screenGui.Enabled then
		closeUi()
	end
end)

depositButton.MouseButton1Click:Connect(function()
	local amount = parseAmount()
	if not amount then
		statusLabel.Text = "Enter a valid amount"
		return
	end
	actionRemote:FireServer({ action = "ATMDepositMoney", amount = amount })
end)

withdrawButton.MouseButton1Click:Connect(function()
	local amount = parseAmount()
	if not amount then
		statusLabel.Text = "Enter a valid amount"
		return
	end
	actionRemote:FireServer({ action = "ATMWithdrawMoney", amount = amount })
end)

hackButton.MouseButton1Click:Connect(function()
	if not canHackCurrentATM then
		statusLabel.Text = "This ATM cannot be hacked"
		return
	end
	actionRemote:FireServer({ action = "ATMHack" })
end)

updatedRemote.OnClientEvent:Connect(function(snapshot)
	if not screenGui.Enabled then
		return
	end
	applySnapshot(snapshot)
end)

noticeRemote.OnClientEvent:Connect(function(message)
	if typeof(message) ~= "string" then
		return
	end
	noticeToken += 1
	local token = noticeToken
	statusLabel.Text = message
	statusLabel.TextColor3 = string.find(string.lower(message), "failed", 1, true) and Color3.fromRGB(255, 161, 161) or Color3.fromRGB(170, 222, 178)

	task.delay(2.6, function()
		if token ~= noticeToken then
			return
		end
		statusLabel.TextColor3 = Color3.fromRGB(171, 191, 220)
	end)
end)

atmOpenedRemote.OnClientEvent:Connect(function(payload)
	screenGui.Enabled = true
	statusLabel.Text = "ATM access granted"
	statusLabel.TextColor3 = Color3.fromRGB(170, 222, 178)
	applyATMOpenPayload(payload)
end)

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applySnapshot(snapshot)
end
