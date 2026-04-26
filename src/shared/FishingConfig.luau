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
FishingConfig.MIN_BITE_SECONDS = 2.8
FishingConfig.MAX_BITE_SECONDS = 7.8
FishingConfig.CATCH_XP = 40
FishingConfig.CAST_COOLDOWN_SECONDS = 0.6

FishingConfig.MINIGAME_WINDOW_SECONDS = 5
FishingConfig.PULL_WINDOW_SECONDS = 2
FishingConfig.CLAIM_WINDOW_SECONDS = 2
FishingConfig.MINIGAME_UPDATE_RATE = 0.04
FishingConfig.MINIGAME_FILL_SPEED_MIN = 1.14
FishingConfig.MINIGAME_FILL_SPEED_MAX = 2.68
FishingConfig.LINE_HOLD_ACCEL = 1.95
FishingConfig.LINE_SIGMOID_STEEPNESS = 8
FishingConfig.LINE_ENDPOINT_DWELL_SECONDS = 0.08
FishingConfig.RELEASE_SYNC_TOLERANCE = 0.06
FishingConfig.DEFAULT_MARKER_NORMALIZED_SIZE = 0.015
FishingConfig.YELLOW_REQUIRED_OVERLAP = 0.7
FishingConfig.MARKER_PIXEL_HEIGHT = 4
FishingConfig.LINE_RELEASE_ACCEL = -1.55
FishingConfig.LINE_DAMPING = 3.8
FishingConfig.GREEN_ZONE_MIN_SIZE = 0.22
FishingConfig.GREEN_ZONE_MAX_SIZE = 0.34
FishingConfig.YELLOW_ZONE_RATIO = 0.35
FishingConfig.GREEN_ZONE_SCALE = 0.3
FishingConfig.YELLOW_ZONE_SCALE = 1.0
FishingConfig.GREEN_LUCK_BONUS = 0.4
FishingConfig.YELLOW_LUCK_BONUS = 1.2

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
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 2.5,
	},
	fishingrod_2 = {
		displayName = "Rod II",
		requiredLevel = 10,
		luck = 1.5,
		maxDurability = 140,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 2.3,
	},
	fishingrod_3 = {
		displayName = "Rod III",
		requiredLevel = 20,
		luck = 2,
		maxDurability = 180,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 2.1,
	},
	fishingrod_4 = {
		displayName = "Rod IV",
		requiredLevel = 30,
		luck = 2.5,
		maxDurability = 230,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 1.8,
	},
	fishingrod_ultimate = {
		displayName = "Ultimate Rod",
		requiredLevel = 40,
		luck = 3,
		maxDurability = 320,
		wearPerCast = 1,
		wearOnCatch = 2,
		failWearMultiplier = 1.5,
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

FishingConfig.SizeRolls = {
	{ id = "small", display = "Small", weight = 46, tier = 1 },
	{ id = "healthy", display = "Healthy", weight = 30, tier = 2 },
	{ id = "large", display = "Large", weight = 16, tier = 3 },
	{ id = "huge", display = "Huge", weight = 6, tier = 4 },
	{ id = "trophy", display = "Trophy", weight = 2, tier = 5 },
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

function FishingConfig.getStarterRodItemId()
	return "fishingrod_basic"
end

function FishingConfig.isInZone(position, center, size)
	if typeof(position) ~= "number" then
		return false
	end
	local half = (size or 0) * 0.5
	return math.abs(position - (center or 0.5)) <= half
end

function FishingConfig.getZoneOverlapRatio(position, markerSize, center, size)
	if typeof(position) ~= "number" or typeof(center) ~= "number" or typeof(size) ~= "number" then
		return 0
	end

	local resolvedMarkerSize = typeof(markerSize) == "number" and markerSize or FishingConfig.DEFAULT_MARKER_NORMALIZED_SIZE
	resolvedMarkerSize = math.max(0.001, resolvedMarkerSize)

	local markerHalf = resolvedMarkerSize * 0.5
	local zoneHalf = size * 0.5
	local markerMin = position - markerHalf
	local markerMax = position + markerHalf
	local zoneMin = center - zoneHalf
	local zoneMax = center + zoneHalf
	local overlap = math.max(0, math.min(markerMax, zoneMax) - math.max(markerMin, zoneMin))
	return math.clamp(overlap / resolvedMarkerSize, 0, 1)
end

function FishingConfig.buildBiteZones(rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local greenSize = randomSource:NextNumber(FishingConfig.GREEN_ZONE_MIN_SIZE, FishingConfig.GREEN_ZONE_MAX_SIZE)
	greenSize = math.clamp(greenSize * FishingConfig.GREEN_ZONE_SCALE, 0.05, 0.55)

	local baseYellowSize = greenSize * FishingConfig.YELLOW_ZONE_RATIO
	local yellowSize = math.clamp(baseYellowSize * FishingConfig.YELLOW_ZONE_SCALE, 0.02, greenSize)
	local yellowHalf = yellowSize * 0.5
	local yellowCenter = 1 - yellowHalf

	local greenHalf = greenSize * 0.5
	local greenCenter = 1 - greenHalf

	return {
		greenCenter = greenCenter,
		greenSize = greenSize,
		yellowCenter = yellowCenter,
		yellowSize = yellowSize,
	}
end

function FishingConfig.getLuckScore(areaType, rodItemId, luckBonus)
	luckBonus = typeof(luckBonus) == "number" and luckBonus or 0
	local score = FishingConfig.getAreaLuck(areaType) + FishingConfig.getRodLuck(rodItemId) + luckBonus
	return math.max(0.1, score)
end

local function weightedRoll(entries, rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local totalWeight = 0

	for _, entry in ipairs(entries) do
		totalWeight += math.max(1, math.floor(entry.weight + 0.5))
	end

	local pick = randomSource:NextInteger(1, math.max(1, totalWeight))
	local running = 0
	for _, entry in ipairs(entries) do
		running += math.max(1, math.floor(entry.weight + 0.5))
		if pick <= running then
			return entry
		end
	end

	return entries[1]
end

function FishingConfig.rollFishWithLuck(areaType, rodItemId, luckBonus, rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local luckScore = FishingConfig.getLuckScore(areaType, rodItemId, luckBonus)
	local tierMultiplier = 1 + math.clamp((luckScore - 2) * 0.16, 0, 1.35)

	local weighted = {}
	for itemId, fish in pairs(FishingConfig.FishByItemId) do
		local weight = fish.weight * (tierMultiplier ^ math.max(0, (fish.tier or 1) - 1))
		table.insert(weighted, {
			itemId = itemId,
			weight = weight,
		})
	end

	local picked = weightedRoll(weighted, randomSource)
	return picked and picked.itemId or "fish_small"
end

function FishingConfig.rollFishSizeLabel(areaType, rodItemId, luckBonus, rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local luckScore = FishingConfig.getLuckScore(areaType, rodItemId, luckBonus)
	local tierMultiplier = 1 + math.clamp((luckScore - 2) * 0.14, 0, 1.15)

	local weighted = {}
	for _, entry in ipairs(FishingConfig.SizeRolls) do
		table.insert(weighted, {
			id = entry.id,
			display = entry.display,
			weight = entry.weight * (tierMultiplier ^ math.max(0, entry.tier - 1)),
		})
	end

	local picked = weightedRoll(weighted, randomSource)
	if not picked then
		return "small", "Small"
	end

	return picked.id, picked.display
end

function FishingConfig.rollFish(areaType, rodItemId, rng)
	return FishingConfig.rollFishWithLuck(areaType, rodItemId, 0, rng)
end

return FishingConfig
