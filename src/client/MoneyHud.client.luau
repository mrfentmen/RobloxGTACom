local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(MoneyRemotes.Updated)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MoneyHud"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(1, 0)
root.Position = UDim2.new(1, -20, 0, 20)
root.Size = UDim2.fromOffset(240, 92)
root.BackgroundColor3 = Color3.fromRGB(18, 26, 20)
root.BackgroundTransparency = 0.2
root.BorderSizePixel = 0
root.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = root

local stroke = Instance.new("UIStroke")
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.Color = Color3.fromRGB(95, 152, 96)
stroke.Thickness = 1
stroke.Transparency = 0.2
stroke.Parent = root

local walletValue = Instance.new("TextLabel")
walletValue.Name = "WalletValue"
walletValue.BackgroundTransparency = 1
walletValue.Position = UDim2.fromOffset(10, 10)
walletValue.Size = UDim2.new(1, -20, 0, 30)
walletValue.Text = "Wallet: $0"
walletValue.TextColor3 = Color3.fromRGB(206, 255, 208)
walletValue.TextXAlignment = Enum.TextXAlignment.Left
walletValue.Font = Enum.Font.GothamBlack
walletValue.TextSize = 22
walletValue.Parent = root

local bankValue = Instance.new("TextLabel")
bankValue.Name = "BankValue"
bankValue.BackgroundTransparency = 1
bankValue.Position = UDim2.fromOffset(10, 46)
bankValue.Size = UDim2.new(1, -20, 0, 30)
bankValue.Text = "Bank: $0"
bankValue.TextColor3 = Color3.fromRGB(194, 229, 196)
bankValue.TextXAlignment = Enum.TextXAlignment.Left
bankValue.Font = Enum.Font.GothamBold
bankValue.TextSize = 20
bankValue.Parent = root

local walletBaseColor = walletValue.TextColor3
local bankBaseColor = bankValue.TextColor3
local gainColor = Color3.fromRGB(118, 255, 132)
local lossColor = Color3.fromRGB(255, 136, 136)
local FLASH_DURATION = 0.45

local lastWalletMoney = nil
local lastBankMoney = nil
local walletFlashToken = 0
local bankFlashToken = 0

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

local function flashWalletDelta(previousValue, currentValue)
	if previousValue == nil or currentValue == previousValue then
		walletValue.TextColor3 = walletBaseColor
		return
	end

	walletFlashToken += 1
	local token = walletFlashToken

	if currentValue > previousValue then
		walletValue.TextColor3 = gainColor
	else
		walletValue.TextColor3 = lossColor
	end

	task.delay(FLASH_DURATION, function()
		if token ~= walletFlashToken then
			return
		end
		walletValue.TextColor3 = walletBaseColor
	end)
end

local function flashBankDelta(previousValue, currentValue)
	if previousValue == nil or currentValue == previousValue then
		bankValue.TextColor3 = bankBaseColor
		return
	end

	bankFlashToken += 1
	local token = bankFlashToken

	if currentValue > previousValue then
		bankValue.TextColor3 = gainColor
	else
		bankValue.TextColor3 = lossColor
	end

	task.delay(FLASH_DURATION, function()
		if token ~= bankFlashToken then
			return
		end
		bankValue.TextColor3 = bankBaseColor
	end)
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end

	local walletMoney = tonumber(snapshot.walletMoney) or 0
	local bankMoney = tonumber(snapshot.bankMoney) or 0

	flashWalletDelta(lastWalletMoney, walletMoney)
	flashBankDelta(lastBankMoney, bankMoney)

	walletValue.Text = "Wallet: $" .. withCommas(walletMoney)
	bankValue.Text = "Bank: $" .. withCommas(bankMoney)

	lastWalletMoney = walletMoney
	lastBankMoney = bankMoney
end

updatedRemote.OnClientEvent:Connect(function(snapshot)
	applySnapshot(snapshot)
end)

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applySnapshot(snapshot)
end
