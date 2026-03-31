local InventoryConfig = {}

InventoryConfig.MAX_STACK = 99
InventoryConfig.MAX_CARRIED_TOTAL = 50

InventoryConfig.Items = {
	cash = {
		displayName = "Cash Bundle",
		dropColor = Color3.fromRGB(94, 190, 73),
		itemType = "resource",
		category = "money",
		maxStack = 99,
	},
	bandage = {
		displayName = "Bandage",
		dropColor = Color3.fromRGB(222, 222, 222),
		itemType = "tool",
		category = "medical",
		maxStack = 20,
		useRule = "heal_or_self_revive",
	},
	pistolammo = {
		displayName = "Pistol Ammo",
		dropColor = Color3.fromRGB(255, 176, 60),
		itemType = "resource",
		isTool = false,
		category = "ammo",
		maxStack = 200,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "pistol",
	},
	bat = {
		displayName = "Baseball Bat",
		dropColor = Color3.fromRGB(140, 110, 80),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
	},
}

local CATEGORY_SORT_ORDER = {
	money = 1,
	medical = 2,
	ammo = 3,
	weapon = 4,
	misc = 5,
}

function InventoryConfig.isValidItem(itemId)
	return InventoryConfig.Items[itemId] ~= nil
end

function InventoryConfig.getDisplayName(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return itemId
	end
	return item.displayName
end

function InventoryConfig.getDropColor(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return Color3.fromRGB(255, 255, 255)
	end
	return item.dropColor
end

function InventoryConfig.usesTool(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return false
	end
	if item.itemType == "resource" then
		return false
	end
	if item.itemType == "tool" then
		return true
	end
	if item.isTool == false then
		return false
	end
	return true
end

function InventoryConfig.getItemType(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return nil
	end
	if item.itemType == "resource" then
		return "resource"
	end
	if item.itemType == "tool" then
		return "tool"
	end
	if item.isTool == false then
		return "resource"
	end
	return "tool"
end

function InventoryConfig.getCategory(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item or typeof(item.category) ~= "string" then
		return "misc"
	end
	return item.category
end

function InventoryConfig.getCategorySortOrder(itemId)
	local category = InventoryConfig.getCategory(itemId)
	return CATEGORY_SORT_ORDER[category] or CATEGORY_SORT_ORDER.misc
end

function InventoryConfig.getMaxStack(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return InventoryConfig.MAX_STACK
	end
	if typeof(item.maxStack) ~= "number" then
		return InventoryConfig.MAX_STACK
	end
	local value = math.floor(item.maxStack)
	if value <= 0 then
		return 1
	end
	if value > InventoryConfig.MAX_STACK then
		return InventoryConfig.MAX_STACK
	end
	return value
end

function InventoryConfig.getUseRule(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item or typeof(item.useRule) ~= "string" then
		return "none"
	end
	return item.useRule
end

function InventoryConfig.getRequiredWeaponItemId(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return nil
	end
	if typeof(item.requiredWeaponItemId) ~= "string" then
		return nil
	end
	return item.requiredWeaponItemId
end

return InventoryConfig
