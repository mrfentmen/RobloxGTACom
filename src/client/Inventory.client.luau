local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local inventoryFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getSnapshotRemote = inventoryFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local actionRemote = inventoryFolder:WaitForChild(InventoryRemotes.Action)
local updatedRemote = inventoryFolder:WaitForChild(InventoryRemotes.Updated)

local refs = {
	gui = nil,
	frame = nil,
	itemsPage = nil,
	vehiclesPage = nil,
	vehiclesList = nil,
	itemFocus = nil,
	itemsList = nil,
	itemTemplate = nil,
	backButton = nil,
	closeButton = nil,
	itemsTabButton = nil,
	vehiclesTabButton = nil,
	equipButton = nil,
	unequipButton = nil,
	dropButton = nil,
	data1 = nil,
	data2 = nil,
	data3 = nil,
}

-- Finds a tab button by name: must be a GuiButton with no ScrollingFrame inside it.
-- This correctly distinguishes tab buttons from page frames that share the same name.
local function findTabButton(root, name)
	if not root then
		return nil
	end

	for _, child in ipairs(root:GetChildren()) do
		if child.Name == name and child:IsA("GuiButton")
			and not child:FindFirstChildWhichIsA("ScrollingFrame", true) then
			return child
		end
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == name and descendant:IsA("GuiButton")
			and not descendant:FindFirstChildWhichIsA("ScrollingFrame", true) then
			return descendant
		end
	end

	return nil
end

local function ensureTopButtonsVisible()
	-- Use stored refs directly; these were resolved via structure-aware lookups
	-- so they always point to the actual tab buttons, never page frames.
	if refs.closeButton and refs.closeButton:IsA("GuiObject") then
		refs.closeButton.Visible = true
	end
	if refs.itemsTabButton and refs.itemsTabButton:IsA("GuiObject") then
		refs.itemsTabButton.Visible = true
	end
	if refs.vehiclesTabButton and refs.vehiclesTabButton:IsA("GuiObject") then
		refs.vehiclesTabButton.Visible = true
	end
end

local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
	equipped = {},
	equippedCount = 0,
	itemImages = {},
	ownedVehicles = {},
}

local selectedItemId = nil
local selectedItemAmount = 0
local itemsBlocker = nil
local cachedToolImagesByItemId = {}
local renderVehicles = nil
local resolveImageId

local MAX_EQUIPPED_TOOL_SLOTS = 4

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

local function getToolImageForItem(itemId)
	if typeof(currentSnapshot.itemImages) == "table" then
		local snapshotImage = currentSnapshot.itemImages[itemId]
		if typeof(snapshotImage) == "string" and snapshotImage ~= "" then
			cachedToolImagesByItemId[itemId] = snapshotImage
			return snapshotImage
		end
	end

	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, child in ipairs(backpack:GetChildren()) do
			if child:IsA("Tool") and inferItemIdFromTool(child) == itemId and child.TextureId ~= "" then
				cachedToolImagesByItemId[itemId] = child.TextureId
				return child.TextureId
			end
		end
	end

	if localPlayer.Character then
		for _, child in ipairs(localPlayer.Character:GetChildren()) do
			if child:IsA("Tool") and inferItemIdFromTool(child) == itemId and child.TextureId ~= "" then
				cachedToolImagesByItemId[itemId] = child.TextureId
				return child.TextureId
			end
		end
	end

	if cachedToolImagesByItemId[itemId] then
		return cachedToolImagesByItemId[itemId]
	end

	return ""
end

local function getFishTemplateImage(itemId)
	if InventoryConfig.getCategory(itemId) ~= "fish" then
		return ""
	end

	local inventoryResources = ReplicatedStorage:FindFirstChild("InventoryResources")
	if not inventoryResources then
		return ""
	end

	local fishTemplate = inventoryResources:FindFirstChild("FishTemplate", true)
	if not fishTemplate then
		return ""
	end

	return resolveImageId(fishTemplate)
end

local function getLiveToolDurability(itemId)
	local function readFromContainer(container)
		if not container then
			return nil
		end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and inferItemIdFromTool(child) == itemId then
				local maxDurability = child:GetAttribute("MaxDurability")
				local durability = child:GetAttribute("Durability")
				if typeof(maxDurability) == "number" and typeof(durability) == "number" and maxDurability > 0 then
					local maxDur = math.max(1, math.floor(maxDurability))
					local current = math.clamp(math.floor(durability), 0, maxDur)
					return {
						durability = current,
						maxDurability = maxDur,
					}
				end
			end
		end
		return nil
	end

	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	local fromBackpack = readFromContainer(backpack)
	if fromBackpack then
		return fromBackpack
	end

	return readFromContainer(localPlayer.Character)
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
		if typeof(key) == "string" and typeof(meta) == "table" then
			if normalizeItemId(key) == normalizedItemId then
				return meta
			end
		end
	end

	return nil
end

local function isTextGuiObject(instance)
	return instance and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox"))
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

local function normalizeAssetId(raw)
	if typeof(raw) ~= "string" then
		return ""
	end
	if raw == "" then
		return ""
	end
	if string.find(raw, "rbxassetid://", 1, true) == 1 then
		return raw
	end
	if tonumber(raw) ~= nil then
		return "rbxassetid://" .. raw
	end
	return raw
end

resolveImageId = function(instance)
	if not instance then
		return ""
	end

	if instance:IsA("Tool") and typeof(instance.TextureId) == "string" and instance.TextureId ~= "" then
		return normalizeAssetId(instance.TextureId)
	end

	if (instance:IsA("ImageLabel") or instance:IsA("ImageButton")) and typeof(instance.Image) == "string" and instance.Image ~= "" then
		return normalizeAssetId(instance.Image)
	end

	for _, descendant in ipairs(instance:GetDescendants()) do
		if descendant:IsA("Decal") or descendant:IsA("Texture") then
			if typeof(descendant.Texture) == "string" and descendant.Texture ~= "" then
				return normalizeAssetId(descendant.Texture)
			end
		elseif descendant:IsA("SpecialMesh") then
			if typeof(descendant.TextureId) == "string" and descendant.TextureId ~= "" then
				return normalizeAssetId(descendant.TextureId)
			end
		elseif descendant:IsA("ImageLabel") or descendant:IsA("ImageButton") then
			if typeof(descendant.Image) == "string" and descendant.Image ~= "" then
				return normalizeAssetId(descendant.Image)
			end
		end
	end

	return ""
end

local function buildFallbackItemTemplate()
	local row = Instance.new("Frame")
	row.Name = "Item"
	row.BackgroundColor3 = Color3.fromRGB(28, 31, 38)
	row.BorderSizePixel = 0
	row.Size = UDim2.new(1, 0, 0, 72)
	row.ClipsDescendants = true

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = row

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(62, 68, 82)
	stroke.Thickness = 1
	stroke.Transparency = 0.15
	stroke.Parent = row

	local image = Instance.new("ImageLabel")
	image.Name = "ItemImage"
	image.BackgroundTransparency = 1
	image.Position = UDim2.new(0, 8, 0, 8)
	image.Size = UDim2.new(0, 56, 0, 56)
	image.ScaleType = Enum.ScaleType.Fit
	image.ImageTransparency = 0
	image.Parent = row

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "ItemName"
	nameLabel.BackgroundTransparency = 1
	nameLabel.Position = UDim2.new(0, 72, 0, 10)
	nameLabel.Size = UDim2.new(1, -160, 0, 24)
	nameLabel.Font = Enum.Font.GothamSemibold
	nameLabel.TextColor3 = Color3.fromRGB(245, 247, 250)
	nameLabel.TextSize = 18
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.Text = "Item"
	nameLabel.Parent = row

	local amountLabel = Instance.new("TextLabel")
	amountLabel.Name = "Amount"
	amountLabel.BackgroundTransparency = 1
	amountLabel.Position = UDim2.new(0, 72, 0, 36)
	amountLabel.Size = UDim2.new(0, 120, 0, 18)
	amountLabel.Font = Enum.Font.Gotham
	amountLabel.TextColor3 = Color3.fromRGB(180, 186, 198)
	amountLabel.TextSize = 14
	amountLabel.TextXAlignment = Enum.TextXAlignment.Left
	amountLabel.Text = "x1"
	amountLabel.Parent = row

	local durability = Instance.new("Frame")
	durability.Name = "Durability"
	durability.BackgroundTransparency = 1
	durability.Position = UDim2.new(1, -72, 0, 14)
	durability.Size = UDim2.new(0, 56, 0, 10)
	durability.Parent = row

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = Color3.fromRGB(92, 208, 120)
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = durability

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	local deadImage = Instance.new("Frame")
	deadImage.Name = "deadItem"
	deadImage.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	deadImage.BackgroundTransparency = 0.45
	deadImage.BorderSizePixel = 0
	deadImage.Size = UDim2.fromScale(1, 1)
	deadImage.Visible = false
	deadImage.Parent = row

	return row
end

local function toTitleCase(raw)
	if typeof(raw) ~= "string" or raw == "" then
		return "Misc"
	end
	return string.upper(string.sub(raw, 1, 1)) .. string.sub(raw, 2)
end

local function findNamedTextObject(root, names)
	local found = findAnyDescendantByNames(root, names)
	if isTextGuiObject(found) then
		return found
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

local function findInventoryGui()
	for _, tagged in ipairs(CollectionService:GetTagged("Inventory")) do
		if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("Frame")) then
			return tagged
		end
	end

	local named = playerGui:FindFirstChild("Inventory", true)
	if named and (named:IsA("ScreenGui") or named:IsA("Frame")) then
		return named
	end

	return nil
end

local function clearItemRows()
	if not refs.itemsList then
		return
	end

	for _, child in ipairs(refs.itemsList:GetChildren()) do
		if child == refs.itemTemplate then
			continue
		end
		if child:IsA("UIGridLayout") or child:IsA("UIListLayout") or child:IsA("UIPadding") then
			continue
		end
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	-- Reset blocker so it gets re-parented correctly after row rebuild
	if itemsBlocker and (not itemsBlocker.Parent) then
		itemsBlocker = nil
	end
end

local function setItemsHomeInteractable(enabled)
	if refs.itemsList and refs.itemsList:IsA("ScrollingFrame") then
		refs.itemsList.ScrollingEnabled = enabled
	end

	-- Create/destroy a transparent blocker frame that sits over the items list
	-- to swallow input when ItemFocus is open. InputTransparent is not valid on Frame.
	if not enabled then
		if not itemsBlocker and refs.itemsPage then
			itemsBlocker = Instance.new("Frame")
			itemsBlocker.Name = "_ItemsBlocker"
			itemsBlocker.BackgroundTransparency = 1
			itemsBlocker.Size = UDim2.fromScale(1, 1)
			itemsBlocker.Position = UDim2.fromScale(0, 0)
			itemsBlocker.ZIndex = 100
			itemsBlocker.Parent = refs.itemsPage
		end
	else
		if itemsBlocker then
			itemsBlocker:Destroy()
			itemsBlocker = nil
		end
	end
end

local function hideBackButton()
	-- Hide via ref
	if refs.backButton and refs.backButton:IsA("GuiObject") then
		refs.backButton.Visible = false
	end
	-- Also hide by tag as a hard guarantee
	for _, tagged in ipairs(CollectionService:GetTagged("InventoryBackButton")) do
		tagged.Visible = false
	end
end

local function setExclusivePanel(panelName)
	if refs.itemsPage and refs.itemsPage:IsA("GuiObject") then
		refs.itemsPage.Visible = (panelName == "items")
	end
	if refs.itemFocus and refs.itemFocus:IsA("GuiObject") then
		refs.itemFocus.Visible = (panelName == "focus")
	end
	if refs.vehiclesPage and refs.vehiclesPage:IsA("GuiObject") then
		refs.vehiclesPage.Visible = (panelName == "vehicles")
	end
end

local function setItemsHome()
	setExclusivePanel("items")
	setItemsHomeInteractable(true)
	hideBackButton()
	ensureTopButtonsVisible()
end

local function setVehiclesHome()
	setExclusivePanel("vehicles")
	setItemsHomeInteractable(false)
	hideBackButton()
	ensureTopButtonsVisible()
	if renderVehicles then
		renderVehicles()
	end
end

local function showItemFocus()
	setExclusivePanel("focus")
	setItemsHomeInteractable(false)
	if refs.backButton and refs.backButton:IsA("GuiObject") then
		refs.backButton.Visible = true
		refs.backButton.ZIndex = math.max(refs.backButton.ZIndex, 20)
	end
	ensureTopButtonsVisible()
end

local function applyItemVisuals(root, itemId, ratio, durability)
	if not root then
		return
	end

	local durabilityRoot = findAnyDescendantByNames(root, { "Durability" })
	local durabilityFill = durabilityRoot and findAnyDescendantByNames(durabilityRoot, { "Fill" }) or nil
	if durabilityFill and durabilityFill:IsA("GuiObject") then
		local clamped = math.clamp(ratio, 0, 1)
		-- Match WeaponDurabilityHud: left edge is 0%, right edge is 100%.
		durabilityFill.AnchorPoint = Vector2.new(0, durabilityFill.AnchorPoint.Y)
		durabilityFill.Position = UDim2.new(0, durabilityFill.Position.X.Offset, durabilityFill.Position.Y.Scale, durabilityFill.Position.Y.Offset)
		durabilityFill.Size = UDim2.fromScale(clamped, 1)
	end

	local imageRoot = findAnyDescendantByNames(root, { "ItemBG", "ItemBg", "ItemFrame" }) or root
	local liveImage = findAnyDescendantByNames(imageRoot, { "ItemImage", "itemImage", "Image", "Icon", "Thumbnail", "FishImage" })
	if not liveImage then
		liveImage = findAnyDescendantByNames(root, { "ItemImage", "itemImage", "Image", "Icon", "Thumbnail", "FishImage" })
	end
	if not liveImage then
		liveImage = findFirstImageGuiObject(imageRoot)
	end
	if not liveImage then
		liveImage = findFirstImageGuiObject(root)
	end
	local deadImage = findAnyDescendantByNames(imageRoot, { "deadItem", "DeadItem", "deaditem" })
	if not deadImage then
		deadImage = findAnyDescendantByNames(root, { "deadItem", "DeadItem", "deaditem" })
	end
	local category = InventoryConfig.getCategory(itemId)
	local imageId = ""
	if category == "fish" then
		imageId = getFishTemplateImage(itemId)
	end
	if imageId == "" then
		imageId = InventoryConfig.getImage(itemId)
	end
	if imageId == "" then
		imageId = getToolImageForItem(itemId)
	end
	if category == "fish" then
		if imageId == "" then
			warn(string.format("[InventoryUI] Fish image missing for %s: no imageId resolved", tostring(itemId)))
		elseif not liveImage then
			warn(string.format("[InventoryUI] Fish image target missing for %s: expected ItemImage under item template", tostring(itemId)))
		elseif not (liveImage:IsA("ImageLabel") or liveImage:IsA("ImageButton")) then
			warn(string.format("[InventoryUI] Fish image target for %s is %s (%s), not an ImageLabel/ImageButton", tostring(itemId), liveImage.Name, liveImage.ClassName))
		end
	end
	if liveImage and (liveImage:IsA("ImageLabel") or liveImage:IsA("ImageButton")) then
		if imageId ~= "" then
			liveImage.Image = imageId
			liveImage.ImageTransparency = 0
			liveImage.Visible = true
		end
	end

	if durability <= 0 then
		if deadImage and deadImage:IsA("GuiObject") then
			if liveImage and liveImage:IsA("GuiObject") and deadImage.ZIndex <= liveImage.ZIndex then
				deadImage.ZIndex = liveImage.ZIndex + 1
			end
			deadImage.Visible = true
		end
	else
		if deadImage and deadImage:IsA("GuiObject") then
			deadImage.Visible = false
		end
	end
end

local function populateItemFocus(itemId, amount, ratio, durability, maxDurability)
	if not refs.itemFocus or not refs.itemFocus:IsA("GuiObject") then
		return
	end

	local itemText = findNamedTextObject(refs.itemFocus, { "Item", "ItemName", "Name", "Title" })
	if itemText then
		itemText.Text = string.format("%s x%d", InventoryConfig.getDisplayName(itemId), amount)
	end

	local amountText = findNamedTextObject(refs.itemFocus, { "Amount", "Count" })
	if amountText and amountText ~= itemText then
		amountText.Text = tostring(amount)
	end

	local category = InventoryConfig.getCategory(itemId)
	local profile = WEAPON_STAT_HINTS[itemId]
	local damageValue = profile and tostring(profile.damage) or "N/A"
	local rangeValue = profile and tostring(profile.range) or "N/A"

	if refs.data1 and isTextGuiObject(refs.data1) then
		refs.data1.Text = "- Damage: " .. damageValue
	end
	if refs.data2 and isTextGuiObject(refs.data2) then
		refs.data2.Text = "- Range: " .. rangeValue
	end
	if refs.data3 and isTextGuiObject(refs.data3) then
		refs.data3.Text = string.format("- Type: %s  |  Health: %d/%d", toTitleCase(category), durability, math.max(1, maxDurability))
	end

	applyItemVisuals(refs.itemFocus, itemId, ratio, durability)
end

local function getDurabilityRatio(itemId)
	-- Prefer live tool durability so UI reflects wear immediately while open.
	local meta = getLiveToolDurability(itemId)
	if typeof(meta) ~= "table" then
		meta = getSnapshotMetaForItem(itemId)
	end
	if typeof(meta) ~= "table" then
		return 1, 1, 1
	end

	local maxDurability = typeof(meta.maxDurability) == "number" and meta.maxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
	maxDurability = math.max(1, math.floor(maxDurability))

	local durability = typeof(meta.durability) == "number" and meta.durability or maxDurability
	durability = math.clamp(math.floor(durability), 0, maxDurability)

	local ratio = durability / maxDurability
	return ratio, durability, maxDurability
end

local function isItemEquipped(itemId)
	-- Trust the server snapshot exclusively; the live-tool fallback caused a
	-- race condition where the backpack hadn't replicated the removal yet.
	return typeof(currentSnapshot.equipped) == "table" and currentSnapshot.equipped[itemId] == true
end

local function getEquippedCount()
	if typeof(currentSnapshot.equippedCount) == "number" then
		return math.max(0, math.floor(currentSnapshot.equippedCount))
	end
	local count = 0
	if typeof(currentSnapshot.equipped) == "table" then
		for _, flag in pairs(currentSnapshot.equipped) do
			if flag == true then
				count += 1
			end
		end
	end
	return count
end

local function updateItemFocusButtons(itemId)
	local equipped = isItemEquipped(itemId)
	local equippedCount = getEquippedCount()
	local isFish = InventoryConfig.getCategory(itemId) == "fish"

	if refs.equipButton and refs.equipButton:IsA("GuiObject") then
		refs.equipButton.Visible = (not isFish) and (not equipped)
	end
	if refs.unequipButton and refs.unequipButton:IsA("GuiObject") then
		refs.unequipButton.Visible = (not isFish) and equipped
	end

	if refs.equipButton and refs.equipButton:IsA("GuiButton") then
		local canEquip = (not isFish) and (not equipped) and (equippedCount < MAX_EQUIPPED_TOOL_SLOTS)
		refs.equipButton.Active = canEquip
		refs.equipButton.AutoButtonColor = canEquip
		if refs.equipButton:IsA("TextButton") then
			refs.equipButton.Text = canEquip and "Equip" or "Unequip First"
		end
	end

	if refs.unequipButton and refs.unequipButton:IsA("GuiButton") then
		refs.unequipButton.Active = equipped
		refs.unequipButton.AutoButtonColor = equipped
	end
end

local function setInventoryVisible(visible)
	if refs.gui and refs.gui:IsA("ScreenGui") then
		refs.gui.Enabled = visible
	elseif refs.gui and refs.gui:IsA("GuiObject") then
		refs.gui.Visible = visible
	end
end

local function wireItemRowClick(row, itemId, amount)
	local function onSelect()
		selectedItemId = itemId
		selectedItemAmount = amount
		-- Always re-read durability at click time so ItemFocus shows live value.
		local ratio, durability, maxDurability = getDurabilityRatio(itemId)
		populateItemFocus(itemId, amount, ratio, durability, maxDurability)
		updateItemFocusButtons(itemId)
		showItemFocus()
	end

	if row:IsA("GuiButton") then
		row.Activated:Connect(onSelect)
		return
	end

	local rowButton = row:FindFirstChildWhichIsA("GuiButton", true)
	if rowButton then
		rowButton.Activated:Connect(onSelect)
		return
	end

	if row:IsA("GuiObject") then
		row.Active = true
		row.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				onSelect()
			end
		end)
	end
end

local function renderItems()
	if not refs.itemsList then
		return
	end

	local template = refs.itemTemplate
	if not template then
		template = buildFallbackItemTemplate()
		refs.itemTemplate = template
	end
	if not template then
		return
	end

	template.Visible = false
	clearItemRows()

	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 then
			local row = template:Clone()
			row.Visible = true
			row.Name = "Item_" .. itemId
			row.Parent = refs.itemsList

			local itemText = findNamedTextObject(row, { "Item", "ItemName", "Name", "Title" })
			if itemText then
				itemText.Text = string.format("%s x%d", InventoryConfig.getDisplayName(itemId), amount)
			end

			local amountText = findNamedTextObject(row, { "Amount", "Count" })
			if amountText and amountText ~= itemText then
				amountText.Text = tostring(amount)
			end

			local ratio, durability, _ = getDurabilityRatio(itemId)
			applyItemVisuals(row, itemId, ratio, durability)

			wireItemRowClick(row, itemId, amount)
		end
	end

	if selectedItemId and refs.itemFocus and refs.itemFocus:IsA("GuiObject") and refs.itemFocus.Visible then
		local carriedAmount = currentSnapshot.carried and currentSnapshot.carried[selectedItemId] or 0
		if carriedAmount and carriedAmount > 0 then
			selectedItemAmount = carriedAmount
			local ratio, durability, maxDurability = getDurabilityRatio(selectedItemId)
			populateItemFocus(selectedItemId, carriedAmount, ratio, durability, maxDurability)
			updateItemFocusButtons(selectedItemId)
		else
			refs.itemFocus.Visible = false
			if refs.backButton and refs.backButton:IsA("GuiObject") then
				refs.backButton.Visible = false
			end
			selectedItemId = nil
			selectedItemAmount = 0
		end
	end
end

local function applySnapshot(snapshot)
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
		equipped = typeof(snapshot.equipped) == "table" and snapshot.equipped or {},
		equippedCount = typeof(snapshot.equippedCount) == "number" and snapshot.equippedCount or 0,
		itemImages = typeof(snapshot.itemImages) == "table" and snapshot.itemImages or {},
		ownedVehicles = typeof(snapshot.ownedVehicles) == "table" and snapshot.ownedVehicles or {},
	}

	for itemId, imageId in pairs(currentSnapshot.itemImages) do
		if typeof(itemId) == "string" and typeof(imageId) == "string" and imageId ~= "" then
			cachedToolImagesByItemId[itemId] = imageId
		end
	end

	renderItems()
	renderVehicles()
end

local function bindInventoryGui(gui)
	refs.gui = gui
	refs.frame = gui:IsA("ScreenGui") and gui:FindFirstChild("Frame") or gui
	if not refs.frame then
		return false
	end

	refs.itemsPage = nil
	refs.vehiclesPage = nil
	refs.itemsPage = findPageContainer(refs.frame, "Items")
	refs.vehiclesPage = findPageContainer(refs.frame, "Vehicles")

	refs.itemFocus = findAnyDescendantByNames(refs.frame, { "ItemFocus" })
	refs.equipButton = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Equip" }) or nil
	refs.unequipButton = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "UnEquip", "Unequip" }) or nil
	refs.dropButton = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Drop" }) or nil
	refs.data1 = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Data1" }) or nil
	refs.data2 = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Data2" }) or nil
	refs.data3 = refs.itemFocus and findAnyDescendantByNames(refs.itemFocus, { "Data3" }) or nil
	refs.itemsList = refs.itemsPage and findAnyDescendantByNames(refs.itemsPage, { "ScrollingFrame" }) or nil
	refs.itemTemplate = refs.itemsList and findAnyDescendantByNames(refs.itemsList, { "Item" }) or nil

	-- BackButton resolved via tag for reliable lookup when name is shared
	refs.backButton = nil
	for _, tagged in ipairs(CollectionService:GetTagged("InventoryBackButton")) do
		if tagged:IsDescendantOf(refs.frame) then
			refs.backButton = tagged
			break
		end
	end
	if not refs.backButton then
		refs.backButton = findAnyDescendantByNames(refs.frame, { "BackButton" })
	end

	refs.closeButton = findAnyDescendantByNames(refs.frame, { "CloseButton" })

	refs.itemsTabButton = findTabButton(refs.frame, "Items")
	-- Vehicles tab button is named VehiclesButton to avoid collision with page frame named Vehicles
	refs.vehiclesTabButton = findAnyDescendantByNames(refs.frame, { "VehiclesButton" })
	if not refs.vehiclesTabButton then
		refs.vehiclesTabButton = findTabButton(refs.frame, "Vehicles")
	end

	if refs.closeButton and refs.closeButton:IsA("GuiButton") then
		refs.closeButton.Activated:Connect(function()
			setInventoryVisible(false)
			setItemsHome()
		end)
	end

	if refs.backButton and refs.backButton:IsA("GuiButton") then
		refs.backButton.Activated:Connect(setItemsHome)
	end
	hideBackButton()

	if refs.itemsTabButton then
		refs.itemsTabButton.Activated:Connect(setItemsHome)
	end
	if refs.vehiclesTabButton then
		refs.vehiclesTabButton.Activated:Connect(setVehiclesHome)
	end

	if refs.equipButton and refs.equipButton:IsA("GuiButton") then
		refs.equipButton.Activated:Connect(function()
			if not selectedItemId then
				return
			end
			actionRemote:FireServer({
				action = "EquipItem",
				itemId = selectedItemId,
				amount = 1,
			})
		end)
	end

	if refs.unequipButton and refs.unequipButton:IsA("GuiButton") then
		refs.unequipButton.Activated:Connect(function()
			if not selectedItemId then
				return
			end
			local unequipAmount = 1
			if InventoryConfig.getCategory(selectedItemId) == "ammo" then
				unequipAmount = math.max(1, math.floor(currentSnapshot.carried and currentSnapshot.carried[selectedItemId] or 0))
			end
			actionRemote:FireServer({
				action = "UnequipItem",
				itemId = selectedItemId,
				amount = unequipAmount,
			})
		end)
	end

	if refs.dropButton and refs.dropButton:IsA("GuiButton") then
		refs.dropButton.Activated:Connect(function()
			if not selectedItemId then
				return
			end
			local dropAmount = 1
			if InventoryConfig.getCategory(selectedItemId) == "ammo" then
				dropAmount = math.max(1, math.floor(currentSnapshot.carried and currentSnapshot.carried[selectedItemId] or 0))
			end
			actionRemote:FireServer({
				action = "DropItem",
				itemId = selectedItemId,
				amount = dropAmount,
			})
		end)
	end

	ensureTopButtonsVisible()

	if gui:IsA("ScreenGui") then
		gui:GetPropertyChangedSignal("Enabled"):Connect(function()
			if gui.Enabled then
				setItemsHome()
				renderItems()
			end
		end)
	elseif gui:IsA("GuiObject") then
		gui:GetPropertyChangedSignal("Visible"):Connect(function()
			if gui.Visible then
				setItemsHome()
				renderItems()
			end
		end)
	end

	setItemsHome()
	return true
end

local function bootstrap()
	local gui = findInventoryGui()
	if not gui then
		for _ = 1, 20 do
			task.wait(0.2)
			gui = findInventoryGui()
			if gui then
				break
			end
		end
	end

	if not gui then
		warn("[InventoryUI] Inventory GUI not found (tag/name = Inventory)")
		return
	end

	if not bindInventoryGui(gui) then
		warn("[InventoryUI] Failed to bind Inventory GUI refs")
		return
	end

	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok then
		applySnapshot(snapshot)
	end
end

updatedRemote.OnClientEvent:Connect(applySnapshot)

localPlayer.CharacterAdded:Connect(function()
	task.wait()
	bootstrap()
end)

if localPlayer.Character then
	task.defer(bootstrap)
end

-- ── StartMenu "Items" button wiring ──────────────────────────────────────────
-- Opens the Inventory GUI directly to the Items home tab when the player
-- clicks the "Items" button inside GUIHUD sections (Frame/Bottom/Right/Top).
local startMenuButtonConnections = setmetatable({}, { __mode = "k" })

local function bindStartMenuItemsButton()
	local guiHud = playerGui:WaitForChild("GUIHUD")
	if guiHud:IsA("ScreenGui") then
		guiHud.ResetOnSpawn = false
	end
	local function findInHudSections(targetName)
		local sections = {
			guiHud,
			guiHud:FindFirstChild("Frame"),
			guiHud:FindFirstChild("Bottom"),
			guiHud:FindFirstChild("Right"),
			guiHud:FindFirstChild("Top"),
		}

		for _, section in ipairs(sections) do
			if section and section.Name == targetName then
				return section
			end
			if section then
				local direct = section:FindFirstChild(targetName)
				if direct then
					return direct
				end
			end
		end

		for _, section in ipairs(sections) do
			if section then
				local found = section:FindFirstChild(targetName, true)
				if found then
					return found
				end
			end
		end

		return nil
	end

	local startMenu = findInHudSections("StartMenu")

	if not (startMenu and startMenu:IsA("GuiObject")) then
		warn("[InventoryUI] StartMenu not found in GUIHUD sections — Items button not wired")
		return false
	end

	local itemsButton = startMenu:FindFirstChild("Items")
	if not (itemsButton and (itemsButton:IsA("TextButton") or itemsButton:IsA("ImageButton"))) then
		warn("[InventoryUI] Items button not found under StartMenu")
		return false
	end

	if startMenuButtonConnections[itemsButton] then
		return true
	end
	startMenuButtonConnections[itemsButton] = itemsButton.MouseButton1Click:Connect(function()
		local gui = findInventoryGui()
		if not gui then
			warn("[InventoryUI] Inventory GUI not found (tag/name = Inventory)")
			return
		end
		-- Show the GUI
		if gui:IsA("ScreenGui") then
			gui.Enabled = true
		elseif gui:IsA("GuiObject") then
			gui.Visible = true
		end
		-- Navigate to Items home tab
		setItemsHome()
		startMenu.Visible = false
		print("[InventoryUI] Items button opened Inventory on Items home")
	end)
	itemsButton.Destroying:Connect(function()
		local existing = startMenuButtonConnections[itemsButton]
		if existing then
			existing:Disconnect()
			startMenuButtonConnections[itemsButton] = nil
		end
	end)
	return true
end

task.spawn(function()
	if not localPlayer.Character then
		localPlayer.CharacterAdded:Wait()
	end
	task.wait()
	bindStartMenuItemsButton()
end)

localPlayer.CharacterAdded:Connect(function()
	task.defer(bindStartMenuItemsButton)
end)

playerGui.ChildAdded:Connect(function(child)
	if child.Name == "GUIHUD" then
		task.defer(bindStartMenuItemsButton)
	end
end)

local function ensureVehiclesList()
	if refs.vehiclesList and refs.vehiclesList.Parent then
		return refs.vehiclesList
	end

	if not refs.vehiclesPage then
		return nil
	end

	local existingList = refs.vehiclesPage:FindFirstChildWhichIsA("ScrollingFrame")
		or findAnyDescendantByNames(refs.vehiclesPage, { "ScrollingFrame", "VehiclesList", "List" })
	if existingList and existingList:IsA("ScrollingFrame") then
		refs.vehiclesList = existingList
		return refs.vehiclesList
	end

	return nil
end

local function getVehicleItemTemplate()
	local list = ensureVehiclesList()
	if not list then return nil end
	local namedTemplate = findAnyDescendantByNames(list, { "Item", "VehicleItem", "SpawnVehicle", "VehicleRow" })
	if namedTemplate and namedTemplate:IsA("GuiObject") and namedTemplate.Parent == list then
		return namedTemplate
	end
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("GuiObject") and findAnyDescendantByNames(child, { "SpawnVehicle", "Spawn", "Respawn" }) then
			return child
		end
	end
	return nil
end

local function clearVehiclesList()
	local list = ensureVehiclesList()
	if not list then return end
	local template = getVehicleItemTemplate()
	for _, child in ipairs(list:GetChildren()) do
		if child ~= template and child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

renderVehicles = function()
	local list = ensureVehiclesList()
	if not list then return end

	local template = getVehicleItemTemplate()
	if not template then return end
	template.Visible = false

	clearVehiclesList()

	local vehicles = currentSnapshot.ownedVehicles
	if typeof(vehicles) ~= "table" then vehicles = {} end

	if #vehicles == 0 then
		return
	end

	for _, vehicle in ipairs(vehicles) do
		if typeof(vehicle) == "table" then
			local row = template:Clone()
			row.Name = "VehicleRow_" .. tostring(vehicle.templateName or "")
			row.Visible = true

			-- Vehicle name label (ItemName if present, else any direct TextLabel)
			local nameLabel = findAnyDescendantByNames(row, { "ItemName", "Name", "VehicleName" }) or row:FindFirstChildWhichIsA("TextLabel", true)
			if nameLabel then
				nameLabel.Text = tostring(vehicle.displayName or vehicle.templateName or "Vehicle")
			end

			-- Spawn button
			local spawnBtn = findAnyDescendantByNames(row, { "SpawnVehicle", "Spawn", "Respawn" })
			if spawnBtn then
				local btnLabel = spawnBtn:FindFirstChildWhichIsA("TextLabel")
				if btnLabel then btnLabel.Text = "Respawn" end
				local function requestVehicleSpawn()
					actionRemote:FireServer({
						action = "CallVehicle",
						vehicleId = vehicle.vehicleId,
						templateName = vehicle.templateName,
					})
				end

				local clickable = nil
				if spawnBtn:IsA("GuiButton") then
					clickable = spawnBtn
				else
					clickable = spawnBtn:FindFirstChildWhichIsA("GuiButton", true)
				end

				if clickable then
					clickable.Activated:Connect(requestVehicleSpawn)
				elseif spawnBtn:IsA("GuiObject") then
					spawnBtn.Active = true
					spawnBtn.InputBegan:Connect(function(input)
						if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
							requestVehicleSpawn()
						end
					end)
				end
			end

			row.Parent = list
		end
	end
end