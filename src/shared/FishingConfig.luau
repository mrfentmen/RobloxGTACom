local FishingConfig = {}

FishingConfig.Tags = {
	Area = "FishingArea",
	Rod = "FishingRod",
	Line = "FishingLine",
	Hook = "FishingHook",
}

FishingConfig.MAX_CAST_DISTANCE = 70
FishingConfig.START_DISTANCE = 26
FishingConfig.MIN_CHARGE_TIME = 0.12
FishingConfig.MAX_CHARGE_TIME = 1.9
FishingConfig.MIN_BITE_SECONDS = 2.6
FishingConfig.MAX_BITE_SECONDS = 8.2
FishingConfig.REEL_SECONDS = 7.5
FishingConfig.CATCH_XP = 40
FishingConfig.CAST_COOLDOWN_SECONDS = 0.6
FishingConfig.HOOKED_UPDATE_RATE = 0.1
FishingConfig.MIN_FIGHT_SECONDS = 6
FishingConfig.MAX_FIGHT_SECONDS = 22
FishingConfig.FIGHT_SECONDS_PER_STUD = 0.23
FishingConfig.MIN_HOOK_DISTANCE = 12
FishingConfig.MAX_HOOK_DISTANCE = 70
FishingConfig.CATCH_DISTANCE = 2.8
FishingConfig.MAX_LINE_DISTANCE = 95
FishingConfig.REEL_CLICK_POWER = 11
FishingConfig.REEL_POWER_DECAY = 8
FishingConfig.FISH_STAMINA_FATIGUE_RATE = 2.6
FishingConfig.FISH_STAMINA_RECOVER_RATE = 0.4
FishingConfig.BASE_TENSION_RECOVERY = 5
FishingConfig.TENSION_FROM_REEL = 0.45
FishingConfig.TENSION_FROM_FISH = 0.75
FishingConfig.TENSION_FROM_OVERPULL = 0.65
FishingConfig.TENSION_WARNING_RATIO = 0.75

FishingConfig.AreaUnlockLevel = {
	low = 1,
	middle = 10,
	high = 20,
}

FishingConfig.AreaLuck = {
	low = 1,
	middle = 2,
	high = 3,
}

FishingConfig.RodByItemId = {
	fishingrod_basic = {
		displayName = "Basic Rod",
		requiredLevel = 1,
		luck = 1,
		maxDurability = 110,
		tensionCapacity = 100,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 3.2,
	},
	fishingrod_2 = {
		displayName = "Rod II",
		requiredLevel = 10,
		luck = 1.5,
		maxDurability = 140,
		tensionCapacity = 118,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 2.7,
	},
	fishingrod_3 = {
		displayName = "Rod III",
		requiredLevel = 20,
		luck = 2,
		maxDurability = 180,
		tensionCapacity = 138,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 2.2,
	},
	fishingrod_4 = {
		displayName = "Rod IV",
		requiredLevel = 30,
		luck = 2.5,
		maxDurability = 230,
		tensionCapacity = 162,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 1.75,
	},
	fishingrod_ultimate = {
		displayName = "Ultimate Rod",
		requiredLevel = 40,
		luck = 3,
		maxDurability = 320,
		tensionCapacity = 190,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 1.35,
	},
}

FishingConfig.FishByItemId = {
	fish_small = { displayName = "Small Fish", weight = 44, value = 20, tier = 1, rarity = "common" },
	fish_medium = { displayName = "Medium Fish", weight = 25, value = 35, tier = 2, rarity = "common" },
	fish_big = { displayName = "Big Fish", weight = 16, value = 75, tier = 3, rarity = "uncommon" },
	fish_rare = { displayName = "Rare Fish", weight = 9, value = 150, tier = 4, rarity = "rare" },
	fish_golden = { displayName = "Golden Fish", weight = 4, value = 450, tier = 5, rarity = "epic" },
	fish_mythical = { displayName = "Mythical Fish", weight = 2, value = 1000, tier = 6, rarity = "legendary" },
}

FishingConfig.FishFightByRarity = {
	common = {
		minResistance = 5,
		maxResistance = 9,
		stamina = 70,
		fatigueMultiplier = 1.25,
	},
	uncommon = {
		minResistance = 7,
		maxResistance = 12,
		stamina = 90,
		fatigueMultiplier = 1.12,
	},
	rare = {
		minResistance = 9,
		maxResistance = 15,
		stamina = 120,
		fatigueMultiplier = 1,
	},
	epic = {
		minResistance = 12,
		maxResistance = 19,
		stamina = 160,
		fatigueMultiplier = 0.88,
	},
	legendary = {
		minResistance = 15,
		maxResistance = 24,
		stamina = 210,
		fatigueMultiplier = 0.76,
	},
}

function FishingConfig.normalizeAreaType(value)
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
	if FishingConfig.AreaUnlockLevel[folded] then
		return folded
	end
	return "low"
end

function FishingConfig.getAreaUnlockLevel(areaType)
	areaType = FishingConfig.normalizeAreaType(areaType)
	return FishingConfig.AreaUnlockLevel[areaType] or 1
end

function FishingConfig.getAreaLuck(areaType)
	areaType = FishingConfig.normalizeAreaType(areaType)
	return FishingConfig.AreaLuck[areaType] or 1
end

function FishingConfig.isRodItemId(itemId)
	return typeof(itemId) == "string" and FishingConfig.RodByItemId[itemId] ~= nil
end

function FishingConfig.getRodRequiredLevel(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod then
		return math.huge
	end
	return rod.requiredLevel
end

function FishingConfig.getRodLuck(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod then
		return 1
	end
	return rod.luck
end

function FishingConfig.getRodMaxDurability(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod or typeof(rod.maxDurability) ~= "number" then
		return 100
	end
	return math.max(1, math.floor(rod.maxDurability))
end

function FishingConfig.getRodTensionCapacity(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod or typeof(rod.tensionCapacity) ~= "number" then
		return 100
	end
	return math.max(30, math.floor(rod.tensionCapacity))
end

function FishingConfig.getRodWearPerCast(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod or typeof(rod.wearPerCast) ~= "number" then
		return 1
	end
	return math.max(1, math.floor(rod.wearPerCast))
end

function FishingConfig.getRodWearOnCatch(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod or typeof(rod.wearOnCatch) ~= "number" then
		return 1
	end
	return math.max(1, math.floor(rod.wearOnCatch))
end

function FishingConfig.getRodFailWearMultiplier(itemId)
	local rod = FishingConfig.RodByItemId[itemId]
	if not rod or typeof(rod.failWearMultiplier) ~= "number" then
		return 2
	end
	return math.max(1, rod.failWearMultiplier)
end

function FishingConfig.getFishFightStats(itemId)
	local fish = FishingConfig.FishByItemId[itemId]
	if not fish then
		return FishingConfig.FishFightByRarity.common
	end

	local rarity = fish.rarity
	if typeof(rarity) ~= "string" then
		rarity = "common"
	end

	return FishingConfig.FishFightByRarity[rarity] or FishingConfig.FishFightByRarity.common
end

function FishingConfig.getFightSecondsForDistance(distance)
	if typeof(distance) ~= "number" then
		return FishingConfig.MIN_FIGHT_SECONDS
	end
	local clampedDistance = math.clamp(distance, FishingConfig.MIN_HOOK_DISTANCE, FishingConfig.MAX_HOOK_DISTANCE)
	local value = FishingConfig.MIN_FIGHT_SECONDS + (clampedDistance * FishingConfig.FIGHT_SECONDS_PER_STUD)
	return math.clamp(value, FishingConfig.MIN_FIGHT_SECONDS, FishingConfig.MAX_FIGHT_SECONDS)
end

function FishingConfig.getStarterRodItemId()
	return "fishingrod_basic"
end

function FishingConfig.rollFish(areaType, rodItemId, rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local luck = FishingConfig.getAreaLuck(areaType) * FishingConfig.getRodLuck(rodItemId)
	local weighted = {}
	local totalWeight = 0

	for itemId, fish in pairs(FishingConfig.FishByItemId) do
		local tierBoost = 1 + ((fish.tier - 1) * (luck - 1) * 0.24)
		local weight = math.max(1, math.floor((fish.weight * tierBoost) + 0.5))
		totalWeight += weight
		table.insert(weighted, { itemId = itemId, weight = weight })
	end

	local pick = randomSource:NextInteger(1, totalWeight)
	local running = 0
	for _, entry in ipairs(weighted) do
		running += entry.weight
		if pick <= running then
			return entry.itemId
		end
	end

	return "fish_small"
end

return FishingConfig
