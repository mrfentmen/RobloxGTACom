local BurglaryConfig = {}

BurglaryConfig.LOCKPICK_ITEM_ID = "lockpick"
BurglaryConfig.LOCKPICK_UNLOCK_LEVEL = 1

BurglaryConfig.Tags = {
	Door = "BurglaryDoor",
	TestDoor = "TestDoor",
	Register = "CashRegister",
	Safe = "Safe",
	TestSafe = "TestSafe",
	OpenDoorScript = "OpenDoorScript",
	OpenDoorPrompt = "OpenDoorPrompt",
	MarketHome = "MarketHome",
}

BurglaryConfig.AreaUnlockLevel = {
	low = 1,
	middle = 10,
	high = 20,
}

BurglaryConfig.CashRegisterPayoutRange = {
	low = { min = 50, max = 100 },
	middle = { min = 100, max = 180 },
	high = { min = 180, max = 300 },
}

BurglaryConfig.HousePayoutRange = {
	low = { min = 200, max = 400 },
	middle = { min = 400, max = 1000 },
	high = { min = 1000, max = 2000 },
}

BurglaryConfig.HOUSE_ACCESS_SECONDS = 120
BurglaryConfig.DOOR_COOLDOWN_SECONDS = 20
BurglaryConfig.SAFE_COOLDOWN_SECONDS = 45
BurglaryConfig.REGISTER_COOLDOWN_SECONDS = 35
BurglaryConfig.SAFE_BURGLAR_OPEN_SECONDS = 20
BurglaryConfig.SAFE_MAX_ITEM_TYPES_STOLEN = 3
BurglaryConfig.REGISTER_MAX_MONEY_MULTIPLIER = 3
BurglaryConfig.REGISTER_STARTING_FILL_FRACTION = 0.6
BurglaryConfig.REGISTER_REFILL_SECONDS = 45
BurglaryConfig.REGISTER_REFILL_FRACTION = 0.2

BurglaryConfig.XP = {
	LockpickHouse = 35,
	LootSafe = 45,
	LootRegister = 30,
	Pickpocket = 25,
}

BurglaryConfig.PICKPOCKET_UNLOCK_LEVEL = 5
BurglaryConfig.PICKPOCKET_COOLDOWN_SECONDS = 30
BurglaryConfig.PICKPOCKET_MAX_ITEMS = 2
BurglaryConfig.PICKPOCKET_SUCCESS_RATE = 0.65
BurglaryConfig.PICKPOCKET_CASH_RANGE = { min = 50, max = 150 }

BurglaryConfig.ActionSuccessChanceByArea = {
	door = {
		low = 0.82,
		middle = 0.72,
		high = 0.62,
	},
	safe = {
		low = 0.74,
		middle = 0.64,
		high = 0.54,
	},
	register = {
		low = 0.88,
		middle = 0.78,
		high = 0.68,
	},
}

BurglaryConfig.LUCK_BONUS_PER_LEVEL = 0.007
BurglaryConfig.MAX_LUCK_BONUS = 0.30
BurglaryConfig.MIN_SUCCESS_CHANCE = 0.10
BurglaryConfig.MAX_SUCCESS_CHANCE = 0.98

BurglaryConfig.TEST_SAFE_OWNER_USER_ID = 123456789
BurglaryConfig.TEST_SAFE_OWNER_NAME = "testsafe"

function BurglaryConfig.normalizeAreaType(value)
	if typeof(value) ~= "string" then
		return "low"
	end
	local folded = string.lower(value)
	if folded == "mid" then
		return "middle"
	end
	if folded == "highclass" then
		return "high"
	end
	if BurglaryConfig.AreaUnlockLevel[folded] then
		return folded
	end
	return "low"
end

function BurglaryConfig.getAreaUnlockLevel(areaType)
	return BurglaryConfig.AreaUnlockLevel[BurglaryConfig.normalizeAreaType(areaType)] or 1
end

function BurglaryConfig.getCashRange(areaType)
	return BurglaryConfig.CashRegisterPayoutRange[BurglaryConfig.normalizeAreaType(areaType)]
		or BurglaryConfig.CashRegisterPayoutRange.low
end

function BurglaryConfig.getHouseRange(areaType)
	return BurglaryConfig.HousePayoutRange[BurglaryConfig.normalizeAreaType(areaType)]
		or BurglaryConfig.HousePayoutRange.low
end

function BurglaryConfig.getActionSuccessChance(actionType, areaType, level)
	local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
	local actionKey = typeof(actionType) == "string" and string.lower(actionType) or "door"
	local byArea = BurglaryConfig.ActionSuccessChanceByArea[actionKey] or BurglaryConfig.ActionSuccessChanceByArea.door
	local baseChance = byArea[normalizedArea] or byArea.low or 0.5

	local numericLevel = typeof(level) == "number" and math.max(1, math.floor(level)) or 1
	local bonus = math.min(BurglaryConfig.MAX_LUCK_BONUS, math.max(0, numericLevel - 1) * BurglaryConfig.LUCK_BONUS_PER_LEVEL)
	return math.clamp(baseChance + bonus, BurglaryConfig.MIN_SUCCESS_CHANCE, BurglaryConfig.MAX_SUCCESS_CHANCE)
end

return BurglaryConfig
