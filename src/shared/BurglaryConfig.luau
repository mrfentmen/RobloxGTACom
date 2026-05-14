local BurglaryConfig = {}

BurglaryConfig.LOCKPICK_ITEM_ID = "lockpick"
BurglaryConfig.LOCKPICK_UNLOCK_LEVEL = 1

BurglaryConfig.Tags = {
	Door = "BurglaryDoor",
	TestDoor = "TestDoor",
	PickpocketNpc = "PickpocketNpc",
	Register = "CashRegister",
	Safe = "Safe",
	TestSafe = "TestSafe",
	OpenDoorScript = "OpenDoorScript",
	OpenDoorPrompt = "OpenDoorPrompt",
	MarketHome = "MarketHome",
}

BurglaryConfig.ActionType = {
	Pickpocket = "pickpocket",
	House = "house",
}

BurglaryConfig.AreaUnlockLevel = {
	low = 1,
	middle = 10,
	high = 20,
}

BurglaryConfig.AreaLuck = {
	low = 0.2,
	middle = 0.45,
	high = 0.75,
}

BurglaryConfig.Cooldowns = {
	byArea = {
		low = { min = 30, max = 120 },
		middle = { min = 120, max = 240 },
		high = { min = 300, max = 600 },
	},
}

BurglaryConfig.Debug = {
	cooldownRolls = false,
	syncTrace = true,
	continuousTrack = true,
	holdResultPanels = false,
	judgeVerbose = true,
}

BurglaryConfig.XP = {
	pickpocket = 24,
	house = 40,
}

BurglaryConfig.Minigame = {
	-- Match fishing bite window duration for consistency.
	durationSeconds = 5,
	durationByArea = {
		low = 5.0,
		middle = 5.0,
		high = 5.0,
	},
	-- Match fishing pull window: player must press Steal shortly after success.
	stealWindowSeconds = 2,
	timeoutGraceSeconds = 0.3,
	updateRate = 0.06,
	greenSizeByArea = {
		low = { min = 0.24, max = 0.34 },
		middle = { min = 0.17, max = 0.24 },
		high = { min = 0.11, max = 0.16 },
	},
	luckRatioByArea = {
		low = 0.138,
		middle = 0.114,
		high = 0.09,
	},
	lineSpeedByAction = {
		pickpocket = { min = 0.85, max = 1.28 },
		house = { min = 0.95, max = 1.45 },
	},
	lineSpeedMultiplierByArea = {
		low = 0.9,
		middle = 1,
		high = 1.12,
	},
	-- Visual-only smoothing. Does not affect server stop judging.
	visualSmoothingEnabled = false,
	visualSmoothingRate = 14,
	visualSmoothingSnapThreshold = 0.12,
	yellowMinFractionOfGreen = 0.1,
	yellowMaxFractionOfGreen = 1,
	greenJudgePadding = 0.03,
	yellowJudgePadding = 0.02,
	yellowLuckBonus = 1.05,
	greenLuckBonus = 0.35,
}

BurglaryConfig.PickpocketUnlockLevel = 1

BurglaryConfig.RewardTiersByAction = {
	pickpocket = {
		low = {
			{ id = "scraps", weight = 44, money = 50 },
			{ id = "wallet", weight = 30, money = 70 },
			{ id = "cleanlift", weight = 18, money = 85 },
			{ id = "jackpot", weight = 8, money = 100 },
		},
		middle = {
			{ id = "scraps", weight = 44, money = 100 },
			{ id = "wallet", weight = 30, money = 130 },
			{ id = "cleanlift", weight = 18, money = 155 },
			{ id = "jackpot", weight = 8, money = 180 },
		},
		high = {
			{ id = "scraps", weight = 44, money = 180 },
			{ id = "wallet", weight = 30, money = 220 },
			{ id = "cleanlift", weight = 18, money = 260 },
			{ id = "jackpot", weight = 8, money = 300 },
		},
	},
	house = {
		low = {
			{ id = "drawers", weight = 42, money = 200 },
			{ id = "nightstand", weight = 30, money = 260 },
			{ id = "stash", weight = 20, money = 330 },
			{ id = "haul", weight = 8, money = 400 },
		},
		middle = {
			{ id = "drawers", weight = 42, money = 400 },
			{ id = "nightstand", weight = 30, money = 550 },
			{ id = "stash", weight = 20, money = 760 },
			{ id = "haul", weight = 8, money = 1000 },
		},
		high = {
			{ id = "drawers", weight = 42, money = 1000 },
			{ id = "nightstand", weight = 30, money = 1300 },
			{ id = "stash", weight = 20, money = 1650 },
			{ id = "haul", weight = 8, money = 2000 },
		},
	},
}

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

function BurglaryConfig.isInZone(position, center, size)
	if typeof(position) ~= "number" then
		return false
	end
	local half = (size or 0) * 0.5
	return math.abs(position - (center or 0.5)) <= half
end

function BurglaryConfig.getLineSpeed(actionType)
	local key = typeof(actionType) == "string" and string.lower(actionType) or BurglaryConfig.ActionType.Pickpocket
	local speed = BurglaryConfig.Minigame.lineSpeedByAction[key]
	if typeof(speed) == "number" then
		return speed
	end
	if typeof(speed) ~= "table" then
		return 1
	end
	local minSpeed = typeof(speed.min) == "number" and speed.min or 1
	local maxSpeed = typeof(speed.max) == "number" and speed.max or minSpeed
	if maxSpeed < minSpeed then
		maxSpeed = minSpeed
	end
	return (minSpeed + maxSpeed) * 0.5
end

function BurglaryConfig.getRandomLineSpeed(actionType, areaType, rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local key = typeof(actionType) == "string" and string.lower(actionType) or BurglaryConfig.ActionType.Pickpocket
	local speedDef = BurglaryConfig.Minigame.lineSpeedByAction[key]
	local minSpeed = 1
	local maxSpeed = 1

	if typeof(speedDef) == "number" then
		minSpeed = speedDef
		maxSpeed = speedDef
	elseif typeof(speedDef) == "table" then
		minSpeed = typeof(speedDef.min) == "number" and speedDef.min or 1
		maxSpeed = typeof(speedDef.max) == "number" and speedDef.max or minSpeed
	end

	if maxSpeed < minSpeed then
		maxSpeed = minSpeed
	end

	local sampled = randomSource:NextNumber(minSpeed, maxSpeed)
	local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
	local areaMultiplier = BurglaryConfig.Minigame.lineSpeedMultiplierByArea[normalizedArea] or 1
	return sampled * areaMultiplier
end

function BurglaryConfig.buildStopZones(areaType, rng)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()
	local minigame = BurglaryConfig.Minigame
	local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
	local zoneDef = minigame.greenSizeByArea[normalizedArea] or minigame.greenSizeByArea.low
	local greenMinSize = math.max(0.04, zoneDef and zoneDef.min or 0.14)
	local greenMaxSize = math.max(greenMinSize, zoneDef and zoneDef.max or greenMinSize)

	local greenSize = randomSource:NextNumber(greenMinSize, greenMaxSize)
	local greenHalf = greenSize * 0.5
	local greenCenter = randomSource:NextNumber(greenHalf, 1 - greenHalf)

	local luckRatio = minigame.luckRatioByArea[normalizedArea] or minigame.luckRatioByArea.low or 0.35
	local yellowMinFraction = math.clamp(minigame.yellowMinFractionOfGreen or 0.1, 0, 1)
	local yellowMaxFraction = math.clamp(minigame.yellowMaxFractionOfGreen or 1, yellowMinFraction, 1)
	local requestedYellowFraction = math.clamp(luckRatio, yellowMinFraction, yellowMaxFraction)
	local yellowSize = math.clamp(greenSize * requestedYellowFraction, greenSize * yellowMinFraction, greenSize * yellowMaxFraction)
	local yellowHalf = yellowSize * 0.5
	local yellowCenter = math.clamp(greenCenter, yellowHalf, 1 - yellowHalf)
	greenCenter = math.clamp(greenCenter, greenHalf, 1 - greenHalf)
	yellowCenter = greenCenter

	return {
		greenCenter = greenCenter,
		greenSize = greenSize,
		yellowCenter = yellowCenter,
		yellowSize = yellowSize,
	}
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

function BurglaryConfig.rollReward(actionType, areaType, luckBonus, rng)
	local actionKey = typeof(actionType) == "string" and string.lower(actionType) or BurglaryConfig.ActionType.Pickpocket
	local normalizedArea = BurglaryConfig.normalizeAreaType(areaType)
	local randomSource = typeof(rng) == "Random" and rng or Random.new()

	local actionTable = BurglaryConfig.RewardTiersByAction[actionKey] or BurglaryConfig.RewardTiersByAction.pickpocket
	local tiers = actionTable[normalizedArea] or actionTable.low

	luckBonus = typeof(luckBonus) == "number" and luckBonus or 0
	local areaLuck = BurglaryConfig.AreaLuck[normalizedArea] or 0
	local luckScore = math.max(0, areaLuck + luckBonus)

	local weighted = {}
	for idx, tier in ipairs(tiers) do
		local shiftedWeight = tier.weight * ((1 + (luckScore * 0.25)) ^ (idx - 1))
		table.insert(weighted, {
			id = tier.id,
			money = tier.money,
			weight = shiftedWeight,
		})
	end

	local picked = weightedRoll(weighted, randomSource)
	return {
		tierId = picked and picked.id or "scraps",
		money = picked and picked.money or 0,
	}
end

return BurglaryConfig
