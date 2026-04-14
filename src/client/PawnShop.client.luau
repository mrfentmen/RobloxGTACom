local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local inventoryFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getInventorySnapshotRemote = inventoryFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local inventoryActionRemote = inventoryFolder:WaitForChild(InventoryRemotes.Action)
local inventoryUpdatedRemote = inventoryFolder:WaitForChild(InventoryRemotes.Updated)
local pawnOpenedRemote = inventoryFolder:WaitForChild(InventoryRemotes.PawnOpened)
local inventoryNoticeRemote = inventoryFolder:WaitForChild(InventoryRemotes.Notice)

local moneyFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getMoneySnapshotRemote = moneyFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local moneyUpdatedRemote = moneyFolder:WaitForChild(MoneyRemotes.Updated)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "PawnShop"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(560, 500)
root.BackgroundColor3 = Color3.fromRGB(28, 23, 19)
root.BorderSizePixel = 0
root.Parent = screenGui

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 10)
rootCorner.Parent = root

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(12, 10)
title.Size = UDim2.new(1, -120, 0, 28)
title.Text = "Pawn Shop"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(247, 232, 203)
title.Parent = root

local walletLabel = Instance.new("TextLabel")
walletLabel.BackgroundTransparency = 1
walletLabel.Position = UDim2.fromOffset(12, 40)
walletLabel.Size = UDim2.new(1, -24, 0, 18)
walletLabel.Text = "Wallet: $0"
walletLabel.TextXAlignment = Enum.TextXAlignment.Left
walletLabel.Font = Enum.Font.Gotham
walletLabel.TextSize = 12
walletLabel.TextColor3 = Color3.fromRGB(196, 226, 170)
walletLabel.Parent = root

local hintLabel = Instance.new("TextLabel")
hintLabel.BackgroundTransparency = 1
hintLabel.Position = UDim2.fromOffset(12, 60)
hintLabel.Size = UDim2.new(1, -24, 0, 18)
hintLabel.Text = "Buy lockpicks and pawn carried weapons for cash."
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 12
hintLabel.TextColor3 = Color3.fromRGB(206, 182, 150)
hintLabel.Parent = root

local shopRow = Instance.new("Frame")
shopRow.BackgroundColor3 = Color3.fromRGB(52, 40, 31)
shopRow.BorderSizePixel = 0
shopRow.Position = UDim2.fromOffset(12, 88)
shopRow.Size = UDim2.new(1, -24, 0, 36)
shopRow.Parent = root

local shopRowCorner = Instance.new("UICorner")
shopRowCorner.CornerRadius = UDim.new(0, 6)
shopRowCorner.Parent = shopRow

local lockpickLabel = Instance.new("TextLabel")
lockpickLabel.BackgroundTransparency = 1
lockpickLabel.Position = UDim2.fromOffset(10, 0)
lockpickLabel.Size = UDim2.new(1, -110, 1, 0)
lockpickLabel.Text = string.format("%s | $%d", InventoryConfig.getDisplayName("lockpick"), InventoryConfig.getItemBaseValue("lockpick"))
lockpickLabel.TextXAlignment = Enum.TextXAlignment.Left
lockpickLabel.Font = Enum.Font.Gotham
lockpickLabel.TextSize = 12
lockpickLabel.TextColor3 = Color3.fromRGB(244, 228, 204)
lockpickLabel.Parent = shopRow

local buyLockpickButton = Instance.new("TextButton")
buyLockpickButton.Size = UDim2.fromOffset(88, 24)
buyLockpickButton.Position = UDim2.new(1, -96, 0.5, -12)
buyLockpickButton.BackgroundColor3 = Color3.fromRGB(154, 126, 67)
buyLockpickButton.BorderSizePixel = 0
buyLockpickButton.Text = "Buy"
buyLockpickButton.Font = Enum.Font.GothamBold
buyLockpickButton.TextSize = 12
buyLockpickButton.TextColor3 = Color3.fromRGB(245, 250, 255)
buyLockpickButton.Parent = shopRow

local buyLockpickCorner = Instance.new("UICorner")
buyLockpickCorner.CornerRadius = UDim.new(0, 6)
buyLockpickCorner.Parent = buyLockpickButton

local closeButton = Instance.new("TextButton")
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -12, 0, 10)
closeButton.Size = UDim2.fromOffset(88, 30)
closeButton.Text = "Close"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 13
closeButton.TextColor3 = Color3.fromRGB(244, 238, 230)
closeButton.BackgroundColor3 = Color3.fromRGB(97, 70, 56)
closeButton.BorderSizePixel = 0
closeButton.Parent = root

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeButton

local listContainer = Instance.new("Frame")
listContainer.BackgroundColor3 = Color3.fromRGB(45, 34, 28)
listContainer.BorderSizePixel = 0
listContainer.Position = UDim2.fromOffset(12, 132)
listContainer.Size = UDim2.new(1, -24, 1, -168)
listContainer.Parent = root

local listCorner = Instance.new("UICorner")
listCorner.CornerRadius = UDim.new(0, 8)
listCorner.Parent = listContainer

local listTitle = Instance.new("TextLabel")
listTitle.BackgroundTransparency = 1
listTitle.Position = UDim2.fromOffset(10, 8)
listTitle.Size = UDim2.new(1, -20, 0, 20)
listTitle.Text = "Carried Weapons"
listTitle.TextXAlignment = Enum.TextXAlignment.Left
listTitle.Font = Enum.Font.GothamBold
listTitle.TextSize = 15
listTitle.TextColor3 = Color3.fromRGB(245, 228, 201)
listTitle.Parent = listContainer

local list = Instance.new("Frame")
list.BackgroundTransparency = 1
list.Position = UDim2.fromOffset(10, 34)
list.Size = UDim2.new(1, -20, 1, -44)
list.Parent = listContainer

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 6)
listLayout.Parent = list

local statusLabel = Instance.new("TextLabel")
statusLabel.BackgroundTransparency = 1
statusLabel.Position = UDim2.new(0, 12, 1, -24)
statusLabel.Size = UDim2.new(1, -24, 0, 18)
statusLabel.Text = ""
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.TextColor3 = Color3.fromRGB(223, 194, 159)
statusLabel.Parent = root

local opened = false
local noticeToken = 0
local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
}
local currentWallet = 0

local function clearList(container)
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextLabel") or child:IsA("TextButton") then
			child:Destroy()
		end
	end
end

local function updateWalletLabel()
	walletLabel.Text = string.format("Wallet: $%d", currentWallet)
end

local function setStatus(message, duration)
	noticeToken += 1
	local token = noticeToken
	statusLabel.Text = tostring(message or "")

	if duration and duration > 0 and statusLabel.Text ~= "" then
		task.delay(duration, function()
			if token ~= noticeToken then
				return
			end
			statusLabel.Text = ""
		end)
	end
end

local function getWeaponRows()
	local rows = {}
	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 and InventoryConfig.isWeaponItem(itemId) then
			local meta = currentSnapshot.weaponMeta and currentSnapshot.weaponMeta[itemId] or nil
			local maxDurability = meta and meta.maxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
			local durability = meta and meta.durability or maxDurability
			durability = math.clamp(math.floor(durability), 0, maxDurability)
			local value = InventoryConfig.getWeaponValueForDurability(itemId, durability, maxDurability)

			table.insert(rows, {
				itemId = itemId,
				name = InventoryConfig.getDisplayName(itemId),
				durability = durability,
				maxDurability = maxDurability,
				value = value,
			})
		end
	end

	table.sort(rows, function(a, b)
		if a.name == b.name then
			return a.itemId < b.itemId
		end
		return a.name < b.name
	end)

	return rows
end

local function render()
	if not opened then
		return
	end

	updateWalletLabel()
	clearList(list)

	local rows = getWeaponRows()
	if #rows == 0 then
		local emptyLabel = Instance.new("TextLabel")
		emptyLabel.BackgroundTransparency = 1
		emptyLabel.Size = UDim2.new(1, 0, 0, 24)
		emptyLabel.Text = "No carried weapons"
		emptyLabel.TextXAlignment = Enum.TextXAlignment.Left
		emptyLabel.Font = Enum.Font.Gotham
		emptyLabel.TextSize = 13
		emptyLabel.TextColor3 = Color3.fromRGB(171, 148, 122)
		emptyLabel.Parent = list
		return
	end

	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 52)
		itemRow.BackgroundColor3 = Color3.fromRGB(64, 48, 38)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = list

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = itemRow

		local itemText = Instance.new("TextLabel")
		itemText.BackgroundTransparency = 1
		itemText.Position = UDim2.fromOffset(8, 6)
		itemText.Size = UDim2.new(1, -116, 1, -12)
		itemText.TextXAlignment = Enum.TextXAlignment.Left
		itemText.TextYAlignment = Enum.TextYAlignment.Top
		itemText.Font = Enum.Font.Gotham
		itemText.TextSize = 12
		itemText.TextColor3 = Color3.fromRGB(244, 228, 204)
		itemText.Text = string.format("%s\nDurability %d/%d | Pawn $%d", row.name, row.durability, row.maxDurability, row.value)
		itemText.Parent = itemRow

		local pawnButton = Instance.new("TextButton")
		pawnButton.Size = UDim2.fromOffset(88, 28)
		pawnButton.Position = UDim2.new(1, -96, 0.5, -14)
		pawnButton.BackgroundColor3 = Color3.fromRGB(154, 98, 67)
		pawnButton.BorderSizePixel = 0
		pawnButton.Text = "Pawn"
		pawnButton.Font = Enum.Font.GothamBold
		pawnButton.TextSize = 12
		pawnButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		pawnButton.Parent = itemRow

		local pawnCorner = Instance.new("UICorner")
		pawnCorner.CornerRadius = UDim.new(0, 6)
		pawnCorner.Parent = pawnButton

		pawnButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "SellWeapon", itemId = row.itemId })
		end)
	end
end

local function applyInventorySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.carried) ~= "table" then
		return
	end

	currentSnapshot = {
		carried = snapshot.carried,
		safe = typeof(snapshot.safe) == "table" and snapshot.safe or {},
		weaponMeta = typeof(snapshot.weaponMeta) == "table" and snapshot.weaponMeta or {},
	}
	render()
end

local function applyMoneySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.walletMoney) ~= "number" then
		return
	end
	currentWallet = math.max(0, math.floor(snapshot.walletMoney))
	render()
end

local function closePawnUi()
	if not opened then
		return
	end
	opened = false
	screenGui.Enabled = false
	setStatus("", 0)
	inventoryActionRemote:FireServer({ action = "ClosePawn" })
end

closeButton.MouseButton1Click:Connect(closePawnUi)
buyLockpickButton.MouseButton1Click:Connect(function()
	inventoryActionRemote:FireServer({ action = "BuyPawnItem", itemId = "lockpick" })
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		closePawnUi()
	end
end)

inventoryUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if not opened then
		return
	end
	applyInventorySnapshot(snapshot)
end)

moneyUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if not opened then
		return
	end
	applyMoneySnapshot(snapshot)
end)

inventoryNoticeRemote.OnClientEvent:Connect(function(message)
	if not opened then
		return
	end
	if typeof(message) ~= "string" then
		return
	end
	setStatus(message, 2.8)
end)

pawnOpenedRemote.OnClientEvent:Connect(function(pawnName)
	opened = true
	title.Text = string.format("Pawn Shop: %s", tostring(pawnName or "Pawn Shop"))
	screenGui.Enabled = true
	setStatus("", 0)

	local okInventory, inventorySnapshot = pcall(function()
		return getInventorySnapshotRemote:InvokeServer()
	end)
	if okInventory then
		applyInventorySnapshot(inventorySnapshot)
	end

	local okMoney, moneySnapshot = pcall(function()
		return getMoneySnapshotRemote:InvokeServer()
	end)
	if okMoney then
		applyMoneySnapshot(moneySnapshot)
	end

	render()
end)
