local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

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

local screenGui = nil
local title = nil
local walletLabel = nil
local buyHintLabel = nil
local lockpickLabel = nil
local lockpickCostLabel = nil
local buyLockpickButton = nil
local closeButton = nil
local list = nil
local statusLabel = nil
local itemTemplate = nil
local pawnGuiWired = false
local missingTemplateFieldsWarned = false

local function findAnyDescendantByNames(root, names)
	if not root then
		return nil
	end
	for _, name in ipairs(names) do
		local found = root:FindFirstChild(name, true)
		if found then
			return found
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
		return
	end
	if instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function resolvePawnGui()
	for _, tagged in ipairs(CollectionService:GetTagged("PawnShopGUI")) do
		if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("Frame")) then
			screenGui = tagged
			title = findAnyDescendantByNames(tagged, { "Title" })
			walletLabel = findAnyDescendantByNames(tagged, { "WalletLabel" })
			buyHintLabel = findAnyDescendantByNames(tagged, { "HintLabel" })
			lockpickLabel = findAnyDescendantByNames(tagged, { "LockpickLabel" })
			lockpickCostLabel = findAnyDescendantByNames(tagged, { "Cost" })
			buyLockpickButton = findAnyDescendantByNames(tagged, { "BuyLockPickButton", "BuyLockpickButton" })
			closeButton = findAnyDescendantByNames(tagged, { "CloseButton" })
			statusLabel = findAnyDescendantByNames(tagged, { "StatusLabel", "ResponseLabel", "HintLabel" })
			list = findAnyDescendantByNames(tagged, { "List" })
			if list then
				itemTemplate = list:FindFirstChild("Item")
				if itemTemplate and itemTemplate:IsA("GuiObject") then
					itemTemplate.Visible = false
				end
			end
			return true
		end
	end
	warn("[PawnShop] No tagged GUI 'PawnShopGUI' found in PlayerGui")
	return false
end

local opened = false
local noticeToken = 0
local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
}
local currentWallet = 0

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

local function getPawnItemImage(itemId)
	local normalizedTarget = normalizeItemId(itemId)
	if not normalizedTarget then
		return "", InventoryConfig.getDropColor(itemId)
	end

	for _, container in ipairs({ localPlayer.Backpack, localPlayer.Character }) do
		if not container then
			continue
		end
		for _, tool in ipairs(container:GetChildren()) do
			if not tool:IsA("Tool") then
				continue
			end
			local inferredId = normalizeItemId(tool:GetAttribute("ItemId"))
				or normalizeItemId(tool:GetAttribute("InventoryItemId"))
				or normalizeItemId(tool.Name)
			if inferredId == normalizedTarget and typeof(tool.TextureId) == "string" and tool.TextureId ~= "" then
				return tool.TextureId, nil
			end
		end
	end

	local configImg = InventoryConfig.getImage(itemId)
	if configImg ~= "" then
		return configImg, nil
	end

	return "", InventoryConfig.getDropColor(itemId)
end

local function getLiveToolDurability(itemId)
	local normalizedTarget = normalizeItemId(itemId)
	if not normalizedTarget then
		return nil, nil
	end

	for _, container in ipairs({ localPlayer.Backpack, localPlayer.Character }) do
		if not container then
			continue
		end
		for _, tool in ipairs(container:GetChildren()) do
			if not tool:IsA("Tool") then
				continue
			end
			local inferredId = normalizeItemId(tool:GetAttribute("ItemId"))
				or normalizeItemId(tool:GetAttribute("InventoryItemId"))
				or normalizeItemId(tool.Name)
			if inferredId == normalizedTarget then
				local liveDurability = tool:GetAttribute("Durability")
				local liveMaxDurability = tool:GetAttribute("MaxDurability")
				if typeof(liveDurability) == "number" and typeof(liveMaxDurability) == "number" and liveMaxDurability > 0 then
					return math.floor(liveDurability), math.floor(liveMaxDurability)
				end
			end
		end
	end

	return nil, nil
end

local function clearList(container)
	if not container then
		return
	end
	for _, child in ipairs(container:GetChildren()) do
		if child == itemTemplate then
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
	if walletLabel then
		walletLabel.Text = string.format("Wallet: $%d", currentWallet)
	end
end

local function setStatus(message, duration)
	noticeToken += 1
	local token = noticeToken
	if statusLabel then
		statusLabel.Text = tostring(message or "")
	end

	if duration and duration > 0 and statusLabel and statusLabel.Text ~= "" then
		task.delay(duration, function()
			if token ~= noticeToken then
				return
			end
			if statusLabel then
				statusLabel.Text = ""
			end
		end)
	end
end

local function getWeaponRows()
	local rows = {}
	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 and InventoryConfig.isWeaponItem(itemId) then
			local meta = currentSnapshot.weaponMeta and currentSnapshot.weaponMeta[itemId] or nil
			local liveDurability, liveMaxDurability = getLiveToolDurability(itemId)
			local maxDurability = (meta and meta.maxDurability) or liveMaxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
			local durability = (meta and meta.durability) or liveDurability or maxDurability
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
	if not screenGui then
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
		if list then
			emptyLabel.Parent = list
		end
		return
	end

	for _, row in ipairs(rows) do
		if itemTemplate and itemTemplate:IsA("GuiObject") then
			local itemRow = itemTemplate:Clone()
			local itemText = itemRow:FindFirstChild("DurabilityandSellPrice")
				or itemRow:FindFirstChild("Durabilityandrepaircost")
				or itemRow:FindFirstChild("DurabilityAndRepairCost")
			if itemText and (itemText:IsA("TextLabel") or itemText:IsA("TextButton") or itemText:IsA("TextBox")) then
				itemText.Text = string.format("Durability %d/%d | Sell Price $%d", row.durability, row.maxDurability, row.value)
			end
			local nameOnly = itemRow:FindFirstChild("ItemName")
			if nameOnly and (nameOnly:IsA("TextLabel") or nameOnly:IsA("TextButton") or nameOnly:IsA("TextBox")) then
				nameOnly.Text = row.name
			end
			local imageLabel = itemRow:FindFirstChild("ToolImage") or itemRow:FindFirstChild("ItemImage")
			if imageLabel and (imageLabel:IsA("ImageLabel") or imageLabel:IsA("ImageButton")) then
				local imageId = getPawnItemImage(row.itemId)
				if imageId ~= "" then
					imageLabel.Image = imageId
					imageLabel.ImageColor3 = Color3.fromRGB(255, 255, 255)
					imageLabel.ImageTransparency = 0
				else
					imageLabel.Image = ""
					imageLabel.ImageColor3 = Color3.fromRGB(255, 255, 255)
					imageLabel.ImageTransparency = 1
				end
			end
			local pawnButton = itemRow:FindFirstChild("SellItemButton")
				or itemRow:FindFirstChild("SellButton")
				or itemRow:FindFirstChild("RepairButton")
				or itemRow:FindFirstChild("PawnButton")
				or itemRow:FindFirstChild("ActionButton")
			if pawnButton and pawnButton:IsA("GuiButton") then
				pawnButton.Active = true
				if pawnButton:IsA("TextButton") then
					pawnButton.Text = "Sell"
				end
				pawnButton.Activated:Connect(function()
					inventoryActionRemote:FireServer({ action = "SellWeapon", itemId = row.itemId })
				end)
			elseif not missingTemplateFieldsWarned then
				missingTemplateFieldsWarned = true
				warn("[PawnShop] Item template is missing a sell button (SellItemButton/SellButton/RepairButton/PawnButton/ActionButton)")
			end

			if (not itemText or not nameOnly) and not missingTemplateFieldsWarned then
				missingTemplateFieldsWarned = true
				warn("[PawnShop] Item template is missing expected labels (ItemName and DurabilityandSellPrice)")
			end
			itemRow.Visible = true
			itemRow.Parent = list
			continue
		end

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
		itemText.Text = string.format("%s\nDurability %d/%d | Sell Price $%d", row.name, row.durability, row.maxDurability, row.value)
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
	setGuiVisible(screenGui, false)
	setStatus("", 0)
	inventoryActionRemote:FireServer({ action = "ClosePawn" })
end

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
	if not resolvePawnGui() then
		return
	end
	if not pawnGuiWired then
		pawnGuiWired = true
		if closeButton and closeButton:IsA("GuiButton") then
			closeButton.Activated:Connect(closePawnUi)
		end
		if buyLockpickButton and buyLockpickButton:IsA("GuiButton") then
			buyLockpickButton.Activated:Connect(function()
				inventoryActionRemote:FireServer({ action = "BuyPawnItem", itemId = "lockpick" })
			end)
		end
	end
	opened = true
	if title and (title:IsA("TextLabel") or title:IsA("TextButton") or title:IsA("TextBox")) then
		title.Text = "Pawn Shop"
	end
	if buyHintLabel and (buyHintLabel:IsA("TextLabel") or buyHintLabel:IsA("TextButton") or buyHintLabel:IsA("TextBox")) then
		buyHintLabel.Text = "Buy lockpicks and pawn carried weapons for cash."
	end
	if lockpickLabel and (lockpickLabel:IsA("TextLabel") or lockpickLabel:IsA("TextButton") or lockpickLabel:IsA("TextBox")) then
		lockpickLabel.Text = InventoryConfig.getDisplayName("lockpick")
	end
	if lockpickCostLabel and (lockpickCostLabel:IsA("TextLabel") or lockpickCostLabel:IsA("TextButton") or lockpickCostLabel:IsA("TextBox")) then
		lockpickCostLabel.Text = string.format("Cost $%d", InventoryConfig.getItemBaseValue("lockpick"))
	end
	setGuiVisible(screenGui, true)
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
