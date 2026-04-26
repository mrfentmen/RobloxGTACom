local HackingConfig = {}

HackingConfig.Tags = {
	LowATM = "LowATM",
	MiddleATM = "MiddleATM",
	HighATM = "HighATM",
	BankATM = "BankATM",
}

HackingConfig.AreaUnlockLevel = {
	low = 1,
	middle = 10,
	high = 20,
	bank = 40,
}

HackingConfig.AllowedToolsByArea = {
	low = { "hackchip", "signalbooster", "decryptor", "quantumspike", "ultimatedeck" },
	middle = { "signalbooster", "decryptor", "quantumspike", "ultimatedeck" },
	high = { "decryptor", "quantumspike", "ultimatedeck" },
	bank = { "quantumspike", "ultimatedeck" },
}

HackingConfig.ToolDisplayNameByItemId = {
	hackchip = "Hack Chip",
	signalbooster = "Signal Booster",
	decryptor = "Decryptor",
	quantumspike = "Quantum Spike",
	ultimatedeck = "Ultimate Deck",
}

HackingConfig.ATM_COOLDOWN_SECONDS = 35

HackingConfig.Minigame = {
	revealSecondsByArea = {
		low = 3.0,
		middle = 4.0,
		high = 5.0,
		bank = 6.0,
	},
	inputWindowSecondsByArea = {
		low = 9.0,
		middle = 8.0,
		high = 7.0,
		bank = 6.0,
	},
	sequenceLengthByArea = {
		low = 4,
		middle = 5,
		high = 6,
		bank = 7,
	},
	digitMin = 1,
	digitMax = 4,
}

HackingConfig.ToolsAreConsumable = true

HackingConfig.RewardTiersByArea = {
	low = {
		{ id = "crumbs", money = 450, weight = 46 },
		{ id = "cache", money = 620, weight = 34 },
		{ id = "vault", money = 820, weight = 16 },
		{ id = "jackpot", money = 1050, weight = 4 },
	},
	middle = {
		{ id = "crumbs", money = 1150, weight = 44 },
		{ id = "cache", money = 1500, weight = 34 },
		{ id = "vault", money = 1900, weight = 17 },
		{ id = "jackpot", money = 2450, weight = 5 },
	},
	high = {
		{ id = "crumbs", money = 1850, weight = 42 },
		{ id = "cache", money = 2500, weight = 34 },
		{ id = "vault", money = 3350, weight = 18 },
		{ id = "jackpot", money = 4350, weight = 6 },
	},
	bank = {
		{ id = "crumbs", money = 5600, weight = 40 },
		{ id = "cache", money = 7600, weight = 34 },
		{ id = "vault", money = 9800, weight = 19 },
		{ id = "jackpot", money = 12600, weight = 7 },
	},
}

HackingConfig.XP = {
	HackATM = 35,
}

function HackingConfig.normalizeAreaType(value)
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
	if folded == "bankdistrict" then
		return "bank"
	end
	if HackingConfig.AreaUnlockLevel[folded] then
		return folded
	end
	return "low"
end

function HackingConfig.getAreaUnlockLevel(areaType)
	return HackingConfig.AreaUnlockLevel[HackingConfig.normalizeAreaType(areaType)] or 1
end

function HackingConfig.getAllowedToolItemIds(areaType)
	local normalized = HackingConfig.normalizeAreaType(areaType)
	local allowed = HackingConfig.AllowedToolsByArea[normalized] or HackingConfig.AllowedToolsByArea.low
	local copy = {}
	for _, itemId in ipairs(allowed) do
		table.insert(copy, itemId)
	end
	return copy
end

function HackingConfig.getRequiredToolHint(areaType)
	local allowed = HackingConfig.getAllowedToolItemIds(areaType)
	local first = allowed[1]
	if typeof(first) ~= "string" then
		return "Hacking Tool"
	end
	return HackingConfig.getToolDisplayName(first)
end

function HackingConfig.getToolDisplayName(itemId)
	if typeof(itemId) ~= "string" then
		return "Hacking Tool"
	end
	return HackingConfig.ToolDisplayNameByItemId[string.lower(itemId)] or itemId
end

function HackingConfig.getATMLabel(areaType)
	local normalized = HackingConfig.normalizeAreaType(areaType)
	if normalized == "bank" then
		return "Bank ATM"
	end
	if normalized == "high" then
		return "High-Class ATM"
	end
	if normalized == "middle" then
		return "Middle-Class ATM"
	end
	return "Low-Class ATM"
end

function HackingConfig.getSequenceLength(areaType)
	local normalized = HackingConfig.normalizeAreaType(areaType)
	return HackingConfig.Minigame.sequenceLengthByArea[normalized] or HackingConfig.Minigame.sequenceLengthByArea.low
end

function HackingConfig.getInputWindowSeconds(areaType)
	local normalized = HackingConfig.normalizeAreaType(areaType)
	return HackingConfig.Minigame.inputWindowSecondsByArea[normalized] or HackingConfig.Minigame.inputWindowSecondsByArea.low
end

function HackingConfig.getRevealSeconds(areaType)
	local normalized = HackingConfig.normalizeAreaType(areaType)
	return HackingConfig.Minigame.revealSecondsByArea[normalized] or HackingConfig.Minigame.revealSecondsByArea.low
end

local function buildLuckShiftedWeights(tiers, luckBonus)
	local shifted = {}
	local n = #tiers
	for i, tier in ipairs(tiers) do
		local rank01 = n > 1 and ((i - 1) / (n - 1)) or 0
		local multiplier = 1 + ((rank01 - 0.5) * 0.9 * luckBonus)
		shifted[i] = math.max(1, math.floor((tier.weight or 1) * multiplier + 0.5))
	end
	return shifted
end

function HackingConfig.rollReward(areaType, luckBonus, rng)
	local normalized = HackingConfig.normalizeAreaType(areaType)
	local tiers = HackingConfig.RewardTiersByArea[normalized] or HackingConfig.RewardTiersByArea.low
	luckBonus = math.clamp(tonumber(luckBonus) or 0, 0, 1)
	rng = rng or Random.new()

	local weights = buildLuckShiftedWeights(tiers, luckBonus)
	local totalWeight = 0
	for _, weight in ipairs(weights) do
		totalWeight += weight
	end

	local roll = rng:NextInteger(1, math.max(1, totalWeight))
	local running = 0
	for index, tier in ipairs(tiers) do
		running += weights[index]
		if roll <= running then
			return {
				tierId = tier.id,
				money = tier.money,
			}
		end
	end

	local fallback = tiers[#tiers]
	return {
		tierId = fallback.id,
		money = fallback.money,
	}
end

return HackingConfig
