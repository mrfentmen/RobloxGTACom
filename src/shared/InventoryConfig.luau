local InventoryConfig = {}

InventoryConfig.MAX_STACK = 99
InventoryConfig.MAX_CARRIED_TOTAL = 50

InventoryConfig.Items = {
	cash = {
		displayName = "Cash Bundle",
		dropColor = Color3.fromRGB(94, 190, 73),
	},
	bandage = {
		displayName = "Bandage",
		dropColor = Color3.fromRGB(222, 222, 222),
	},
	pistolammo = {
		displayName = "Pistol Ammo",
		dropColor = Color3.fromRGB(255, 176, 60),
	},
	bat = {
		displayName = "Baseball Bat",
		dropColor = Color3.fromRGB(140, 110, 80),
	},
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

return InventoryConfig
