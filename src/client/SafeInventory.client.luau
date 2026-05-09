local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local actionRemote = remoteFolder:WaitForChild(InventoryRemotes.Action)
local updatedRemote = remoteFolder:WaitForChild(InventoryRemotes.Updated)
local safeOpenedRemote = remoteFolder:WaitForChild(InventoryRemotes.SafeOpened)
local noticeRemote = remoteFolder:WaitForChild(InventoryRemotes.Notice)

local function findTaggedGui(tagName)
	for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
		if instance:IsDescendantOf(playerGui) then
			return instance
		end
	end
	return nil
end

-- GUI element references resolved from SafeGUI tag when the safe opens
local screenGui = nil
local title = nil
local statusLabel = nil
local closeButton = nil
local carriedList = nil
local safeList = nil
local carriedItemTemplate = nil
local safeItemTemplate = nil
local amountButtons = {}
local transferMode = "all"
local noticeToken = 0
local closeButtonConn = nil
local amountButtonConns = {}
local cachedToolImagesByItemId = {}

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

	resolved = normalizeItemId(tool.Name)
	if resolved then
		return resolved
	end

	return nil
end

local function getToolContainers()
	local containers = {}
	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if localPlayer.Character then
		table.insert(containers, localPlayer.Character)
	end
	return containers
end

local function getToolImageForItem(itemId)
	if cachedToolImagesByItemId[itemId] then
		return cachedToolImagesByItemId[itemId]
	end

	for _, container in ipairs(getToolContainers()) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local resolvedId = inferItemIdFromTool(child)
				if resolvedId == itemId then
					local textureId = child.TextureId
					if typeof(textureId) == "string" and textureId ~= "" then
						cachedToolImagesByItemId[itemId] = textureId
						return textureId
					end
				end
			end
		end
	end

	return ""
end

local opened = false
local currentSnapshot = {
	carried = {},
	safe = {},
}

local CATEGORY_LABELS = {
	money = "Money",
	medical = "Medical",
	burglary = "Burglary",
	hacking = "Hacking",
	fishing = "Fishing",
	fish = "Fish",
	ammo = "Ammo",
	weapon = "Weapon",
	case = "Cases",
	misc = "Misc",
}

local function toDisplayCategory(category)
	if typeof(category) ~= "string" or category == "" then
		return CATEGORY_LABELS.misc
	end
	if CATEGORY_LABELS[category] then
		return CATEGORY_LABELS[category]
	end
	return string.upper(string.sub(category, 1, 1)) .. string.sub(category, 2)
end

local function getSortedItemsWithCategory(map)
	local items = {}
	for itemId, amount in pairs(map) do
		if amount > 0 then
			table.insert(items, {
				itemId = itemId,
				amount = amount,
				category = InventoryConfig.getCategory(itemId),
				sortCategory = InventoryConfig.getCategorySortOrder(itemId),
				display = string.lower(InventoryConfig.getDisplayName(itemId)),
			})
		end
	end

	table.sort(items, function(a, b)
		if a.sortCategory ~= b.sortCategory then
			return a.sortCategory < b.sortCategory
		end
		if a.display == b.display then
			return a.itemId < b.itemId
		end
		return a.display < b.display
	end)

	return items
end

local function clearList(container, keepSet)
	for _, child in ipairs(container:GetChildren()) do
		if keepSet and keepSet[child] then
			continue
		end
		if child:IsA("UIListLayout") then
			continue
		end
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function createEmptyLabel(parent)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 24)
	label.Text = "Empty"
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Font = Enum.Font.Gotham
	label.TextSize = 13
	label.TextColor3 = Color3.fromRGB(153, 165, 186)
	label.Parent = parent
end

local function createCategoryLabel(parent, category)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Text = toDisplayCategory(category)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Font = Enum.Font.GothamBold
	label.TextSize = 11
	label.TextColor3 = Color3.fromRGB(165, 179, 204)
	label.Parent = parent
end

local function createItemEntry(parent, template, itemId, amount, actionName)
	if not template then
		return
	end

	local row = template:Clone()
	row.Visible = true
	row.Name = string.format("%s_%s", actionName, itemId)
	row.Parent = parent

	local itemName = row:FindFirstChild("Item", true)
	if itemName and (itemName:IsA("TextLabel") or itemName:IsA("TextButton") or itemName:IsA("TextBox")) then
		itemName.Text = string.format("%s x%d", InventoryConfig.getDisplayName(itemId), amount)
	end

	local itemImage = row:FindFirstChild("ItemImage", true)
	if itemImage and (itemImage:IsA("ImageLabel") or itemImage:IsA("ImageButton")) then
		local itemImageId = getToolImageForItem(itemId)
		if itemImageId == "" then
			itemImageId = InventoryConfig.getImage(itemId)
		end
		if itemImageId ~= "" then
			itemImage.Image = itemImageId
			itemImage.ImageTransparency = 0
			itemImage.ImageColor3 = Color3.fromRGB(255, 255, 255)
		else
			itemImage.ImageColor3 = InventoryConfig.getDropColor(itemId)
		end
	end

	local function sendTransferAction()
		local requestedAmount = amount
		if transferMode == "1" then
			requestedAmount = math.min(1, amount)
		elseif transferMode == "5" then
			requestedAmount = math.min(5, amount)
		end

		actionRemote:FireServer({
			action = actionName,
			itemId = itemId,
			amount = requestedAmount,
		})
	end

	local clickTarget = nil
	if row:IsA("GuiButton") then
		clickTarget = row
	else
		clickTarget = row:FindFirstChildWhichIsA("GuiButton", true)
	end

	if clickTarget and clickTarget:IsA("GuiButton") then
		clickTarget.Activated:Connect(sendTransferAction)
		return
	end

	if row:IsA("GuiObject") then
		row.Active = true
		row.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				sendTransferAction()
			end
		end)
	end
end

local function render()
	if not opened then
		return
	end
	if not carriedList or not safeList then
		return
	end

	local carriedKeep = carriedItemTemplate and { [carriedItemTemplate] = true } or nil
	local safeKeep = safeItemTemplate and { [safeItemTemplate] = true } or nil
	clearList(carriedList, carriedKeep)
	clearList(safeList, safeKeep)

	local carriedItems = getSortedItemsWithCategory(currentSnapshot.carried)
	if #carriedItems == 0 then
		createEmptyLabel(carriedList)
	else
		local lastCategory = nil
		for _, entry in ipairs(carriedItems) do
			if entry.category ~= lastCategory then
				createCategoryLabel(carriedList, entry.category)
				lastCategory = entry.category
			end
			createItemEntry(carriedList, carriedItemTemplate, entry.itemId, entry.amount, "Deposit")
		end
	end

	local safeItems = getSortedItemsWithCategory(currentSnapshot.safe)
	if #safeItems == 0 then
		createEmptyLabel(safeList)
	else
		local lastCategory = nil
		for _, entry in ipairs(safeItems) do
			if entry.category ~= lastCategory then
				createCategoryLabel(safeList, entry.category)
				lastCategory = entry.category
			end
			createItemEntry(safeList, safeItemTemplate, entry.itemId, entry.amount, "Withdraw")
		end
	end
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.carried) ~= "table" or typeof(snapshot.safe) ~= "table" then
		return
	end

	currentSnapshot = snapshot
	render()
end

local function closeSafeUi()
	if not opened then
		return
	end
	opened = false
	if screenGui then
		if screenGui:IsA("ScreenGui") then
			screenGui.Enabled = false
		else
			screenGui.Visible = false
		end
	end
	if statusLabel then
		statusLabel.Text = ""
	end
	actionRemote:FireServer({ action = "CloseSafe" })
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		closeSafeUi()
	end
end)

updatedRemote.OnClientEvent:Connect(function(snapshot)
	if not opened then
		return
	end
	applySnapshot(snapshot)
end)

noticeRemote.OnClientEvent:Connect(function(message)
	if not opened then
		return
	end
	if typeof(message) ~= "string" then
		return
	end

	noticeToken += 1
	local token = noticeToken
	if statusLabel then
		statusLabel.Text = message
	end

	task.delay(2.8, function()
		if token ~= noticeToken then
			return
		end
		if statusLabel then
			statusLabel.Text = ""
		end
	end)
end)

safeOpenedRemote.OnClientEvent:Connect(function(safeName)
	screenGui = findTaggedGui("SafeGUI")
	if not screenGui then
		warn("[SafeInventory] SafeGUI not found: no instance tagged 'SafeGUI' in PlayerGui")
		return
	end

	local rootFrame = screenGui:FindFirstChild("Root")
		or screenGui:FindFirstChildWhichIsA("Frame")
	if not rootFrame then
		warn("[SafeInventory] SafeGUI has no Root frame child")
		return
	end

	title = rootFrame:FindFirstChild("Title", true)
	statusLabel = rootFrame:FindFirstChild("StatusLabel", true) or rootFrame:FindFirstChild("Description", true)
	closeButton = rootFrame:FindFirstChild("CloseButton", true)

	local carriedFrame = rootFrame:FindFirstChild("CarriedFrame", true)
	carriedList = carriedFrame
	carriedItemTemplate = carriedFrame and carriedFrame:FindFirstChild("CarriedItem", true)
	if carriedItemTemplate and carriedItemTemplate:IsA("GuiObject") then
		carriedItemTemplate.Visible = false
	end

	local safeFrame = rootFrame:FindFirstChild("SafeFrame", true)
	safeList = safeFrame
	safeItemTemplate = safeFrame and safeFrame:FindFirstChild("SafeItem", true)
	if safeItemTemplate and safeItemTemplate:IsA("GuiObject") then
		safeItemTemplate.Visible = false
	end

	-- Connect close button once
	if closeButton and not closeButtonConn then
		closeButtonConn = closeButton.MouseButton1Click:Connect(closeSafeUi)
	end

	-- Reconnect amount buttons each open
	for _, conn in ipairs(amountButtonConns) do
		conn:Disconnect()
	end
	table.clear(amountButtonConns)
	amountButtons = {}

	local function tryBindAmountButton(name, mode)
		local btn = rootFrame:FindFirstChild(name, true)
		if btn and btn:IsA("GuiButton") then
			table.insert(amountButtons, { button = btn, mode = mode })
			table.insert(amountButtonConns, btn.MouseButton1Click:Connect(function()
				transferMode = mode
				for _, entry in ipairs(amountButtons) do
					entry.button.BackgroundColor3 = entry.mode == transferMode
						and Color3.fromRGB(86, 120, 193) or Color3.fromRGB(56, 67, 90)
				end
			end))
		end
	end

	tryBindAmountButton("Amount1", "1")
	tryBindAmountButton("Amount5", "5")
	tryBindAmountButton("AmountAll", "all")

	for _, entry in ipairs(amountButtons) do
		entry.button.BackgroundColor3 = entry.mode == transferMode
			and Color3.fromRGB(86, 120, 193) or Color3.fromRGB(56, 67, 90)
	end

	opened = true
	if title then
		title.Text = string.format("Safe: %s", tostring(safeName or "Safe"))
	end
	if screenGui:IsA("ScreenGui") then
		screenGui.Enabled = true
	else
		screenGui.Visible = true
	end

	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok then
		applySnapshot(snapshot)
	else
		render()
	end
end)
