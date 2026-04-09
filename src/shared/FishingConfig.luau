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
	fishingrod_basic = { displayName = "Basic Rod", requiredLevel = 1, luck = 1 },
	fishingrod_2 = { displayName = "Rod II", requiredLevel = 10, luck = 1.5 },
	fishingrod_3 = { displayName = "Rod III", requiredLevel = 20, luck = 2 },
	fishingrod_4 = { displayName = "Rod IV", requiredLevel = 30, luck = 2.5 },
	fishingrod_ultimate = { displayName = "Ultimate Rod", requiredLevel = 40, luck = 3 },
}

FishingConfig.FishByItemId = {
	fish_small = { displayName = "Small Fish", weight = 44, value = 20, tier = 1 },
	fish_medium = { displayName = "Medium Fish", weight = 25, value = 35, tier = 2 },
	fish_big = { displayName = "Big Fish", weight = 16, value = 75, tier = 3 },
	fish_rare = { displayName = "Rare Fish", weight = 9, value = 150, tier = 4 },
	fish_golden = { displayName = "Golden Fish", weight = 4, value = 450, tier = 5 },
	fish_mythical = { displayName = "Mythical Fish", weight = 2, value = 1000, tier = 6 },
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
