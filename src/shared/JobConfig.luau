local JobConfig = {}

JobConfig.MAX_LEVEL = 40
JobConfig.JobOrder = {
	"fishing",
	"burglary",
	"hacking",
}

local function makeBonusSkills(jobId)
	local skills = {}
	for level = 5, JobConfig.MAX_LEVEL, 5 do
		table.insert(skills, {
			id = string.format("%s_bonus_%d", jobId, level),
			name = string.format("+%d%% Payout", math.floor(level / 5) * 10),
			requiredLevel = level,
			description = string.format("Reach level %d to increase payouts for %s.", level, jobId),
		})
	end
	return skills
end

local function appendSkills(target, source)
	for _, skill in ipairs(source) do
		table.insert(target, skill)
	end
end

local fishingSkills = {
	{ id = "fishing_low_class", name = "Low-Class Fishing", requiredLevel = 1, description = "Fish in the sewer district." },
	{ id = "fishing_rod_1", name = "Basic Rod", requiredLevel = 1, description = "Starter fishing rod." },
	{ id = "fishing_mid_class", name = "Lake Access", requiredLevel = 10, description = "Unlock middle-class lake fishing." },
	{ id = "fishing_rod_2", name = "Rod II", requiredLevel = 10, description = "Unlock Rod II purchases." },
	{ id = "fishing_high_class", name = "Beach Access", requiredLevel = 20, description = "Unlock high-class beach fishing." },
	{ id = "fishing_rod_3", name = "Rod III", requiredLevel = 20, description = "Unlock Rod III purchases." },
	{ id = "fishing_rod_4", name = "Rod IV", requiredLevel = 30, description = "Unlock Rod IV purchases." },
	{ id = "fishing_ultimate_rod", name = "Ultimate Rod", requiredLevel = 40, description = "Unlock the best fishing rod." },
}

local burglarySkills = {
	{ id = "burglary_low_class", name = "Low-Class Burglary", requiredLevel = 1, description = "Rob low-class houses." },
	{ id = "burglary_lockpick", name = "Lockpick Use", requiredLevel = 1, description = "Use lockpicks for house entry." },
	{ id = "burglary_mid_class", name = "Middle-Class Burglary", requiredLevel = 10, description = "Rob middle-class houses." },
	{ id = "burglary_high_class", name = "High-Class Burglary", requiredLevel = 20, description = "Rob high-class houses." },
}
appendSkills(burglarySkills, makeBonusSkills("burglary"))

local hackingSkills = {
	{ id = "hacking_low_class", name = "Low-Class ATM", requiredLevel = 1, description = "Hack low-class ATMs." },
	{ id = "hacking_chip", name = "Hack Chip", requiredLevel = 1, description = "Use the starter hacking tool." },
	{ id = "hacking_mid_class", name = "Middle-Class ATM", requiredLevel = 10, description = "Hack middle-class ATMs." },
	{ id = "hacking_booster", name = "Signal Booster", requiredLevel = 10, description = "Unlock Signal Booster purchases." },
	{ id = "hacking_high_class", name = "High-Class ATM", requiredLevel = 20, description = "Hack high-class ATMs." },
	{ id = "hacking_decryptor", name = "Decryptor", requiredLevel = 20, description = "Unlock Decryptor purchases." },
	{ id = "hacking_quantum", name = "Quantum Spike", requiredLevel = 30, description = "Unlock Quantum Spike purchases." },
	{ id = "hacking_bank", name = "Bank District ATM", requiredLevel = 40, description = "Unlock bank ATMs in the Bank District." },
	{ id = "hacking_ultimate", name = "Ultimate Deck", requiredLevel = 40, description = "Unlock the Ultimate Deck." },
}
appendSkills(hackingSkills, makeBonusSkills("hacking"))

JobConfig.Jobs = {
	fishing = {
		displayName = "Fishing",
		description = "Catch fish and sell them for money. Fishing does not get level payout bonuses.",
		getsPayoutBonus = false,
		skills = fishingSkills,
	},
	burglary = {
		displayName = "Burglary",
		description = "Pickpocket and rob houses. Gains +10% payout every 5 levels up to +80%.",
		getsPayoutBonus = true,
		skills = burglarySkills,
	},
	hacking = {
		displayName = "Hacking",
		description = "Hack ATMs across the city. Bank District access unlocks at level 40.",
		getsPayoutBonus = true,
		skills = hackingSkills,
	},
}

-- XP needed to advance from level N to level N+1
function JobConfig.xpBetweenLevels(level)
	if level <= 0 then return 0 end
	return math.floor(100 * (level ^ 1.5))
end

-- Total cumulative XP required to have JUST reached `level`
function JobConfig.totalXpForLevel(level)
	local total = 0
	for i = 1, level - 1 do
		total += JobConfig.xpBetweenLevels(i)
	end
	return total
end

-- Given a totalXp value, returns (currentLevel, xpProgressIntoCurrentLevel)
function JobConfig.levelFromTotalXp(totalXp)
	local level = 1
	local remaining = math.max(0, math.floor(totalXp))
	while level < JobConfig.MAX_LEVEL do
		local needed = JobConfig.xpBetweenLevels(level)
		if remaining >= needed then
			remaining -= needed
			level += 1
		else
			break
		end
	end
	return level, remaining
end

function JobConfig.isValidJob(jobId)
	return JobConfig.Jobs[jobId] ~= nil
end

function JobConfig.getPayoutBonusPercent(jobId, level)
	local job = JobConfig.Jobs[jobId]
	if not job or not job.getsPayoutBonus then
		return 0
	end
	return math.min(math.floor(math.max(level, 0) / 5) * 10, 80)
end

function JobConfig.getUnlockedSkills(jobId, level)
	local job = JobConfig.Jobs[jobId]
	if not job then
		return {}
	end

	local unlocked = {}
	for _, skill in ipairs(job.skills) do
		if level >= skill.requiredLevel then
			table.insert(unlocked, skill.id)
		end
	end
	return unlocked
end

function JobConfig.getCurrentArea(jobId, level)
	if jobId == "fishing" then
		if level >= 20 then
			return "High-Class Beach"
		elseif level >= 10 then
			return "Middle-Class Lake"
		end
		return "Low-Class Sewer"
	end

	if jobId == "burglary" then
		if level >= 20 then
			return "High-Class Houses"
		elseif level >= 10 then
			return "Middle-Class Houses"
		end
		return "Low-Class Houses"
	end

	if jobId == "hacking" then
		if level >= 40 then
			return "Bank District ATM"
		elseif level >= 20 then
			return "High-Class ATM"
		elseif level >= 10 then
			return "Middle-Class ATM"
		end
		return "Low-Class ATM"
	end

	return "Unknown"
end

function JobConfig.getProgressSummary(jobId, level)
	local area = JobConfig.getCurrentArea(jobId, level)
	local bonus = JobConfig.getPayoutBonusPercent(jobId, level)
	if bonus > 0 then
		return string.format("Current area: %s  |  Payout bonus: +%d%%", area, bonus)
	end
	return string.format("Current area: %s", area)
end

return JobConfig
