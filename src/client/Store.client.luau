local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)
local JobRemotes = require(ReplicatedStorage.Shared.JobRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local inventoryFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getInventorySnapshotRemote = inventoryFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local inventoryActionRemote = inventoryFolder:WaitForChild(InventoryRemotes.Action)
local inventoryUpdatedRemote = inventoryFolder:WaitForChild(InventoryRemotes.Updated)
local storeOpenedRemote = inventoryFolder:WaitForChild(InventoryRemotes.StoreOpened)
local inventoryNoticeRemote = inventoryFolder:WaitForChild(InventoryRemotes.Notice)

local moneyFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getMoneySnapshotRemote = moneyFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local moneyUpdatedRemote = moneyFolder:WaitForChild(MoneyRemotes.Updated)

local jobFolder = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local getJobSnapshotRemote = jobFolder:WaitForChild(JobRemotes.GetSnapshot)
local jobUpdatedRemote = jobFolder:WaitForChild(JobRemotes.Updated)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "Store"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(680, 540)
root.BackgroundColor3 = Color3.fromRGB(24, 30, 22)
root.BorderSizePixel = 0
root.Parent = screenGui

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 10)
rootCorner.Parent = root

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(12, 10)
title.Size = UDim2.new(1, -120, 0, 28)
title.Text = "Store"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(224, 244, 208)
title.Parent = root

local walletLabel = Instance.new("TextLabel")
walletLabel.BackgroundTransparency = 1
walletLabel.Position = UDim2.fromOffset(12, 40)
walletLabel.Size = UDim2.new(1, -24, 0, 18)
walletLabel.Text = "Wallet: $0"
walletLabel.TextXAlignment = Enum.TextXAlignment.Left
walletLabel.Font = Enum.Font.Gotham
walletLabel.TextSize = 12
walletLabel.TextColor3 = Color3.fromRGB(192, 235, 170)
walletLabel.Parent = root

local levelLabel = Instance.new("TextLabel")
levelLabel.BackgroundTransparency = 1
levelLabel.Position = UDim2.fromOffset(12, 58)
levelLabel.Size = UDim2.new(1, -24, 0, 18)
levelLabel.Text = "Fishing Level: 1"
levelLabel.TextXAlignment = Enum.TextXAlignment.Left
levelLabel.Font = Enum.Font.Gotham
levelLabel.TextSize = 12
levelLabel.TextColor3 = Color3.fromRGB(186, 220, 196)
levelLabel.Parent = root

local hintLabel = Instance.new("TextLabel")
hintLabel.BackgroundTransparency = 1
hintLabel.Position = UDim2.fromOffset(12, 78)
hintLabel.Size = UDim2.new(1, -24, 0, 18)
hintLabel.Text = "Buy rods and sell fish."
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 12
hintLabel.TextColor3 = Color3.fromRGB(166, 195, 164)
hintLabel.Parent = root

local closeButton = Instance.new("TextButton")
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -12, 0, 10)
closeButton.Size = UDim2.fromOffset(88, 30)
closeButton.Text = "Close"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 13
closeButton.TextColor3 = Color3.fromRGB(238, 244, 234)
closeButton.BackgroundColor3 = Color3.fromRGB(74, 98, 68)
closeButton.BorderSizePixel = 0
closeButton.Parent = root

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeButton

local rodsContainer = Instance.new("Frame")
rodsContainer.BackgroundColor3 = Color3.fromRGB(38, 52, 34)
rodsContainer.BorderSizePixel = 0
rodsContainer.Position = UDim2.fromOffset(12, 106)
rodsContainer.Size = UDim2.new(0.5, -18, 1, -142)
rodsContainer.Parent = root

local rodsCorner = Instance.new("UICorner")
rodsCorner.CornerRadius = UDim.new(0, 8)
rodsCorner.Parent = rodsContainer

local rodsTitle = Instance.new("TextLabel")
rodsTitle.BackgroundTransparency = 1
rodsTitle.Position = UDim2.fromOffset(10, 8)
rodsTitle.Size = UDim2.new(1, -20, 0, 20)
rodsTitle.Text = "Fishing Rods"
rodsTitle.TextXAlignment = Enum.TextXAlignment.Left
rodsTitle.Font = Enum.Font.GothamBold
rodsTitle.TextSize = 15
rodsTitle.TextColor3 = Color3.fromRGB(223, 244, 206)
rodsTitle.Parent = rodsContainer

local rodsList = Instance.new("Frame")
rodsList.BackgroundTransparency = 1
rodsList.Position = UDim2.fromOffset(10, 34)
rodsList.Size = UDim2.new(1, -20, 1, -44)
rodsList.Parent = rodsContainer

local rodsLayout = Instance.new("UIListLayout")
rodsLayout.SortOrder = Enum.SortOrder.LayoutOrder
rodsLayout.Padding = UDim.new(0, 6)
rodsLayout.Parent = rodsList

local fishContainer = Instance.new("Frame")
fishContainer.BackgroundColor3 = Color3.fromRGB(26, 46, 50)
fishContainer.BorderSizePixel = 0
fishContainer.Position = UDim2.new(0.5, 6, 0, 106)
fishContainer.Size = UDim2.new(0.5, -18, 1, -142)
fishContainer.Parent = root

local fishCorner = Instance.new("UICorner")
fishCorner.CornerRadius = UDim.new(0, 8)
fishCorner.Parent = fishContainer

local fishTitle = Instance.new("TextLabel")
fishTitle.BackgroundTransparency = 1
fishTitle.Position = UDim2.fromOffset(10, 8)
fishTitle.Size = UDim2.new(1, -20, 0, 20)
fishTitle.Text = "Sell Fish"
fishTitle.TextXAlignment = Enum.TextXAlignment.Left
fishTitle.Font = Enum.Font.GothamBold
fishTitle.TextSize = 15
fishTitle.TextColor3 = Color3.fromRGB(199, 236, 245)
fishTitle.Parent = fishContainer

local fishList = Instance.new("Frame")
fishList.BackgroundTransparency = 1
fishList.Position = UDim2.fromOffset(10, 34)
fishList.Size = UDim2.new(1, -20, 1, -44)
fishList.Parent = fishContainer

local fishLayout = Instance.new("UIListLayout")
fishLayout.SortOrder = Enum.SortOrder.LayoutOrder
fishLayout.Padding = UDim.new(0, 6)
fishLayout.Parent = fishList

local statusLabel = Instance.new("TextLabel")
statusLabel.BackgroundTransparency = 1
statusLabel.Position = UDim2.new(0, 12, 1, -24)
statusLabel.Size = UDim2.new(1, -24, 0, 18)
statusLabel.Text = ""
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.TextColor3 = Color3.fromRGB(206, 226, 200)
statusLabel.Parent = root

local opened = false
local noticeToken = 0
local currentStoreName = ""
local currentStoreType = "ammo"
local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
}
local currentWallet = 0
local currentFishingLevel = 1

local function clearList(container)
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextLabel") or child:IsA("TextButton") then
			child:Destroy()
		end
	end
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

local function updateTopLabels()
	walletLabel.Text = string.format("Wallet: $%d", currentWallet)
	levelLabel.Text = string.format("Fishing Level: %d", currentFishingLevel)
end

local function setStoreModeUi(storeType)
	if storeType == "fishing" then
		levelLabel.Visible = true
		hintLabel.Text = "Buy rods and sell fish."
		rodsContainer.Visible = true
		rodsContainer.Size = UDim2.new(0.5, -18, 1, -142)
		fishContainer.Visible = true
		return
	end

	levelLabel.Visible = false
	if storeType == "hacking" then
		hintLabel.Text = "Buy hacking gear and upgrade your breach kit."
		rodsContainer.Visible = true
		rodsContainer.Size = UDim2.new(0.5, -18, 1, -142)
		fishContainer.Visible = true
	else
		-- ammo: single full-width panel
		hintLabel.Text = "Buy ammo bundles for your weapons."
		rodsContainer.Visible = true
		rodsContainer.Size = UDim2.new(1, -24, 1, -142)
		fishContainer.Visible = false
	end
end

local function getRodRows()
	local rows = {}
	for itemId, rod in pairs(FishingConfig.RodByItemId) do
		local price = InventoryConfig.getItemBaseValue(itemId)
		table.insert(rows, {
			itemId = itemId,
			name = InventoryConfig.getDisplayName(itemId),
			requiredLevel = FishingConfig.getRodRequiredLevel(itemId),
			price = price,
			luck = rod.luck or 1,
			owned = (currentSnapshot.carried[itemId] or 0) > 0,
		})
	end

	table.sort(rows, function(a, b)
		if a.requiredLevel == b.requiredLevel then
			return a.name < b.name
		end
		return a.requiredLevel < b.requiredLevel
	end)

	return rows
end

local function getFishRows()
	local rows = {}
	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 and InventoryConfig.getCategory(itemId) == "fish" then
			local unitValue = InventoryConfig.getItemBaseValue(itemId)
			table.insert(rows, {
				itemId = itemId,
				name = InventoryConfig.getDisplayName(itemId),
				amount = amount,
				unitValue = unitValue,
				totalValue = unitValue * amount,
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

local function getHackingRows()
	local rows = {}
	for itemId, item in pairs(InventoryConfig.Items) do
		if typeof(item) == "table" and item.category == "hacking" then
			local price = InventoryConfig.getItemBaseValue(itemId)
			table.insert(rows, {
				itemId = itemId,
				name = InventoryConfig.getDisplayName(itemId),
				price = price,
				owned = currentSnapshot.carried[itemId] or 0,
			})
		end
	end

	table.sort(rows, function(a, b)
		if a.price == b.price then
			return a.name < b.name
		end
		return a.price < b.price
	end)

	return rows
end

local AMMO_BUNDLE_SIZES = { shotgunammo = 8, pistolammo = 50, rifleammo = 30, smgammo = 30, sniperAmmo = 10, explosiveammo = 3 }

local function getAmmoRows()
	local rows = {}
	-- All available ammo types (revolverammo excluded — revolver uses pistolammo)
	local ammoTypes = {
		"pistolammo", "shotgunammo", "smgammo", "rifleammo",
		"sniperAmmo", "explosiveammo"
	}

	for _, itemId in ipairs(ammoTypes) do
		if InventoryConfig.getCategory(itemId) == "ammo" then
			local price = InventoryConfig.getItemBaseValue(itemId)
			if price and price > 0 then
				local bundle = AMMO_BUNDLE_SIZES[itemId] or 1
				table.insert(rows, {
					itemId = itemId,
					name = InventoryConfig.getDisplayName(itemId),
					price = price,
					bundleSize = bundle,
					owned = (currentSnapshot.carried[itemId] or 0) > 0,
				})
			end
		end
	end

	table.sort(rows, function(a, b)
		return a.name < b.name
	end)

	return rows
end

local function renderRods()
	clearList(rodsList)
	rodsTitle.Text = "Fishing Rods"
	rodsTitle.TextColor3 = Color3.fromRGB(223, 244, 206)

	local rows = getRodRows()
	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 56)
		itemRow.BackgroundColor3 = Color3.fromRGB(56, 76, 50)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = rodsList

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
		itemText.TextColor3 = Color3.fromRGB(235, 247, 223)
		itemText.Text = string.format("%s\nLvl %d | Luck x%.1f | $%d", row.name, row.requiredLevel, row.luck, row.price)
		itemText.Parent = itemRow

		local buyButton = Instance.new("TextButton")
		buyButton.Size = UDim2.fromOffset(88, 28)
		buyButton.Position = UDim2.new(1, -96, 0.5, -14)
		buyButton.BorderSizePixel = 0
		buyButton.Font = Enum.Font.GothamBold
		buyButton.TextSize = 12
		buyButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		buyButton.Parent = itemRow

		local buyCorner = Instance.new("UICorner")
		buyCorner.CornerRadius = UDim.new(0, 6)
		buyCorner.Parent = buyButton

		local locked = currentFishingLevel < row.requiredLevel
		if row.owned then
			buyButton.Text = "Owned"
			buyButton.Active = false
			buyButton.AutoButtonColor = false
			buyButton.BackgroundColor3 = Color3.fromRGB(106, 120, 101)
		elseif locked then
			buyButton.Text = "Locked"
			buyButton.Active = false
			buyButton.AutoButtonColor = false
			buyButton.BackgroundColor3 = Color3.fromRGB(85, 92, 80)
		else
			buyButton.Text = "Buy"
			buyButton.Active = true
			buyButton.AutoButtonColor = true
			buyButton.BackgroundColor3 = Color3.fromRGB(87, 148, 81)
			buyButton.MouseButton1Click:Connect(function()
				inventoryActionRemote:FireServer({ action = "BuyStoreItem", itemId = row.itemId })
			end)
		end
	end
end

local function renderFish()
	clearList(fishList)
	fishTitle.Text = "Sell Fish"
	fishTitle.TextColor3 = Color3.fromRGB(199, 236, 245)

	local rows = getFishRows()
	if #rows == 0 then
		local emptyLabel = Instance.new("TextLabel")
		emptyLabel.BackgroundTransparency = 1
		emptyLabel.Size = UDim2.new(1, 0, 0, 24)
		emptyLabel.Text = "No fish in inventory"
		emptyLabel.TextXAlignment = Enum.TextXAlignment.Left
		emptyLabel.Font = Enum.Font.Gotham
		emptyLabel.TextSize = 13
		emptyLabel.TextColor3 = Color3.fromRGB(152, 188, 198)
		emptyLabel.Parent = fishList
		return
	end

	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 56)
		itemRow.BackgroundColor3 = Color3.fromRGB(42, 70, 76)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = fishList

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
		itemText.TextColor3 = Color3.fromRGB(222, 240, 250)
		itemText.Text = string.format("%s\nx%d | $%d each | Total $%d", row.name, row.amount, row.unitValue, row.totalValue)
		itemText.Parent = itemRow

		local sellButton = Instance.new("TextButton")
		sellButton.Size = UDim2.fromOffset(88, 28)
		sellButton.Position = UDim2.new(1, -96, 0.5, -14)
		sellButton.BackgroundColor3 = Color3.fromRGB(76, 155, 189)
		sellButton.BorderSizePixel = 0
		sellButton.Text = "Sell All"
		sellButton.Font = Enum.Font.GothamBold
		sellButton.TextSize = 12
		sellButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		sellButton.Parent = itemRow

		local sellCorner = Instance.new("UICorner")
		sellCorner.CornerRadius = UDim.new(0, 6)
		sellCorner.Parent = sellButton

		sellButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "SellFish", itemId = row.itemId, amount = row.amount })
		end)
	end
end

local function renderAmmo()
	clearList(rodsList)

	rodsTitle.Text = "Ammunition"
	rodsTitle.TextColor3 = Color3.fromRGB(255, 210, 100)

	local rows = getAmmoRows()
	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 56)
		itemRow.BackgroundColor3 = Color3.fromRGB(56, 76, 50)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = rodsList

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
		itemText.TextColor3 = Color3.fromRGB(235, 247, 223)
		local bundleLabel = row.bundleSize > 1 and string.format(" (x%d)", row.bundleSize) or ""
		itemText.Text = string.format("%s%s | $%d", row.name, bundleLabel, row.price)
		itemText.Parent = itemRow

		local buyButton = Instance.new("TextButton")
		buyButton.Size = UDim2.fromOffset(88, 28)
		buyButton.Position = UDim2.new(1, -96, 0.5, -14)
		buyButton.BorderSizePixel = 0
		buyButton.Font = Enum.Font.GothamBold
		buyButton.TextSize = 12
		buyButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		buyButton.BackgroundColor3 = Color3.fromRGB(87, 148, 81)
		buyButton.Active = true
		buyButton.AutoButtonColor = true
		buyButton.Text = "Buy"
		buyButton.Parent = itemRow

		local buyCorner = Instance.new("UICorner")
		buyCorner.CornerRadius = UDim.new(0, 6)
		buyCorner.Parent = buyButton

		buyButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "BuyStoreItem", itemId = row.itemId })
		end)
	end
end

local function renderHacking()
	clearList(rodsList)
	clearList(fishList)

	rodsTitle.Text = "Hacking Gear"
	fishTitle.Text = "Owned"
	fishTitle.TextColor3 = Color3.fromRGB(199, 236, 245)

	local rows = getHackingRows()
	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 56)
		itemRow.BackgroundColor3 = Color3.fromRGB(46, 66, 78)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = rodsList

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
		itemText.TextColor3 = Color3.fromRGB(229, 241, 248)
		itemText.Text = string.format("%s\n$%d", row.name, row.price)
		itemText.Parent = itemRow

		local buyButton = Instance.new("TextButton")
		buyButton.Size = UDim2.fromOffset(88, 28)
		buyButton.Position = UDim2.new(1, -96, 0.5, -14)
		buyButton.BorderSizePixel = 0
		buyButton.Font = Enum.Font.GothamBold
		buyButton.TextSize = 12
		buyButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		buyButton.BackgroundColor3 = Color3.fromRGB(62, 138, 170)
		buyButton.Active = true
		buyButton.AutoButtonColor = true
		buyButton.Text = "Buy"
		buyButton.Parent = itemRow

		local buyCorner = Instance.new("UICorner")
		buyCorner.CornerRadius = UDim.new(0, 6)
		buyCorner.Parent = buyButton

		buyButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "BuyStoreItem", itemId = row.itemId })
		end)
	end

	for _, row in ipairs(rows) do
		local infoRow = Instance.new("Frame")
		infoRow.Size = UDim2.new(1, 0, 0, 48)
		infoRow.BackgroundColor3 = Color3.fromRGB(33, 53, 59)
		infoRow.BorderSizePixel = 0
		infoRow.Parent = fishList

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = infoRow

		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(8, 6)
		label.Size = UDim2.new(1, -16, 1, -12)
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.Font = Enum.Font.Gotham
		label.TextSize = 12
		label.TextColor3 = Color3.fromRGB(215, 231, 236)
		label.Text = string.format("%s\nOwned: x%d", row.name, row.owned)
		label.Parent = infoRow
	end
end

local function render()
	if not opened then
		return
	end
	updateTopLabels()
	setStoreModeUi(currentStoreType)

	if currentStoreType == "fishing" then
		renderRods()
		renderFish()
	elseif currentStoreType == "hacking" then
		renderHacking()
	else
		renderAmmo()
	end
end

local function applyInventorySnapshot(snapshot)
	if typeof(snapshot) ~= "table" or typeof(snapshot.carried) ~= "table" then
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

local function applyJobSnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.jobs) ~= "table" then
		return
	end
	local fishingJob = snapshot.jobs.fishing
	if typeof(fishingJob) ~= "table" then
		return
	end
	if typeof(fishingJob.level) ~= "number" then
		return
	end
	currentFishingLevel = math.max(1, math.floor(fishingJob.level))
	render()
end

local function closeStoreUi()
	if not opened then
		return
	end
	opened = false
	screenGui.Enabled = false
	setStatus("", 0)
	inventoryActionRemote:FireServer({ action = "CloseStore" })
end

closeButton.MouseButton1Click:Connect(closeStoreUi)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		closeStoreUi()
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

jobUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if not opened then
		return
	end
	applyJobSnapshot(snapshot)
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

storeOpenedRemote.OnClientEvent:Connect(function(payload)
	opened = true
	if typeof(payload) == "table" then
		currentStoreName = tostring(payload.name or "Store")
		currentStoreType = tostring(payload.storeType or "ammo")
	else
		currentStoreName = tostring(payload or "Store")
		currentStoreType = string.find(string.lower(currentStoreName), "fishing") and "fishing" or "ammo"
	end
	title.Text = string.format("Store: %s", currentStoreName)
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

	local okJobs, jobSnapshot = pcall(function()
		return getJobSnapshotRemote:InvokeServer()
	end)
	if okJobs then
		applyJobSnapshot(jobSnapshot)
	end

	render()
end)
