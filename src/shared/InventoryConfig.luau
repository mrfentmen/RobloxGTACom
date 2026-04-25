local InventoryConfig = {}

InventoryConfig.MAX_STACK = 99
InventoryConfig.MAX_CARRIED_TOTAL = 50

InventoryConfig.WeaponCases = {
	streetcase = {
		displayName = "Street Case",
		rarity = "Common",
		walletPrice = 625,
		developerProductId = nil,
		rewards = {
			{ itemId = "sandal", weight = 40 },
			{ itemId = "glock",  weight = 35 },
			{ itemId = "uzi",    weight = 25 },
		},
	},
	gangcase = {
		displayName = "Gang Case",
		rarity = "Uncommon",
		walletPrice = 1875,
		developerProductId = nil,
		rewards = {
			{ itemId = "bat",  weight = 35 },
			{ itemId = "mp5",  weight = 35 },
			{ itemId = "tec9", weight = 30 },
			{ itemId = "hammer", weight = 40 },
		},
	},
	tacticalcase = {
		displayName = "Tactical Case",
		rarity = "Rare",
		walletPrice = 5000,
		developerProductId = nil,
		rewards = {
			{ itemId = "revolver", weight = 30 },
			{ itemId = "pump",     weight = 30 },
			{ itemId = "m4a1",     weight = 25 },
			{ itemId = "scarl",    weight = 15 },
		},
	},
	crimeordcase = {
		displayName = "Crime Lord Case",
		rarity = "Epic",
		walletPrice = 12500,
		developerProductId = nil,
		rewards = {
			{ itemId = "ak47",        weight = 40 },
			{ itemId = "deserteagle", weight = 35 },
			{ itemId = "sniper",      weight = 25 },
		},
	},
	viparsenacase = {
		displayName = "VIP Arsenal Case",
		rarity = "Legendary",
		walletPrice = 31250,
		developerProductId = nil,
		rewards = {
			{ itemId = "silencedpistol", weight = 40 },
			{ itemId = "doublebarrel",   weight = 35 },
			{ itemId = "rpg",            weight = 25 },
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
	bodyarmor = {
		displayName = "Body Armor",
		dropColor = Color3.fromRGB(52, 136, 255),
		itemType = "resource",
		category = "armor",
		maxStack = 5,
		useRule = "restore_shield",
		baseValue = 1200,
	},
	lockpick = {
		displayName = "Lockpick",
		dropColor = Color3.fromRGB(197, 179, 123),
		itemType = "tool",
		category = "burglary",
		maxStack = 20,
		baseValue = 120,
	},
	hackchip = {
		displayName = "Hack Chip",
		dropColor = Color3.fromRGB(84, 196, 220),
		itemType = "tool",
		category = "hacking",
		maxStack = 10,
		baseValue = 2500,
	},
	signalbooster = {
		displayName = "Signal Booster",
		dropColor = Color3.fromRGB(72, 166, 199),
		itemType = "tool",
		category = "hacking",
		maxStack = 10,
		baseValue = 5000,
	},
	decryptor = {
		displayName = "Decryptor",
		dropColor = Color3.fromRGB(64, 144, 186),
		itemType = "tool",
		category = "hacking",
		maxStack = 10,
		baseValue = 9000,
	},
	quantumspike = {
		displayName = "Quantum Spike",
		dropColor = Color3.fromRGB(56, 120, 170),
		itemType = "tool",
		category = "hacking",
		maxStack = 10,
		baseValue = 15000,
	},
	ultimatedeck = {
		displayName = "Ultimate Deck",
		dropColor = Color3.fromRGB(40, 92, 148),
		itemType = "tool",
		category = "hacking",
		maxStack = 10,
		baseValue = 25000,
	},
	fishingrod_basic = {
		displayName = "Basic Rod",
		dropColor = Color3.fromRGB(135, 104, 78),
		itemType = "tool",
		category = "fishing",
		maxStack = 1,
		baseValue = 350,
	},
	fishingrod_2 = {
		displayName = "Rod II",
		dropColor = Color3.fromRGB(147, 119, 89),
		itemType = "tool",
		category = "fishing",
		maxStack = 1,
		baseValue = 900,
	},
	fishingrod_3 = {
		displayName = "Rod III",
		dropColor = Color3.fromRGB(157, 130, 98),
		itemType = "tool",
		category = "fishing",
		maxStack = 1,
		baseValue = 1700,
	},
	fishingrod_4 = {
		displayName = "Rod IV",
		dropColor = Color3.fromRGB(169, 143, 108),
		itemType = "tool",
		category = "fishing",
		maxStack = 1,
		baseValue = 2900,
	},
	fishingrod_ultimate = {
		displayName = "Ultimate Rod",
		dropColor = Color3.fromRGB(196, 166, 123),
		itemType = "tool",
		category = "fishing",
		maxStack = 1,
		baseValue = 4600,
	},
	fish_small = {
		displayName = "Small Fish",
		dropColor = Color3.fromRGB(94, 154, 206),
		itemType = "resource",
		category = "fish",
		maxStack = 99,
		baseValue = 20,
	},
	fish_medium = {
		displayName = "Medium Fish",
		dropColor = Color3.fromRGB(85, 141, 188),
		itemType = "resource",
		category = "fish",
		maxStack = 99,
		baseValue = 35,
	},
	fish_big = {
		displayName = "Big Fish",
		dropColor = Color3.fromRGB(76, 128, 168),
		itemType = "resource",
		category = "fish",
		maxStack = 99,
		baseValue = 75,
	},
	fish_rare = {
		displayName = "Rare Fish",
		dropColor = Color3.fromRGB(114, 109, 211),
		itemType = "resource",
		category = "fish",
		maxStack = 99,
		baseValue = 150,
	},
	fish_golden = {
		displayName = "Golden Fish",
		dropColor = Color3.fromRGB(228, 186, 64),
		itemType = "resource",
		category = "fish",
		maxStack = 99,
		baseValue = 450,
	},
	fish_mythical = {
		displayName = "Mythical Fish",
		dropColor = Color3.fromRGB(184, 94, 238),
		itemType = "resource",
		category = "fish",
		maxStack = 99,
		baseValue = 1000,
	},
	pistolammo = {
		displayName = "9mm Ammo",
		dropColor = Color3.fromRGB(255, 176, 60),
		itemType = "tool",
		category = "ammo",
		maxStack = 50,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "pistol",
		requiredWeaponItemIds = {"pistol", "glock", "deserteagle", "revolver", "m1911", "silencedpistol"},
		baseValue = 450,
	},
	shotgunammo = {
		displayName = "12 Gauge Shells",
		dropColor = Color3.fromRGB(220, 80, 40),
		itemType = "tool",
		category = "ammo",
		maxStack = 50,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "shotgun",
		requiredWeaponItemIds = {"shotgun", "pump", "tactical", "doublebarrel"},
		baseValue = 600,
	},
	smgammo = {
		displayName = "SMG Ammo",
		dropColor = Color3.fromRGB(180, 150, 60),
		itemType = "tool",
		category = "ammo",
		maxStack = 50,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemIds = {"uzi", "mp5", "tec9"},
		baseValue = 450,
	},
	rifleammo = {
		displayName = "Rifle Ammo",
		dropColor = Color3.fromRGB(100, 180, 80),
		itemType = "tool",
		category = "ammo",
		maxStack = 50,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemIds = {"m4a1", "ak47", "scarl"},
		baseValue = 750,
	},
	explosiveammo = {
		displayName = "RPG Rocket",
		dropColor = Color3.fromRGB(200, 100, 50),
		itemType = "tool",
		category = "ammo",
		maxStack = 10,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemIds = {"grenade", "molotov", "brick", "rpg"},
		baseValue = 3000,
	},
	sniperAmmo = {
		displayName = "Sniper Rounds",
		dropColor = Color3.fromRGB(140, 200, 230),
		itemType = "tool",
		category = "ammo",
		maxStack = 50,
		requireFreeSlotForAdd = true,
		useRule = "requires_equipped_weapon",
		requiredWeaponItemId = "sniper",
		baseValue = 900,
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
	glock = {
		displayName = "Glock",
		dropColor = Color3.fromRGB(70, 80, 95),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 200,
		baseValue = 600,
		repairCostPerDurability = 2,
	},
	deserteagle = {
		displayName = "Desert Eagle",
		dropColor = Color3.fromRGB(220, 150, 60),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 250,
		baseValue = 1200,
		repairCostPerDurability = 3,
	},
	revolver = {
		displayName = "Revolver",
		dropColor = Color3.fromRGB(100, 100, 130),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 240,
		baseValue = 1000,
		repairCostPerDurability = 3,
	},
	m1911 = {
		displayName = "M1911",
		dropColor = Color3.fromRGB(139, 90, 43),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 220,
		baseValue = 800,
		repairCostPerDurability = 2,
	},
	silencedpistol = {
		displayName = "Silenced Pistol",
		dropColor = Color3.fromRGB(60, 60, 60),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 210,
		baseValue = 700,
		repairCostPerDurability = 2,
	},
	uzi = {
		displayName = "Uzi",
		dropColor = Color3.fromRGB(150, 150, 150),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 200,
		baseValue = 720,
		repairCostPerDurability = 2,
	},
	mp5 = {
		displayName = "MP5",
		dropColor = Color3.fromRGB(120, 120, 150),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 220,
		baseValue = 880,
		repairCostPerDurability = 2,
	},
	tec9 = {
		displayName = "TEC-9",
		dropColor = Color3.fromRGB(100, 140, 180),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 210,
		baseValue = 840,
		repairCostPerDurability = 2,
	},
	pump = {
		displayName = "Pump Shotgun",
		dropColor = Color3.fromRGB(160, 100, 60),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 200,
		baseValue = 1000,
		repairCostPerDurability = 3,
	},
	tactical = {
		displayName = "Tactical Shotgun",
		dropColor = Color3.fromRGB(100, 140, 100),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 210,
		baseValue = 1100,
		repairCostPerDurability = 3,
	},
	doublebarrel = {
		displayName = "Double Barrel Shotgun",
		dropColor = Color3.fromRGB(140, 80, 80),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 190,
		baseValue = 1050,
		repairCostPerDurability = 3,
	},
	m4a1 = {
		displayName = "M4A1",
		dropColor = Color3.fromRGB(80, 110, 70),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 300,
		baseValue = 1200,
		repairCostPerDurability = 3,
	},
	ak47 = {
		displayName = "AK-47",
		dropColor = Color3.fromRGB(120, 80, 60),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 320,
		baseValue = 1300,
		repairCostPerDurability = 3,
	},
	scarl = {
		displayName = "SCAR-L",
		dropColor = Color3.fromRGB(100, 120, 90),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 350,
		baseValue = 1400,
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
	grenade = {
		displayName = "Grenade",
		dropColor = Color3.fromRGB(100, 120, 80),
		itemType = "tool",
		category = "weapon",
		maxStack = 6,
		maxDurability = 100,
		baseValue = 200,
		repairCostPerDurability = 0,
	},
	molotov = {
		displayName = "Molotov Cocktail",
		dropColor = Color3.fromRGB(220, 80, 20),
		itemType = "tool",
		category = "weapon",
		maxStack = 6,
		maxDurability = 120,
		baseValue = 250,
		repairCostPerDurability = 1,
	},
	brick = {
		displayName = "Brick",
		dropColor = Color3.fromRGB(180, 100, 60),
		itemType = "tool",
		category = "weapon",
		maxStack = 8,
		maxDurability = 80,
		baseValue = 75,
		repairCostPerDurability = 0,
	},
	rpg = {
		displayName = "RPG",
		dropColor = Color3.fromRGB(160, 60, 40),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 200,
		baseValue = 2000,
		repairCostPerDurability = 3,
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
	hammer = {
		displayName = "Hammer",
		dropColor = Color3.fromRGB(110, 90, 70),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 200,
		baseValue = 350,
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
	sandal = {
		displayName = "Sandal",
		dropColor = Color3.fromRGB(200, 150, 100),
		itemType = "tool",
		category = "weapon",
		maxStack = 1,
		maxDurability = 120,
		baseValue = 150,
		repairCostPerDurability = 1,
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
	streetcase = {
		displayName = "Street Case",
		dropColor = Color3.fromRGB(200, 150, 100),
		itemType = "resource",
		category = "case",
		maxStack = 10,
	},
	gangcase = {
		displayName = "Gang Case",
		dropColor = Color3.fromRGB(180, 80, 80),
		itemType = "resource",
		category = "case",
		maxStack = 10,
	},
	tacticalcase = {
		displayName = "Tactical Case",
		dropColor = Color3.fromRGB(100, 180, 80),
		itemType = "resource",
		category = "case",
		maxStack = 10,
	},
	crimeordcase = {
		displayName = "Crime Lord Case",
		dropColor = Color3.fromRGB(220, 180, 50),
		itemType = "resource",
		category = "case",
		maxStack = 10,
	},
	viparsenacase = {
		displayName = "VIP Arsenal Case",
		dropColor = Color3.fromRGB(255, 215, 0),
		itemType = "resource",
		category = "case",
		maxStack = 10,
	},
}

-- Item hotbar/inventory icon asset IDs.
-- Set each value to "rbxassetid://XXXXXXX" after uploading your icon images.
-- These are used for Tool.TextureId (hotbar) and 2D icon panels.
InventoryConfig.ItemIcons = {
	-- Weapons - melee
	knife          = "",
	sword          = "",
	bat            = "",
	hammer         = "",
	sandal         = "",
	pipe           = "",
	brick          = "",
	-- Weapons - pistols
	pistol         = "",
	glock          = "",
	deserteagle    = "",
	revolver       = "",
	m1911          = "",
	silencedpistol = "",
	-- Weapons - SMG
	uzi            = "",
	mp5            = "",
	tec9           = "",
	-- Weapons - shotguns
	pump           = "",
	tactical       = "",
	doublebarrel   = "",
	-- Weapons - rifles
	m4a1           = "",
	ak47           = "",
	scarl          = "",
	-- Weapons - heavy
	sniper         = "",
	rpg            = "",
	grenade        = "",
	molotov        = "",
	-- Consumables / misc
	bandage        = "",
	bodyarmor      = "",
	lockpick       = "",
	hackchip       = "",
	signalbooster  = "",
	decryptor      = "",
	quantumspike   = "",
}

function InventoryConfig.getItemIcon(itemId)
	if typeof(itemId) ~= "string" then
		return nil
	end
	local raw = InventoryConfig.ItemIcons[itemId]
	if typeof(raw) ~= "string" or raw == "" then
		return nil
	end
	if string.match(raw, "^%d+$") then
		return "rbxassetid://" .. raw
	end
	return raw
end

local CATEGORY_SORT_ORDER = {
	money = 1,
	medical = 2,
	burglary = 3,
	hacking = 4,
	fishing = 5,
	fish = 6,
	ammo = 7,
	weapon = 8,
	case = 9,
	misc = 10,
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

function InventoryConfig.getRequiredWeaponItemIds(itemId)
	local item = InventoryConfig.Items[itemId]
	if not item or typeof(item.requiredWeaponItemIds) ~= "table" then
		return nil
	end

	local output = {}
	for _, weaponItemId in ipairs(item.requiredWeaponItemIds) do
		if typeof(weaponItemId) == "string" and weaponItemId ~= "" then
			table.insert(output, weaponItemId)
		end
	end

	if #output == 0 then
		return nil
	end

	return output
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

function InventoryConfig.getItemBaseValue(itemId)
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

function InventoryConfig.getWeaponPrimaryCasePrice(itemId)
	if not InventoryConfig.isWeaponItem(itemId) then
		return 0
	end

	local lowestPrice = nil
	for _, definition in pairs(InventoryConfig.WeaponCases) do
		if typeof(definition) == "table" and typeof(definition.walletPrice) == "number" and definition.walletPrice > 0 then
			local rewards = definition.rewards
			if typeof(rewards) == "table" then
				for _, reward in ipairs(rewards) do
					if typeof(reward) == "table" and reward.itemId == itemId then
						local price = math.max(0, math.floor(definition.walletPrice))
						if not lowestPrice or price < lowestPrice then
							lowestPrice = price
						end
						break
					end
				end
			end
		end
	end

	if not lowestPrice then
		return 0
	end

	return lowestPrice
end

function InventoryConfig.getWeaponRepairCost(itemId)
	local casePrice = InventoryConfig.getWeaponPrimaryCasePrice(itemId)
	if casePrice <= 0 then
		casePrice = InventoryConfig.getWeaponBaseValue(itemId)
	end

	if casePrice <= 0 then
		return 1
	end

	return math.max(1, math.floor((casePrice * 0.5) + 0.5))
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
	local ratio = currentDur / maxDur
	local multiplier = 0.30

	if ratio <= 0.5 then
		local lowerT = ratio / 0.5
		multiplier = 0.30 + ((0.45 - 0.30) * lowerT)
	else
		local upperT = (ratio - 0.5) / 0.5
		multiplier = 0.45 + ((0.60 - 0.45) * upperT)
	end

	return math.floor((baseValue * multiplier) + 0.5)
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
