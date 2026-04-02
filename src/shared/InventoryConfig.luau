local InventoryConfig = {}

InventoryConfig.MAX_STACK = 99
InventoryConfig.MAX_CARRIED_TOTAL = 50

InventoryConfig.WeaponCases = {
	common = {
		displayName = "Common Weapon Case",
		rarity = "Common",
		walletPrice = 250,
		developerProductId = nil,
		rewards = {
			{ itemId = "bat", weight = 55 },
			{ itemId = "pipe", weight = 45 },
		},
	},
	rare = {
		displayName = "Rare Weapon Case",
		rarity = "Rare",
		walletPrice = 700,
		developerProductId = nil,
		rewards = {
			{ itemId = "knife", weight = 35 },
			{ itemId = "pipe", weight = 20 },
			{ itemId = "pistol", weight = 30 },
			{ itemId = "ar", weight = 15 },
		},
	},
	legendary = {
		displayName = "Legendary Weapon Case",
		rarity = "Legendary",
		walletPrice = 1800,
		developerProductId = nil,
		rewards = {
			{ itemId = "sniper", weight = 25 },
			{ itemId = "ar", weight = 25 },
			{ itemId = "sword", weight = 20 },
			{ itemId = "shotgun", weight = 20 },
			{ itemId = "knife", weight = 10 },
		},
	},
}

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
	grenade = {
		displayName = "Grenade",
		dropColor = Color3.fromRGB(76, 118, 74),
		itemType = "tool",
		category = "misc",
		maxStack = 6,
		requireFreeSlotForAdd = true,
	},
	pistolammo = {
		displayName = "Pistol Ammo",
		dropColor = Color3.fromRGB(255, 176, 60),
		itemType = "tool",
		category = "ammo",
		maxStack = 200,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "pistol",
	},
	shotgunammo = {
		displayName = "Shotgun Shells",
		dropColor = Color3.fromRGB(220, 80, 40),
		itemType = "tool",
		category = "ammo",
		maxStack = 60,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "shotgun",
	},
	arammo = {
		displayName = "AR Ammo",
		dropColor = Color3.fromRGB(100, 180, 80),
		itemType = "tool",
		category = "ammo",
		maxStack = 180,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "ar",
	},
	sniperAmmo = {
		displayName = "Sniper Rounds",
		dropColor = Color3.fromRGB(140, 200, 230),
		itemType = "tool",
		category = "ammo",
		maxStack = 30,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "sniper",
	},
	pistol = {
		displayName = "Pistol",
		dropColor = Color3.fromRGB(75, 83, 96),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 220,
		baseValue = 650,
		repairCostPerDurability = 2,
	},
	shotgun = {
		displayName = "Shotgun",
		dropColor = Color3.fromRGB(160, 100, 60),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 180,
		baseValue = 900,
		repairCostPerDurability = 3,
	},
	ar = {
		displayName = "Assault Rifle",
		dropColor = Color3.fromRGB(80, 110, 70),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 300,
		baseValue = 1200,
		repairCostPerDurability = 3,
	},
	sniper = {
		displayName = "Sniper Rifle",
		dropColor = Color3.fromRGB(60, 80, 110),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 150,
		baseValue = 1800,
		repairCostPerDurability = 5,
	},
	bat = {
		displayName = "Baseball Bat",
		dropColor = Color3.fromRGB(140, 110, 80),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 180,
		baseValue = 325,
		repairCostPerDurability = 1,
	},
	knife = {
		displayName = "Knife",
		dropColor = Color3.fromRGB(186, 186, 186),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 130,
		baseValue = 260,
		repairCostPerDurability = 1,
	},
	sword = {
		displayName = "Sword",
		dropColor = Color3.fromRGB(176, 201, 220),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 240,
		baseValue = 520,
		repairCostPerDurability = 2,
	},
	pipe = {
		displayName = "Metal Pipe",
		dropColor = Color3.fromRGB(121, 126, 134),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 200,
		baseValue = 360,
		repairCostPerDurability = 1,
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

function InventoryConfig.requiresFreeSlotForAdd(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item then
		return false
	end
	return item.requireFreeSlotForAdd == true
end

function InventoryConfig.isWeaponItem(itemId)
	return InventoryConfig.getCategory(itemId) == "weapon"
end

function InventoryConfig.getWeaponMaxDurability(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item or typeof(item.maxDurability) ~= "number" then
		return 100
	end
	local value = math.floor(item.maxDurability)
	if value < 1 then
		return 1
	end
	return value
end

function InventoryConfig.getWeaponBaseValue(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item or typeof(item.baseValue) ~= "number" then
		return 0
	end
	local value = math.floor(item.baseValue)
	if value < 0 then
		return 0
	end
	return value
end

function InventoryConfig.getWeaponRepairCostPerDurability(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item or typeof(item.repairCostPerDurability) ~= "number" then
		return 1
	end
	local value = math.floor(item.repairCostPerDurability)
	if value < 1 then
		return 1
	end
	return value
end

function InventoryConfig.getWeaponValueForDurability(itemId, durability, maxDurability)
	local baseValue = InventoryConfig.getWeaponBaseValue(itemId)
	if baseValue <= 0 then
		return 0
	end

	local maxDur = maxDurability
	if typeof(maxDur) ~= "number" or maxDur <= 0 then
		maxDur = InventoryConfig.getWeaponMaxDurability(itemId)
	end

	local currentDur = durability
	if typeof(currentDur) ~= "number" then
		currentDur = maxDur
	end
	currentDur = math.clamp(math.floor(currentDur), 0, maxDur)

	if currentDur <= 0 then
		return 0
	end

	return math.floor((baseValue * (currentDur / maxDur)) + 0.5)
end

function InventoryConfig.isWeaponCaseId(caseId)
	return typeof(caseId) == "string" and InventoryConfig.WeaponCases[caseId] ~= nil
end

function InventoryConfig.getWeaponCaseDefinition(caseId)
	if not InventoryConfig.isWeaponCaseId(caseId) then
		return nil
	end
	return InventoryConfig.WeaponCases[caseId]
end

function InventoryConfig.getWeaponCaseDisplayName(caseId)
	local definition = InventoryConfig.getWeaponCaseDefinition(caseId)
	if not definition then
		return caseId
	end
	return definition.displayName
end

function InventoryConfig.getWeaponCaseRarity(caseId)
	local definition = InventoryConfig.getWeaponCaseDefinition(caseId)
	if not definition or typeof(definition.rarity) ~= "string" then
		return "Unknown"
	end
	return definition.rarity
end

function InventoryConfig.getWeaponCaseWalletPrice(caseId)
	local definition = InventoryConfig.getWeaponCaseDefinition(caseId)
	if not definition or typeof(definition.walletPrice) ~= "number" then
		return 0
	end
	return math.max(0, math.floor(definition.walletPrice))
end

function InventoryConfig.getWeaponCaseDeveloperProductId(caseId)
	local definition = InventoryConfig.getWeaponCaseDefinition(caseId)
	if not definition or typeof(definition.developerProductId) ~= "number" then
		return nil
	end
	local value = math.floor(definition.developerProductId)
	if value <= 0 then
		return nil
	end
	return value
end

function InventoryConfig.getWeaponCaseIds()
	local caseIds = {}
	for caseId in pairs(InventoryConfig.WeaponCases) do
		table.insert(caseIds, caseId)
	end
	table.sort(caseIds, function(a, b)
		local order = {
			common = 1,
			rare = 2,
			legendary = 3,
		}
		local aOrder = order[a] or 100
		local bOrder = order[b] or 100
		if aOrder == bOrder then
			return a < b
		end
		return aOrder < bOrder
	end)
	return caseIds
end

function InventoryConfig.rollWeaponCaseReward(caseId, rng)
	local definition = InventoryConfig.getWeaponCaseDefinition(caseId)
	if not definition or typeof(definition.rewards) ~= "table" then
		return nil
	end

	local totalWeight = 0
	for _, reward in ipairs(definition.rewards) do
		if typeof(reward) == "table" and InventoryConfig.isValidItem(reward.itemId) then
			local weight = typeof(reward.weight) == "number" and math.max(0, math.floor(reward.weight)) or 0
			totalWeight += weight
		end
	end

	if totalWeight <= 0 then
		return nil
	end

	local randomSource = rng
	if typeof(randomSource) ~= "Random" then
		randomSource = Random.new()
	end

	local roll = randomSource:NextInteger(1, totalWeight)
	local cursor = 0
	for _, reward in ipairs(definition.rewards) do
		if typeof(reward) == "table" and InventoryConfig.isValidItem(reward.itemId) then
			local weight = typeof(reward.weight) == "number" and math.max(0, math.floor(reward.weight)) or 0
			if weight > 0 then
				cursor += weight
				if roll <= cursor then
					return reward.itemId
				end
			end
		end
	end

	return nil
end

return InventoryConfig
