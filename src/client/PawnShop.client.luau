local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)
local SoundManager = require(ReplicatedStorage.Shared.SoundManager)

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

local refs = {
	gui = nil,
	frame = nil,
	title = nil,
	walletLabel = nil,
	hintLabel = nil,
	lockpickLabel = nil,
	lockpickCostLabel = nil,
	buyLockpickButton = nil,
	closeButton = nil,
	backButton = nil,
	itemsPage = nil,
	itemsList = nil,
	itemTemplate = nil,
	itemFocus = nil,
	focusSellButton = nil,
	statusLabel = nil,
	data1 = nil,
	data2 = nil,
	data3 = nil,
}

local WEAPON_STAT_HINTS = {
	knife = { damage = 20, range = 7 },
	sword = { damage = 32, range = 9 },
	bat = { damage = 20, range = 8 },
	hammer = { damage = 20, range = 8 },
	pipe = { damage = 20, range = 8 },
	sandal = { damage = 12, range = 6.5 },
	pistol = { damage = 18, range = 240 },
	glock = { damage = 18, range = 240 },
	deserteagle = { damage = 40, range = 240 },
	revolver = { damage = 35, range = 240 },
	m1911 = { damage = 25, range = 240 },
	silencedpistol = { damage = 20, range = 220 },
	uzi = { damage = 12, range = 200 },
	mp5 = { damage = 15, range = 220 },
	tec9 = { damage = 14, range = 210 },
	pump = { damage = 50, range = 90 },
	tactical = { damage = 35, range = 90 },
	doublebarrel = { damage = 50, range = 85 },
	m4a1 = { damage = 18, range = 300 },
	ak47 = { damage = 20, range = 310 },
	scarl = { damage = 25, range = 320 },
	sniper = { damage = 90, range = 800 },
	grenade = { damage = 100, range = 22 },
	molotov = { damage = 10, range = 20 },
	brick = { damage = 30, range = 15 },
	rpg = { damage = 100, range = 25 },
}

local opened = false
local pawnGuiWired = false
local noticeToken = 0
local currentWallet = 0
local selectedItemId = nil
local selectedItemAmount = 0
local generatedBackButton = nil

local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
	itemImages = {},
}

local function playGuiPressSound(actionPath)
	SoundManager.play(actionPath or "ui.buttonPress")
end

local function isTextGuiObject(instance)
	return instance and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox"))
end

local function normalizeItemId(raw)
	if typeof(raw) ~= "string" then
		return nil
	end

	raw = string.match(raw, "^%s*(.-)%s*$")
	if raw == "" then
		return nil
	end

	if InventoryConfig.isValidItem(raw) then
		return raw
	end

	local folded = string.lower(raw):gsub("%s+", "")
	if InventoryConfig.isValidItem(folded) then
		return folded
	end

	return nil
end

local function inferItemIdFromTool(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	local resolved = normalizeItemId(tool:GetAttribute("ItemId"))
	if resolved then
		return resolved
	end

	resolved = normalizeItemId(tool:GetAttribute("InventoryItemId"))
	if resolved then
		return resolved
	end

	return normalizeItemId(tool.Name)
end

local function toTitleCase(raw)
	if typeof(raw) ~= "string" or raw == "" then
		return "Misc"
	end
	return string.upper(string.sub(raw, 1, 1)) .. string.sub(raw, 2)
end

local function findAnyDescendantByNames(root, names)
	if not root then
		return nil
	end

	for _, name in ipairs(names) do
		local direct = root:FindFirstChild(name)
		if direct then
			return direct
		end
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		for _, name in ipairs(names) do
			if descendant.Name == name then
				return descendant
			end
		end
	end

	return nil
end

local function findNamedTextObject(root, names)
	local found = findAnyDescendantByNames(root, names)
	if isTextGuiObject(found) then
		return found
	end

	if not root then
		return nil
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if isTextGuiObject(descendant) then
			for _, name in ipairs(names) do
				if descendant.Name == name then
					return descendant
				end
			end
		end
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("TextLabel") then
			return descendant
		end
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("TextButton") or descendant:IsA("TextBox") then
			return descendant
		end
	end

	return nil
end

local function findFirstImageGuiObject(root)
	if not root then
		return nil
	end

	if root:IsA("ImageLabel") or root:IsA("ImageButton") then
		return root
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("ImageLabel") or descendant:IsA("ImageButton") then
			return descendant
		end
	end

	return nil
end

local function findPageContainer(root, pageName)
	if not root then
		return nil
	end

	for _, child in ipairs(root:GetChildren()) do
		if child.Name == pageName and child:IsA("GuiObject") and not child:IsA("GuiButton") and child:FindFirstChild("ScrollingFrame") then
			return child
		end
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == pageName and descendant:IsA("GuiObject") and not descendant:IsA("GuiButton") then
			local scrolling = descendant:FindFirstChild("ScrollingFrame")
			if scrolling and scrolling:IsA("GuiObject") then
				return descendant
			end
		end
	end

	return nil
end

local function setGuiVisible(instance, visible)
	if not instance then
		return
	end
	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
	elseif instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function getPawnRoot()
	return refs.frame or refs.gui
end

local function ensureBackButton()
	if refs.backButton and refs.backButton.Parent then
		return refs.backButton
	end

	local root = getPawnRoot()
	if not root or not root:IsA("GuiObject") then
		return nil
	end

	if generatedBackButton and generatedBackButton.Parent then
		refs.backButton = generatedBackButton
		return refs.backButton
	end

	local backButton = Instance.new("TextButton")
	backButton.Name = "BackButton"
	backButton.Size = UDim2.fromOffset(84, 32)
	backButton.Position = UDim2.new(0, 14, 0, 14)
	backButton.BackgroundColor3 = Color3.fromRGB(78, 58, 45)
	backButton.BorderSizePixel = 0
	backButton.Text = "Back"
	backButton.Font = Enum.Font.GothamBold
	backButton.TextSize = 13
	backButton.TextColor3 = Color3.fromRGB(245, 232, 214)
	backButton.Visible = false

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = backButton

	backButton.Parent = root
	generatedBackButton = backButton
	refs.backButton = backButton
	return backButton
end

local function clearList(container)
	if not container then
		return
	end
	for _, child in ipairs(container:GetChildren()) do
		if child == refs.itemTemplate then
			continue
		end
		if child:IsA("UIListLayout") or child:IsA("UIPadding") or child:IsA("UIGridLayout") then
			continue
		end
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function updateWalletLabel()
	if refs.walletLabel then
		refs.walletLabel.Text = string.format("Wallet: $%d", currentWallet)
	end
end

local function setStatus(message, duration)
	noticeToken += 1
	local token = noticeToken
	if refs.statusLabel then
		refs.statusLabel.Text = tostring(message or "")
	end

	if duration and duration > 0 and refs.statusLabel and refs.statusLabel.Text ~= "" then
		task.delay(duration, function()
			if token ~= noticeToken then
				return
			end
			if refs.statusLabel then
				refs.statusLabel.Text = ""
			end
		end)
	end
end

local function getSnapshotMetaForItem(itemId)
	local weaponMeta = currentSnapshot.weaponMeta
	if typeof(weaponMeta) ~= "table" then
		return nil
	end

	if typeof(weaponMeta[itemId]) == "table" then
		return weaponMeta[itemId]
	end

	local normalizedItemId = normalizeItemId(itemId)
	if not normalizedItemId then
		return nil
	end

	for key, meta in pairs(weaponMeta) do
		if typeof(key) == "string" and typeof(meta) == "table" and normalizeItemId(key) == normalizedItemId then
			return meta
		end
	end

	return nil
end

local function getLiveToolDurability(itemId)
	for _, container in ipairs({ localPlayer:FindFirstChildOfClass("Backpack"), localPlayer.Character }) do
		if not container then
			continue
		end
		for _, tool in ipairs(container:GetChildren()) do
			if tool:IsA("Tool") and inferItemIdFromTool(tool) == itemId then
				local durability = tool:GetAttribute("Durability")
				local maxDurability = tool:GetAttribute("MaxDurability")
				if typeof(durability) == "number" and typeof(maxDurability) == "number" and maxDurability > 0 then
					local maxDur = math.max(1, math.floor(maxDurability))
					return {
						durability = math.clamp(math.floor(durability), 0, maxDur),
						maxDurability = maxDur,
					}
				end
			end
		end
	end
	return nil
end

local function getDurabilityRatio(itemId)
	local meta = getLiveToolDurability(itemId)
	if typeof(meta) ~= "table" then
		meta = getSnapshotMetaForItem(itemId)
	end
	if typeof(meta) ~= "table" then
		local maxDurability = math.max(1, InventoryConfig.getWeaponMaxDurability(itemId))
		return 1, maxDurability, maxDurability
	end

	local maxDurability = typeof(meta.maxDurability) == "number" and meta.maxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
	maxDurability = math.max(1, math.floor(maxDurability))

	local durability = typeof(meta.durability) == "number" and meta.durability or maxDurability
	durability = math.clamp(math.floor(durability), 0, maxDurability)

	return durability / maxDurability, durability, maxDurability
end

local function getPawnItemImage(itemId)
	local normalizedTarget = normalizeItemId(itemId)
	if not normalizedTarget then
		return ""
	end

	if typeof(currentSnapshot.itemImages) == "table" then
		local snapshotImage = currentSnapshot.itemImages[itemId]
		if typeof(snapshotImage) == "string" and snapshotImage ~= "" then
			return snapshotImage
		end
	end

	for _, container in ipairs({ localPlayer:FindFirstChildOfClass("Backpack"), localPlayer.Character }) do
		if not container then
			continue
		end
		for _, tool in ipairs(container:GetChildren()) do
			if tool:IsA("Tool") and inferItemIdFromTool(tool) == normalizedTarget and typeof(tool.TextureId) == "string" and tool.TextureId ~= "" then
				return tool.TextureId
			end
		end
	end

	return InventoryConfig.getImage(itemId)
end

local function applyItemVisuals(root, itemId, ratio, durability)
	if not root then
		return
	end

	local durabilityRoot = findAnyDescendantByNames(root, { "Durability" })
	local durabilityFill = durabilityRoot and findAnyDescendantByNames(durabilityRoot, { "Fill" }) or nil
	if durabilityFill and durabilityFill:IsA("GuiObject") then
		local clamped = math.clamp(ratio, 0, 1)
		durabilityFill.AnchorPoint = Vector2.new(0, durabilityFill.AnchorPoint.Y)
		durabilityFill.Position = UDim2.new(0, durabilityFill.Position.X.Offset, durabilityFill.Position.Y.Scale, durabilityFill.Position.Y.Offset)
		durabilityFill.Size = UDim2.fromScale(clamped, 1)
	end

	local imageRoot = findAnyDescendantByNames(root, { "ItemBG", "ItemBg", "ItemFrame" }) or root
	local liveImage = findAnyDescendantByNames(imageRoot, { "ItemImage", "itemImage", "Image", "Icon", "Thumbnail", "ToolImage" })
	if not liveImage then
		liveImage = findFirstImageGuiObject(imageRoot)
	end
	if not liveImage then
		liveImage = findFirstImageGuiObject(root)
	end

	local imageId = getPawnItemImage(itemId)
	if liveImage and (liveImage:IsA("ImageLabel") or liveImage:IsA("ImageButton")) then
		if imageId ~= "" then
			liveImage.Image = imageId
			liveImage.ImageTransparency = 0
			liveImage.Visible = true
		else
			liveImage.Image = ""
			liveImage.ImageTransparency = 1
		end
	end

	local deadImage = findAnyDescendantByNames(root, { "deadItem", "DeadItem", "deaditem" })
	if deadImage and deadImage:IsA("GuiObject") then
		deadImage.Visible = durability <= 0
	end
end

local function setExclusivePanel(panelName)
	if refs.itemsPage and refs.itemsPage:IsA("GuiObject") then
		refs.itemsPage.Visible = (panelName == "items")
	end
	if refs.itemFocus and refs.itemFocus:IsA("GuiObject") then
		refs.itemFocus.Visible = (panelName == "focus")
	end
end

local function setItemsHome()
	setExclusivePanel("items")
	if refs.itemsList and refs.itemsList:IsA("ScrollingFrame") then
		refs.itemsList.ScrollingEnabled = true
	end
	local backButton = ensureBackButton()
	if backButton then
		backButton.Visible = false
	end
end

local function showItemFocus()
	setExclusivePanel("focus")
	if refs.itemsList and refs.itemsList:IsA("ScrollingFrame") then
		refs.itemsList.ScrollingEnabled = false
	end
	local backButton = ensureBackButton()
	if backButton then
		backButton.Visible = true
	end
end

local function getWeaponRows()
	local rows = {}
	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 and InventoryConfig.isWeaponItem(itemId) then
			local ratio, durability, maxDurability = getDurabilityRatio(itemId)
			local value = InventoryConfig.getWeaponValueForDurability(itemId, durability, maxDurability)
			table.insert(rows, {
				itemId = itemId,
				amount = amount,
				name = InventoryConfig.getDisplayName(itemId),
				durability = durability,
				maxDurability = maxDurability,
				value = value,
				ratio = ratio,
			})
		end
	end

	table.sort(rows, function(left, right)
		if left.name == right.name then
			return left.itemId < right.itemId
		end
		return left.name < right.name
	end)

	return rows
end

local function populateItemFocus(row)
	if not row or not refs.itemFocus then
		return
	end

	local itemText = findNamedTextObject(refs.itemFocus, { "Item", "ItemName", "Name", "Title" })
	if itemText then
		itemText.Text = string.format("%s x%d", row.name, row.amount)
	end

	local amountText = findNamedTextObject(refs.itemFocus, { "Amount", "Count" })
	if amountText and amountText ~= itemText then
		amountText.Text = tostring(row.amount)
	end

	local category = InventoryConfig.getCategory(row.itemId)
	local profile = WEAPON_STAT_HINTS[row.itemId]
	local damageValue = profile and tostring(profile.damage) or "N/A"
	local rangeValue = profile and tostring(profile.range) or "N/A"
	local maxDurability = math.max(1, row.maxDurability)

	if refs.data1 and isTextGuiObject(refs.data1) then
		refs.data1.Text = string.format("- Sell: $%d", row.value)
	end
	if refs.data2 and isTextGuiObject(refs.data2) then
		refs.data2.Text = string.format("- Health: %d/%d", row.durability, maxDurability)
	end
	if refs.data3 and isTextGuiObject(refs.data3) then
		refs.data3.Text = string.format("- Type: %s  |  Damage: %s  |  Range: %s", toTitleCase(category), damageValue, rangeValue)
	end

	applyItemVisuals(refs.itemFocus, row.itemId, row.ratio, row.durability)
end

local function selectWeaponRow(row)
	playGuiPressSound()
	selectedItemId = row.itemId
	selectedItemAmount = row.amount
	populateItemFocus(row)
	showItemFocus()
end

local function wireRowClick(rowGui, row)
	local function onSelect()
		selectWeaponRow(row)
	end

	local actionButton = findAnyDescendantByNames(rowGui, { "SellItemButton", "SellButton", "RepairButton", "PawnButton", "ActionButton" })
	if actionButton and actionButton:IsA("GuiButton") then
		actionButton.Visible = false
		actionButton.Active = false
		actionButton.AutoButtonColor = false
	end

	if rowGui:IsA("GuiButton") then
		rowGui.Activated:Connect(onSelect)
		return
	end

	if rowGui:IsA("GuiObject") then
		rowGui.Active = true
		rowGui.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				onSelect()
			end
		end)
	end
end

local function renderRowsFromTemplate(rows)
	for _, row in ipairs(rows) do
		local itemRow = refs.itemTemplate:Clone()
		itemRow.Visible = true
		itemRow.Name = "Item_" .. row.itemId

		local itemText = findNamedTextObject(itemRow, { "ItemName", "Item", "Name", "Title" })
		local detailText = findNamedTextObject(itemRow, { "DurabilityandSellPrice", "Durabilityandrepaircost", "DurabilityAndRepairCost", "Data3", "Description" })
		local amountText = findNamedTextObject(itemRow, { "Amount", "Count" })

		if itemText then
			itemText.Text = row.name
		end
		if detailText and detailText ~= itemText then
			detailText.Text = string.format("Durability %d/%d | Sell Price $%d", row.durability, row.maxDurability, row.value)
		elseif itemText then
			itemText.Text = string.format("%s\nDurability %d/%d | Sell Price $%d", row.name, row.durability, row.maxDurability, row.value)
		end
		if amountText and amountText ~= itemText and amountText ~= detailText then
			amountText.Text = tostring(row.amount)
		end

		applyItemVisuals(itemRow, row.itemId, row.ratio, row.durability)
		wireRowClick(itemRow, row)
		itemRow.Parent = refs.itemsList
	end
end

local function renderRowsFallback(rows)
	for _, row in ipairs(rows) do
		local itemRow = Instance.new("TextButton")
		itemRow.Name = "Item_" .. row.itemId
		itemRow.Size = UDim2.new(1, 0, 0, 56)
		itemRow.BackgroundColor3 = Color3.fromRGB(64, 48, 38)
		itemRow.BorderSizePixel = 0
		itemRow.AutoButtonColor = true
		itemRow.Text = ""
		itemRow.Parent = refs.itemsList

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = itemRow

		local nameLabel = Instance.new("TextLabel")
		nameLabel.BackgroundTransparency = 1
		nameLabel.Position = UDim2.fromOffset(10, 6)
		nameLabel.Size = UDim2.new(1, -20, 0, 18)
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextSize = 13
		nameLabel.TextColor3 = Color3.fromRGB(244, 228, 204)
		nameLabel.Text = string.format("%s x%d", row.name, row.amount)
		nameLabel.Parent = itemRow

		local detailLabel = Instance.new("TextLabel")
		detailLabel.BackgroundTransparency = 1
		detailLabel.Position = UDim2.fromOffset(10, 26)
		detailLabel.Size = UDim2.new(1, -20, 0, 22)
		detailLabel.TextXAlignment = Enum.TextXAlignment.Left
		detailLabel.Font = Enum.Font.Gotham
		detailLabel.TextSize = 12
		detailLabel.TextColor3 = Color3.fromRGB(201, 180, 156)
		detailLabel.Text = string.format("Durability %d/%d | Sell Price $%d", row.durability, row.maxDurability, row.value)
		detailLabel.Parent = itemRow

		wireRowClick(itemRow, row)
	end
end

local function render()
	if not opened or not refs.gui then
		return
	end

	updateWalletLabel()
	clearList(refs.itemsList)

	local rows = getWeaponRows()
	if #rows == 0 then
		setItemsHome()
		selectedItemId = nil
		selectedItemAmount = 0
		if refs.itemsList then
			local emptyLabel = Instance.new("TextLabel")
			emptyLabel.BackgroundTransparency = 1
			emptyLabel.Size = UDim2.new(1, 0, 0, 24)
			emptyLabel.Text = "No carried weapons"
			emptyLabel.TextXAlignment = Enum.TextXAlignment.Left
			emptyLabel.Font = Enum.Font.Gotham
			emptyLabel.TextSize = 13
			emptyLabel.TextColor3 = Color3.fromRGB(171, 148, 122)
			emptyLabel.Parent = refs.itemsList
		end
		return
	end

	if refs.itemTemplate and refs.itemTemplate:IsA("GuiObject") then
		renderRowsFromTemplate(rows)
	else
		renderRowsFallback(rows)
	end

	if selectedItemId and refs.itemFocus and refs.itemFocus.Visible then
		for _, row in ipairs(rows) do
			if row.itemId == selectedItemId then
				selectedItemAmount = row.amount
				populateItemFocus(row)
				return
			end
		end
		selectedItemId = nil
		selectedItemAmount = 0
		setItemsHome()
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
		itemImages = typeof(snapshot.itemImages) == "table" and snapshot.itemImages or {},
	}

	render()
end

local function applyMoneySnapshot(snapshot)
	if typeof(snapshot) ~= "table" or typeof(snapshot.walletMoney) ~= "number" then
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
	selectedItemId = nil
	selectedItemAmount = 0
	setGuiVisible(refs.gui, false)
	setStatus("", 0)
	setItemsHome()
	inventoryActionRemote:FireServer({ action = "ClosePawn" })
end

local function resolvePawnGui()
	for _, tagged in ipairs(CollectionService:GetTagged("PawnShopBackButton")) do
		if tagged:IsDescendantOf(playerGui) and tagged:IsA("GuiButton") then
			refs.backButton = tagged
			break
		end
	end

	for _, tagged in ipairs(CollectionService:GetTagged("PawnShopGUI")) do
		if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("Frame")) then
			refs.gui = tagged
			refs.frame = tagged:IsA("ScreenGui") and (tagged:FindFirstChild("Frame") or tagged) or tagged
			refs.title = findAnyDescendantByNames(tagged, { "Title" })
			refs.walletLabel = findAnyDescendantByNames(tagged, { "WalletLabel" })
			refs.hintLabel = findAnyDescendantByNames(tagged, { "HintLabel" })
			refs.lockpickLabel = findAnyDescendantByNames(tagged, { "LockpickLabel" })
			refs.lockpickCostLabel = findAnyDescendantByNames(tagged, { "Cost" })
			refs.buyLockpickButton = findAnyDescendantByNames(tagged, { "BuyLockPickButton", "BuyLockpickButton" })
			refs.closeButton = findAnyDescendantByNames(tagged, { "CloseButton" })
			refs.statusLabel = findAnyDescendantByNames(tagged, { "StatusLabel", "ResponseLabel", "HintLabel" })
			refs.itemsPage = findPageContainer(refs.frame, "Items")
			refs.itemsList = refs.itemsPage and findAnyDescendantByNames(refs.itemsPage, { "ScrollingFrame", "List" }) or nil
			refs.itemTemplate = refs.itemsList and findAnyDescendantByNames(refs.itemsList, { "Item" }) or nil
			refs.itemFocus = findAnyDescendantByNames(refs.frame, { "ItemFocus" })
			refs.focusSellButton = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Sell" }) or nil
			refs.data1 = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Data1" }) or nil
			refs.data2 = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Data2" }) or nil
			refs.data3 = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Data3" }) or nil
			if not refs.backButton or not refs.backButton:IsDescendantOf(refs.frame) then
				refs.backButton = findAnyDescendantByNames(refs.frame, { "BackButton" })
			end

			if refs.itemTemplate and refs.itemTemplate:IsA("GuiObject") then
				refs.itemTemplate.Visible = false
			end

			ensureBackButton()
			setItemsHome()
			return true
		end
	end

	warn("[PawnShop] No tagged GUI 'PawnShopGUI' found in PlayerGui")
	return false
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not opened then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		if refs.itemFocus and refs.itemFocus.Visible then
			setItemsHome()
		else
			closePawnUi()
		end
	end
end)

inventoryUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if opened then
		applyInventorySnapshot(snapshot)
	end
end)

moneyUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if opened then
		applyMoneySnapshot(snapshot)
	end
end)

inventoryNoticeRemote.OnClientEvent:Connect(function(message)
	if opened and typeof(message) == "string" then
		setStatus(message, 2.8)
	end
end)

pawnOpenedRemote.OnClientEvent:Connect(function()
	if not resolvePawnGui() then
		return
	end

	if not pawnGuiWired then
		pawnGuiWired = true
		if refs.closeButton and refs.closeButton:IsA("GuiButton") then
			refs.closeButton.Activated:Connect(function()
				playGuiPressSound()
				closePawnUi()
			end)
		end
		if refs.backButton and refs.backButton:IsA("GuiButton") then
			refs.backButton.Activated:Connect(function()
				playGuiPressSound()
				setItemsHome()
			end)
		end
		if refs.buyLockpickButton and refs.buyLockpickButton:IsA("GuiButton") then
			refs.buyLockpickButton.Activated:Connect(function()
				playGuiPressSound()
				inventoryActionRemote:FireServer({ action = "BuyPawnItem", itemId = "lockpick" })
			end)
		end
		if refs.focusSellButton and refs.focusSellButton:IsA("GuiButton") then
			refs.focusSellButton.Activated:Connect(function()
				if not selectedItemId then
					return
				end
				playGuiPressSound()
				inventoryActionRemote:FireServer({ action = "SellWeapon", itemId = selectedItemId })
			end)
		end
	end

	opened = true
	selectedItemId = nil
	selectedItemAmount = 0

	if refs.title and isTextGuiObject(refs.title) then
		refs.title.Text = "Pawn Shop"
	end
	if refs.hintLabel and isTextGuiObject(refs.hintLabel) then
		refs.hintLabel.Text = "Select a carried weapon to inspect it, then sell it from focus mode."
	end
	if refs.lockpickLabel and isTextGuiObject(refs.lockpickLabel) then
		refs.lockpickLabel.Text = InventoryConfig.getDisplayName("lockpick")
	end
	if refs.lockpickCostLabel and isTextGuiObject(refs.lockpickCostLabel) then
		refs.lockpickCostLabel.Text = string.format("Cost $%d", InventoryConfig.getItemBaseValue("lockpick"))
	end

	setGuiVisible(refs.gui, true)
	setStatus("", 0)
	setItemsHome()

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
