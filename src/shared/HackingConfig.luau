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

HackingConfig.CashPayoutRange = {
	low = { min = 400, max = 800 },
	middle = { min = 1200, max = 1800 },
	high = { min = 2000, max = 3500 },
	bank = { min = 6000, max = 11000 },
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

HackingConfig.SuccessChanceByArea = {
	low = 0.88,
	middle = 0.75,
	high = 0.62,
	bank = 0.48,
}

HackingConfig.LUCK_BONUS_PER_LEVEL = 0.0065
HackingConfig.MAX_LUCK_BONUS = 0.35
HackingConfig.MIN_SUCCESS_CHANCE = 0.05
HackingConfig.MAX_SUCCESS_CHANCE = 0.98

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

function HackingConfig.getCashRange(areaType)
	return HackingConfig.CashPayoutRange[HackingConfig.normalizeAreaType(areaType)]
		or HackingConfig.CashPayoutRange.low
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

function HackingConfig.getHackSuccessChance(areaType, level)
	local normalizedArea = HackingConfig.normalizeAreaType(areaType)
	local baseChance = HackingConfig.SuccessChanceByArea[normalizedArea] or HackingConfig.SuccessChanceByArea.low or 0.5

	local numericLevel = typeof(level) == "number" and math.max(1, math.floor(level)) or 1
	local bonus = math.min(HackingConfig.MAX_LUCK_BONUS, math.max(0, numericLevel - 1) * HackingConfig.LUCK_BONUS_PER_LEVEL)
	return math.clamp(baseChance + bonus, HackingConfig.MIN_SUCCESS_CHANCE, HackingConfig.MAX_SUCCESS_CHANCE)
end

return HackingConfig
