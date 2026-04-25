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

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "SafeInventory"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(560, 420)
root.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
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
title.Text = "Safe"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(232, 240, 255)
title.Parent = root

local hint = Instance.new("TextLabel")
hint.BackgroundTransparency = 1
hint.Position = UDim2.fromOffset(12, 40)
hint.Size = UDim2.new(1, -24, 0, 18)
hint.Text = "Click an item to move it between your inventory and the safe"
hint.TextXAlignment = Enum.TextXAlignment.Left
hint.Font = Enum.Font.Gotham
hint.TextSize = 12
hint.TextColor3 = Color3.fromRGB(168, 180, 205)
hint.Parent = root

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

local amountLabel = Instance.new("TextLabel")
amountLabel.BackgroundTransparency = 1
amountLabel.Position = UDim2.fromOffset(12, 66)
amountLabel.Size = UDim2.fromOffset(140, 20)
amountLabel.Text = "Transfer amount"
amountLabel.TextXAlignment = Enum.TextXAlignment.Left
amountLabel.Font = Enum.Font.GothamBold
amountLabel.TextSize = 13
amountLabel.TextColor3 = Color3.fromRGB(208, 221, 248)
amountLabel.Parent = root

local amountButtons = {}
local transferMode = "all"

local function makeAmountButton(text, mode, x)
	local button = Instance.new("TextButton")
	button.Size = UDim2.fromOffset(46, 24)
	button.Position = UDim2.fromOffset(x, 64)
	button.BackgroundColor3 = Color3.fromRGB(56, 67, 90)
	button.BorderSizePixel = 0
	button.Text = text
	button.Font = Enum.Font.GothamBold
	button.TextSize = 12
	button.TextColor3 = Color3.fromRGB(230, 237, 252)
	button.Parent = root

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 6)
	buttonCorner.Parent = button

	button.MouseButton1Click:Connect(function()
		transferMode = mode
		for _, entry in ipairs(amountButtons) do
			entry.button.BackgroundColor3 = entry.mode == transferMode and Color3.fromRGB(86, 120, 193) or Color3.fromRGB(56, 67, 90)
		end
	end)

	table.insert(amountButtons, { button = button, mode = mode })
end

makeAmountButton("1", "1", 154)
makeAmountButton("5", "5", 204)
makeAmountButton("ALL", "all", 254)
for _, entry in ipairs(amountButtons) do
	entry.button.BackgroundColor3 = entry.mode == transferMode and Color3.fromRGB(86, 120, 193) or Color3.fromRGB(56, 67, 90)
end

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

local noticeToken = 0

local carriedFrame = Instance.new("Frame")
carriedFrame.Name = "CarriedFrame"
carriedFrame.Position = UDim2.fromOffset(12, 96)
carriedFrame.Size = UDim2.fromOffset(262, 300)
carriedFrame.BackgroundColor3 = Color3.fromRGB(29, 37, 50)
carriedFrame.BorderSizePixel = 0
carriedFrame.Parent = root

local carriedCorner = Instance.new("UICorner")
carriedCorner.CornerRadius = UDim.new(0, 8)
carriedCorner.Parent = carriedFrame

local safeFrame = Instance.new("Frame")
safeFrame.Name = "SafeFrame"
safeFrame.Position = UDim2.fromOffset(286, 96)
safeFrame.Size = UDim2.fromOffset(262, 300)
safeFrame.BackgroundColor3 = Color3.fromRGB(31, 46, 40)
safeFrame.BorderSizePixel = 0
safeFrame.Parent = root

local safeCorner = Instance.new("UICorner")
safeCorner.CornerRadius = UDim.new(0, 8)
safeCorner.Parent = safeFrame

local carriedTitle = Instance.new("TextLabel")
carriedTitle.BackgroundTransparency = 1
carriedTitle.Position = UDim2.fromOffset(10, 8)
carriedTitle.Size = UDim2.new(1, -20, 0, 20)
carriedTitle.Text = "Carried"
carriedTitle.TextXAlignment = Enum.TextXAlignment.Left
carriedTitle.Font = Enum.Font.GothamBold
carriedTitle.TextSize = 15
carriedTitle.TextColor3 = Color3.fromRGB(224, 232, 255)
carriedTitle.Parent = carriedFrame

local safeTitle = Instance.new("TextLabel")
safeTitle.BackgroundTransparency = 1
safeTitle.Position = UDim2.fromOffset(10, 8)
safeTitle.Size = UDim2.new(1, -20, 0, 20)
safeTitle.Text = "Safe"
safeTitle.TextXAlignment = Enum.TextXAlignment.Left
safeTitle.Font = Enum.Font.GothamBold
safeTitle.TextSize = 15
safeTitle.TextColor3 = Color3.fromRGB(226, 247, 233)
safeTitle.Parent = safeFrame

local carriedList = Instance.new("Frame")
carriedList.Name = "List"
carriedList.BackgroundTransparency = 1
carriedList.Position = UDim2.fromOffset(10, 34)
carriedList.Size = UDim2.new(1, -20, 1, -44)
carriedList.Parent = carriedFrame

local safeList = Instance.new("Frame")
safeList.Name = "List"
safeList.BackgroundTransparency = 1
safeList.Position = UDim2.fromOffset(10, 34)
safeList.Size = UDim2.new(1, -20, 1, -44)
safeList.Parent = safeFrame

local carriedLayout = Instance.new("UIListLayout")
carriedLayout.SortOrder = Enum.SortOrder.LayoutOrder
carriedLayout.Padding = UDim.new(0, 6)
carriedLayout.Parent = carriedList

local safeLayout = Instance.new("UIListLayout")
safeLayout.SortOrder = Enum.SortOrder.LayoutOrder
safeLayout.Padding = UDim.new(0, 6)
safeLayout.Parent = safeList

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

local function normalizeImageValue(value)
	if typeof(value) == "number" then
		if value <= 0 then
			return nil
		end
		return string.format("rbxassetid://%d", math.floor(value))
	end
	if typeof(value) ~= "string" then
		return nil
	end
	if value == "" then
		return nil
	end
	if string.match(value, "^%d+$") then
		return "rbxassetid://" .. value
	end
	return value
end

local function getImageFromTool(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	local textureId = normalizeImageValue(tool.TextureId)
	if textureId then
		return textureId
	end

	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("Decal") or descendant:IsA("Texture") then
			local texture = normalizeImageValue(descendant.Texture)
			if texture then
				return texture
			end
		end
	end

	return nil
end

local function findMatchingToolWithImage(container, itemId)
	if not container then
		return nil
	end

	local wanted = string.lower(itemId)
	for _, descendant in ipairs(container:GetDescendants()) do
		if descendant:IsA("Tool") then
			local attrItemId = descendant:GetAttribute("ItemId")
			local attrInventoryItemId = descendant:GetAttribute("InventoryItemId")
			local matches = false
			if typeof(attrItemId) == "string" and string.lower(attrItemId) == wanted then
				matches = true
			elseif typeof(attrInventoryItemId) == "string" and string.lower(attrInventoryItemId) == wanted then
				matches = true
			elseif string.lower(descendant.Name) == wanted then
				matches = true
			end

			if matches then
				local image = getImageFromTool(descendant)
				if image then
					return image
				end
			end
		end
	end

	return nil
end

local function findMatchingTool(container, itemId)
	if not container then
		return nil
	end

	local wanted = string.lower(itemId)
	for _, descendant in ipairs(container:GetDescendants()) do
		if descendant:IsA("Tool") then
			local attrItemId = descendant:GetAttribute("ItemId")
			local attrInventoryItemId = descendant:GetAttribute("InventoryItemId")
			if (typeof(attrItemId) == "string" and string.lower(attrItemId) == wanted)
				or (typeof(attrInventoryItemId) == "string" and string.lower(attrInventoryItemId) == wanted)
				or string.lower(descendant.Name) == wanted then
				return descendant
			end
		end
	end

	return nil
end

local function resolveItemTool(itemId)
	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	local character = localPlayer.Character

	local fromBackpack = findMatchingTool(backpack, itemId)
	if fromBackpack then
		return fromBackpack
	end

	local fromCharacter = findMatchingTool(character, itemId)
	if fromCharacter then
		return fromCharacter
	end

	local fromPreviewTools = findMatchingTool(ReplicatedStorage:FindFirstChild("WeaponCasePreviewTools"), itemId)
	if fromPreviewTools then
		return fromPreviewTools
	end

	local fromTools = findMatchingTool(ReplicatedStorage:FindFirstChild("Tools"), itemId)
	if fromTools then
		return fromTools
	end

	return nil
end

local function createViewportIcon(parent, itemId)
	local sourceTool = resolveItemTool(itemId)
	if not sourceTool then
		return false
	end

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "ItemViewportIcon"
	viewport.BackgroundTransparency = 1
	viewport.Size = UDim2.fromOffset(20, 20)
	viewport.Position = UDim2.fromOffset(7, 5)
	viewport.Ambient = Color3.fromRGB(220, 220, 220)
	viewport.LightColor = Color3.fromRGB(255, 255, 255)
	viewport.LightDirection = Vector3.new(-1, -1, -1)
	viewport.Parent = parent

	local worldModel = Instance.new("WorldModel")
	worldModel.Parent = viewport

	local model = Instance.new("Model")
	model.Name = "IconModel"
	model.Parent = worldModel

	for _, descendant in ipairs(sourceTool:GetDescendants()) do
		if descendant:IsA("BasePart") then
			local cloned = descendant:Clone()
			cloned.Anchored = true
			cloned.CanCollide = false
			cloned.CanTouch = false
			cloned.CanQuery = false
			cloned.Parent = model
		end
	end

	if #model:GetChildren() == 0 then
		viewport:Destroy()
		return false
	end

	local boundsCFrame = model:GetBoundingBox()
	model:PivotTo(model:GetPivot() + (-boundsCFrame.Position))

	local _, centeredSize = model:GetBoundingBox()
	local maxAxis = math.max(centeredSize.X, centeredSize.Y, centeredSize.Z)
	local cameraDistance = math.max(1.1, maxAxis * 1.8)

	local camera = Instance.new("Camera")
	camera.CFrame = CFrame.lookAt(
		Vector3.new(cameraDistance * 0.85, cameraDistance * 0.65, cameraDistance),
		Vector3.new(0, 0, 0)
	)
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	return true
end

local function resolveItemImage(itemId)
	local itemDef = InventoryConfig.Items[itemId]
	if typeof(itemDef) == "table" then
		local direct = normalizeImageValue(itemDef.image)
			or normalizeImageValue(itemDef.imageId)
			or normalizeImageValue(itemDef.icon)
			or normalizeImageValue(itemDef.iconImage)
			or normalizeImageValue(itemDef.thumbnail)
			or normalizeImageValue(itemDef.thumbnailId)
		if direct then
			return direct
		end
	end

	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	local character = localPlayer.Character

	local fromBackpack = findMatchingToolWithImage(backpack, itemId)
	if fromBackpack then
		return fromBackpack
	end

	local fromCharacter = findMatchingToolWithImage(character, itemId)
	if fromCharacter then
		return fromCharacter
	end

	local fromPreviewTools = findMatchingToolWithImage(ReplicatedStorage:FindFirstChild("WeaponCasePreviewTools"), itemId)
	if fromPreviewTools then
		return fromPreviewTools
	end

	local fromTools = findMatchingToolWithImage(ReplicatedStorage:FindFirstChild("Tools"), itemId)
	if fromTools then
		return fromTools
	end

	return nil
end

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

local function clearList(container)
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("TextButton") or child:IsA("TextLabel") then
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

local function createItemButton(parent, itemId, amount, actionName)
	local button = Instance.new("TextButton")
	button.AutoButtonColor = true
	button.Size = UDim2.new(1, 0, 0, 30)
	button.BackgroundColor3 = actionName == "Deposit" and Color3.fromRGB(52, 69, 102) or Color3.fromRGB(50, 86, 66)
	button.BorderSizePixel = 0
	button.Text = string.format("%s x%d", InventoryConfig.getDisplayName(itemId), amount)
	button.TextXAlignment = Enum.TextXAlignment.Left
	button.Font = Enum.Font.Gotham
	button.TextSize = 13
	button.TextColor3 = Color3.fromRGB(234, 239, 250)
	button.Parent = parent

	local textPadding = Instance.new("UIPadding")
	textPadding.PaddingLeft = UDim.new(0, 34)
	textPadding.PaddingRight = UDim.new(0, 6)
	textPadding.Parent = button

	local iconImage = resolveItemImage(itemId)
	if iconImage then
		local icon = Instance.new("ImageLabel")
		icon.Name = "ItemIcon"
		icon.BackgroundTransparency = 1
		icon.Size = UDim2.fromOffset(20, 20)
		icon.Position = UDim2.fromOffset(7, 5)
		icon.Image = iconImage
		icon.ScaleType = Enum.ScaleType.Fit
		icon.Parent = button
	elseif not createViewportIcon(button, itemId) then
		local chip = Instance.new("Frame")
		chip.Name = "ItemIconFallback"
		chip.BackgroundColor3 = InventoryConfig.getDropColor(itemId)
		chip.BorderSizePixel = 0
		chip.Size = UDim2.fromOffset(20, 20)
		chip.Position = UDim2.fromOffset(7, 5)
		chip.Parent = button

		local chipCorner = Instance.new("UICorner")
		chipCorner.CornerRadius = UDim.new(0, 4)
		chipCorner.Parent = chip

		local chipText = Instance.new("TextLabel")
		chipText.BackgroundTransparency = 1
		chipText.Size = UDim2.fromScale(1, 1)
		chipText.Text = string.upper(string.sub(InventoryConfig.getDisplayName(itemId), 1, 1))
		chipText.Font = Enum.Font.GothamBold
		chipText.TextSize = 11
		chipText.TextColor3 = Color3.fromRGB(255, 255, 255)
		chipText.Parent = chip
	end

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 6)
	buttonCorner.Parent = button

	button.MouseButton1Click:Connect(function()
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
	end)
end

local function render()
	if not opened then
		return
	end

	clearList(carriedList)
	clearList(safeList)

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
			createItemButton(carriedList, entry.itemId, entry.amount, "Deposit")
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
			createItemButton(safeList, entry.itemId, entry.amount, "Withdraw")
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
	screenGui.Enabled = false
	statusLabel.Text = ""
	actionRemote:FireServer({ action = "CloseSafe" })
end

closeButton.MouseButton1Click:Connect(closeSafeUi)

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
	statusLabel.Text = message

	task.delay(2.8, function()
		if token ~= noticeToken then
			return
		end
		statusLabel.Text = ""
	end)
end)

safeOpenedRemote.OnClientEvent:Connect(function(safeName)
	opened = true
	title.Text = string.format("Safe: %s", tostring(safeName or "Safe"))
	screenGui.Enabled = true

	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok then
		applySnapshot(snapshot)
	else
		render()
	end
end)
