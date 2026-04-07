local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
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
local vendorOpenedRemote = inventoryFolder:WaitForChild(InventoryRemotes.VendorOpened)
local repairOpenedRemote = inventoryFolder:WaitForChild(InventoryRemotes.RepairOpened)
local inventoryNoticeRemote = inventoryFolder:WaitForChild(InventoryRemotes.Notice)

local moneyFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getMoneySnapshotRemote = moneyFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local moneyUpdatedRemote = moneyFolder:WaitForChild(MoneyRemotes.Updated)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WeaponVendor"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(580, 560)
root.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
root.BorderSizePixel = 0
root.Parent = screenGui

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 10)
rootCorner.Parent = root

local title = Instance.new("TextLabel")
title.Name = "Title"
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(12, 10)
title.Size = UDim2.new(1, -120, 0, 28)
title.Text = "Weapon Vendor"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(232, 240, 255)
title.Parent = root

local walletLabel = Instance.new("TextLabel")
walletLabel.BackgroundTransparency = 1
walletLabel.Position = UDim2.fromOffset(12, 40)
walletLabel.Size = UDim2.new(1, -24, 0, 18)
walletLabel.Text = "Wallet: $0"
walletLabel.TextXAlignment = Enum.TextXAlignment.Left
walletLabel.Font = Enum.Font.Gotham
walletLabel.TextSize = 12
walletLabel.TextColor3 = Color3.fromRGB(168, 211, 168)
walletLabel.Parent = root

local hintLabel = Instance.new("TextLabel")
hintLabel.BackgroundTransparency = 1
hintLabel.Position = UDim2.fromOffset(12, 60)
hintLabel.Size = UDim2.new(1, -24, 0, 18)
hintLabel.Text = "Repair or sell carried weapons."
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 12
hintLabel.TextColor3 = Color3.fromRGB(168, 180, 205)
hintLabel.Parent = root

local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.BackgroundTransparency = 1
tabBar.Position = UDim2.fromOffset(12, 84)
tabBar.Size = UDim2.new(1, -24, 0, 30)
tabBar.Parent = root

local weaponsTabButton = Instance.new("TextButton")
weaponsTabButton.Name = "WeaponsTab"
weaponsTabButton.Size = UDim2.fromOffset(110, 28)
weaponsTabButton.Position = UDim2.fromOffset(0, 0)
weaponsTabButton.BorderSizePixel = 0
weaponsTabButton.Text = "Weapons"
weaponsTabButton.Font = Enum.Font.GothamBold
weaponsTabButton.TextSize = 12
weaponsTabButton.TextColor3 = Color3.fromRGB(235, 241, 253)
weaponsTabButton.Parent = tabBar

local weaponsTabCorner = Instance.new("UICorner")
weaponsTabCorner.CornerRadius = UDim.new(0, 6)
weaponsTabCorner.Parent = weaponsTabButton

local cratesTabButton = Instance.new("TextButton")
cratesTabButton.Name = "CratesTab"
cratesTabButton.Size = UDim2.fromOffset(132, 28)
cratesTabButton.Position = UDim2.fromOffset(118, 0)
cratesTabButton.BorderSizePixel = 0
cratesTabButton.Text = "Weapon Crates"
cratesTabButton.Font = Enum.Font.GothamBold
cratesTabButton.TextSize = 12
cratesTabButton.TextColor3 = Color3.fromRGB(235, 241, 253)
cratesTabButton.Parent = tabBar

local cratesTabCorner = Instance.new("UICorner")
cratesTabCorner.CornerRadius = UDim.new(0, 6)
cratesTabCorner.Parent = cratesTabButton

local caseContainer = Instance.new("Frame")
caseContainer.Name = "CaseContainer"
caseContainer.BackgroundColor3 = Color3.fromRGB(28, 36, 49)
caseContainer.BorderSizePixel = 0
caseContainer.Position = UDim2.fromOffset(12, 122)
caseContainer.Size = UDim2.new(1, -24, 1, -158)
caseContainer.Parent = root

local caseCorner = Instance.new("UICorner")
caseCorner.CornerRadius = UDim.new(0, 8)
caseCorner.Parent = caseContainer

local caseTitle = Instance.new("TextLabel")
caseTitle.BackgroundTransparency = 1
caseTitle.Position = UDim2.fromOffset(10, 8)
caseTitle.Size = UDim2.new(1, -20, 0, 20)
caseTitle.Text = "Weapon Crates"
caseTitle.TextXAlignment = Enum.TextXAlignment.Left
caseTitle.Font = Enum.Font.GothamBold
caseTitle.TextSize = 15
caseTitle.TextColor3 = Color3.fromRGB(226, 235, 252)
caseTitle.Parent = caseContainer

local caseHint = Instance.new("TextLabel")
caseHint.BackgroundTransparency = 1
caseHint.Position = UDim2.fromOffset(10, 28)
caseHint.Size = UDim2.new(1, -20, 0, 16)
caseHint.Text = "Buy crates and instantly roll one weapon reward."
caseHint.TextXAlignment = Enum.TextXAlignment.Left
caseHint.Font = Enum.Font.Gotham
caseHint.TextSize = 11
caseHint.TextColor3 = Color3.fromRGB(163, 178, 204)
caseHint.Parent = caseContainer

local caseList = Instance.new("Frame")
caseList.Name = "CaseList"
caseList.BackgroundTransparency = 1
caseList.Position = UDim2.fromOffset(10, 52)
caseList.Size = UDim2.new(1, -20, 1, -62)
caseList.Parent = caseContainer

local caseLayout = Instance.new("UIListLayout")
caseLayout.SortOrder = Enum.SortOrder.LayoutOrder
caseLayout.Padding = UDim.new(0, 6)
caseLayout.Parent = caseList

local closeButton = Instance.new("TextButton")
closeButton.Name = "CloseButton"
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -12, 0, 10)
closeButton.Size = UDim2.fromOffset(88, 30)
closeButton.Text = "Close"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 13
closeButton.TextColor3 = Color3.fromRGB(237, 241, 255)
closeButton.BackgroundColor3 = Color3.fromRGB(57, 68, 90)
closeButton.BorderSizePixel = 0
closeButton.Parent = root

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeButton

local listContainer = Instance.new("Frame")
listContainer.Name = "ListContainer"
listContainer.BackgroundColor3 = Color3.fromRGB(30, 38, 52)
listContainer.BorderSizePixel = 0
listContainer.Position = UDim2.fromOffset(12, 122)
listContainer.Size = UDim2.new(1, -24, 1, -158)
listContainer.Parent = root

local listCorner = Instance.new("UICorner")
listCorner.CornerRadius = UDim.new(0, 8)
listCorner.Parent = listContainer

local list = Instance.new("Frame")
list.Name = "List"
list.BackgroundTransparency = 1
list.Position = UDim2.fromOffset(10, 34)
list.Size = UDim2.new(1, -20, 1, -44)
list.Parent = listContainer

local listTitle = Instance.new("TextLabel")
listTitle.BackgroundTransparency = 1
listTitle.Position = UDim2.fromOffset(10, 8)
listTitle.Size = UDim2.new(1, -20, 0, 20)
listTitle.Text = "Carried Weapons"
listTitle.TextXAlignment = Enum.TextXAlignment.Left
listTitle.Font = Enum.Font.GothamBold
listTitle.TextSize = 15
listTitle.TextColor3 = Color3.fromRGB(226, 235, 252)
listTitle.Parent = listContainer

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
statusLabel.TextColor3 = Color3.fromRGB(174, 196, 235)
statusLabel.Parent = root

local opened = false
local openMode = "vendor"
local noticeToken = 0
local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
}

local currentWallet = 0

local DEFAULT_STATUS_COLOR = Color3.fromRGB(174, 196, 235)
local WARNING_STATUS_COLOR = Color3.fromRGB(231, 199, 113)

local CASE_RARITY_COLORS = {
	Common = Color3.fromRGB(169, 186, 207),
	Rare = Color3.fromRGB(117, 165, 255),
	Legendary = Color3.fromRGB(255, 196, 91),
}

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

local function setStatus(message, color, duration)
	noticeToken += 1
	local token = noticeToken
	statusLabel.Text = tostring(message or "")
	statusLabel.TextColor3 = color or DEFAULT_STATUS_COLOR

	if duration and duration > 0 and statusLabel.Text ~= "" then
		task.delay(duration, function()
			if token ~= noticeToken then
				return
			end
			statusLabel.Text = ""
			statusLabel.TextColor3 = DEFAULT_STATUS_COLOR
		end)
	end
end

local function getCaseRows()
	local rows = {}
	for _, caseId in ipairs(InventoryConfig.getWeaponCaseIds()) do
		table.insert(rows, {
			caseId = caseId,
			name = InventoryConfig.getWeaponCaseDisplayName(caseId),
			rarity = InventoryConfig.getWeaponCaseRarity(caseId),
			walletPrice = InventoryConfig.getWeaponCaseWalletPrice(caseId),
			developerProductId = InventoryConfig.getWeaponCaseDeveloperProductId(caseId),
		})
	end
	return rows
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
			local repairCost = InventoryConfig.getWeaponRepairCost(itemId)

			table.insert(rows, {
				itemId = itemId,
				name = InventoryConfig.getDisplayName(itemId),
				durability = durability,
				maxDurability = maxDurability,
				value = value,
				repairCost = repairCost,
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

	local isRepairMode = openMode == "repair"
	local isVendorMode = openMode == "vendor"
	weaponsTabButton.Visible = false
	cratesTabButton.Visible = false

	local showingWeaponsTab = isRepairMode
	listContainer.Visible = showingWeaponsTab
	caseContainer.Visible = isVendorMode
	hintLabel.Text = isRepairMode and "Repair or pawn carried weapons."
		or "Buy weapon crates and roll rewards."

	updateWalletLabel()
	clearList(caseList)
	clearList(list)

	for _, row in ipairs(getCaseRows()) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 42)
		itemRow.BackgroundColor3 = Color3.fromRGB(45, 56, 74)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = caseList

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = itemRow

		local itemText = Instance.new("TextLabel")
		itemText.BackgroundTransparency = 1
		itemText.Position = UDim2.fromOffset(8, 0)
		itemText.Size = UDim2.new(1, -204, 1, 0)
		itemText.TextXAlignment = Enum.TextXAlignment.Left
		itemText.Font = Enum.Font.Gotham
		itemText.TextSize = 12
		itemText.TextColor3 = CASE_RARITY_COLORS[row.rarity] or Color3.fromRGB(235, 240, 252)
		itemText.Text = string.format("%s  |  %s  |  $%d", row.name, row.rarity, row.walletPrice)
		itemText.Parent = itemRow

		local walletButton = Instance.new("TextButton")
		walletButton.Size = UDim2.fromOffset(92, 28)
		walletButton.Position = UDim2.new(1, -188, 0.5, -14)
		walletButton.BackgroundColor3 = Color3.fromRGB(61, 141, 96)
		walletButton.BorderSizePixel = 0
		walletButton.Text = string.format("Buy $%d", row.walletPrice)
		walletButton.Font = Enum.Font.GothamBold
		walletButton.TextSize = 12
		walletButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		walletButton.Parent = itemRow

		local walletCorner = Instance.new("UICorner")
		walletCorner.CornerRadius = UDim.new(0, 6)
		walletCorner.Parent = walletButton

		local robuxButton = Instance.new("TextButton")
		robuxButton.Size = UDim2.fromOffset(82, 28)
		robuxButton.Position = UDim2.new(1, -88, 0.5, -14)
		robuxButton.BorderSizePixel = 0
		robuxButton.Font = Enum.Font.GothamBold
		robuxButton.TextSize = 12
		robuxButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		robuxButton.Parent = itemRow

		local robuxCorner = Instance.new("UICorner")
		robuxCorner.CornerRadius = UDim.new(0, 6)
		robuxCorner.Parent = robuxButton

		walletButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "BuyWeaponCase", caseId = row.caseId })
		end)

		if row.developerProductId then
			robuxButton.BackgroundColor3 = Color3.fromRGB(78, 114, 191)
			robuxButton.Text = "Robux"
			robuxButton.MouseButton1Click:Connect(function()
				MarketplaceService:PromptProductPurchase(localPlayer, row.developerProductId)
			end)
		else
			robuxButton.BackgroundColor3 = Color3.fromRGB(81, 88, 103)
			robuxButton.Text = "Soon"
			robuxButton.AutoButtonColor = false
			robuxButton.MouseButton1Click:Connect(function()
				setStatus(string.format("%s Robux product is not configured yet.", row.name), WARNING_STATUS_COLOR, 2.8)
			end)
		end
	end

	local rows = getWeaponRows()
	if #rows == 0 then
		local emptyLabel = Instance.new("TextLabel")
		emptyLabel.BackgroundTransparency = 1
		emptyLabel.Size = UDim2.new(1, 0, 0, 24)
		emptyLabel.Text = "No carried weapons"
		emptyLabel.TextXAlignment = Enum.TextXAlignment.Left
		emptyLabel.Font = Enum.Font.Gotham
		emptyLabel.TextSize = 13
		emptyLabel.TextColor3 = Color3.fromRGB(153, 165, 186)
		emptyLabel.Parent = list
		return
	end

	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 52)
		itemRow.BackgroundColor3 = Color3.fromRGB(45, 56, 74)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = list

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = itemRow

		local itemText = Instance.new("TextLabel")
		itemText.BackgroundTransparency = 1
		itemText.Position = UDim2.fromOffset(8, 6)
		itemText.Size = UDim2.new(1, -200, 1, -12)
		itemText.TextXAlignment = Enum.TextXAlignment.Left
		itemText.TextYAlignment = Enum.TextYAlignment.Top
		itemText.Font = Enum.Font.Gotham
		itemText.TextSize = 12
		itemText.TextColor3 = Color3.fromRGB(235, 240, 252)
		itemText.Text = string.format("%s\nDurability %d/%d | Pawn $%d | Repair $%d", row.name, row.durability, row.maxDurability, row.value, row.repairCost)
		itemText.Parent = itemRow

		local repairButton = Instance.new("TextButton")
		repairButton.Size = UDim2.fromOffset(70, 28)
		repairButton.Position = UDim2.new(1, -146, 0.5, -14)
		repairButton.BackgroundColor3 = Color3.fromRGB(61, 141, 96)
		repairButton.BorderSizePixel = 0
		repairButton.Text = "Repair"
		repairButton.Font = Enum.Font.GothamBold
		repairButton.TextSize = 12
		repairButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		repairButton.Parent = itemRow

		local repairCorner = Instance.new("UICorner")
		repairCorner.CornerRadius = UDim.new(0, 6)
		repairCorner.Parent = repairButton

		local sellButton = Instance.new("TextButton")
		sellButton.Size = UDim2.fromOffset(62, 28)
		sellButton.Position = UDim2.new(1, -70, 0.5, -14)
		sellButton.BackgroundColor3 = Color3.fromRGB(154, 98, 67)
		sellButton.BorderSizePixel = 0
		sellButton.Text = "Pawn"
		sellButton.Font = Enum.Font.GothamBold
		sellButton.TextSize = 12
		sellButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		sellButton.Parent = itemRow

		local sellCorner = Instance.new("UICorner")
		sellCorner.CornerRadius = UDim.new(0, 6)
		sellCorner.Parent = sellButton

		repairButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "RepairWeapon", itemId = row.itemId })
		end)

		sellButton.MouseButton1Click:Connect(function()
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

local function closeVendorUi()
	if not opened then
		return
	end
	opened = false
	screenGui.Enabled = false
	setStatus("", DEFAULT_STATUS_COLOR)
	if openMode == "repair" then
		inventoryActionRemote:FireServer({ action = "CloseRepair" })
	else
		inventoryActionRemote:FireServer({ action = "CloseVendor" })
	end
end

closeButton.MouseButton1Click:Connect(closeVendorUi)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		closeVendorUi()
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
	setStatus(message, DEFAULT_STATUS_COLOR, 2.8)
end)

vendorOpenedRemote.OnClientEvent:Connect(function(vendorName)
	opened = true
	openMode = "vendor"
	title.Text = string.format("Weapon Vendor: %s", tostring(vendorName or "Vendor"))
	screenGui.Enabled = true
	setStatus("", DEFAULT_STATUS_COLOR)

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

repairOpenedRemote.OnClientEvent:Connect(function(repairName)
	opened = true
	openMode = "repair"
	title.Text = string.format("Repair Table: %s", tostring(repairName or "Repair Table"))
	screenGui.Enabled = true
	setStatus("", DEFAULT_STATUS_COLOR)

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
