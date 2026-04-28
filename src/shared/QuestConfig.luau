local QuestConfig = {}

-- Objective types
--   visit_npc:  { type = "visit_npc", tag = "SomeNpcTag", goal = 1 }
--   count:      { type = "count", event = "fish_caught", goal = 10, filters = { ... } }
--   time:       { type = "time", goal = seconds }

QuestConfig.Quests = {
	-- Burglary chain
	visit_thief_npc = {
		id = "visit_thief_npc",
		chainId = "burglary",
		title = "Grand Theft Vice",
		description = "Visit the Thief Job Giver NPC and confirm the Thief job.",
		objective = { type = "visit_npc", tag = "ThiefJobGiver", goal = 1 },
		reward = { money = 500 },
	},
	rob_house_1 = {
		id = "rob_house_1",
		chainId = "burglary",
		title = "First Heist",
		description = "Rob 1 house.",
		requiredJob = "burglary",
		objective = { type = "count", event = "house_robbed", goal = 1 },
		reward = { money = 1000 },
	},
	rob_house_10 = {
		id = "rob_house_10",
		chainId = "burglary",
		title = "Street Burglar",
		description = "Rob 10 houses.",
		requiredJob = "burglary",
		objective = { type = "count", event = "house_robbed", goal = 10 },
		reward = { money = 5000 },
	},
	rob_house_25 = {
		id = "rob_house_25",
		chainId = "burglary",
		title = "Career Thief",
		description = "Rob 25 houses.",
		requiredJob = "burglary",
		objective = { type = "count", event = "house_robbed", goal = 25 },
		reward = { money = 9000 },
	},
	rob_house_50 = {
		id = "rob_house_50",
		chainId = "burglary",
		title = "Master Burglar",
		description = "Rob 50 houses.",
		requiredJob = "burglary",
		objective = { type = "count", event = "house_robbed", goal = 50 },
		reward = { money = 15000 },
	},

	-- Fishing chain
	visit_fishing_npc = {
		id = "visit_fishing_npc",
		chainId = "fishing",
		title = "Find The Docks",
		description = "Visit the Fishing Job Giver NPC and confirm the Fishing job.",
		objective = { type = "visit_npc", tag = "FishingJobGiver", goal = 1 },
		reward = { money = 500 },
	},
	fish_10_any = {
		id = "fish_10_any",
		chainId = "fishing",
		title = "Steady Catch",
		description = "Catch 10 fish of any kind.",
		requiredJob = "fishing",
		objective = { type = "count", event = "fish_caught", goal = 10 },
		reward = { money = 1000 },
	},
	fish_1_big = {
		id = "fish_1_big",
		chainId = "fishing",
		title = "Big Pull",
		description = "Catch 1 big fish (Large/Huge/Trophy).",
		requiredJob = "fishing",
		objective = {
			type = "count",
			event = "fish_caught",
			goal = 1,
			filters = { minSizeTier = 3 },
		},
		reward = { money = 700 },
	},
	fish_1_rare = {
		id = "fish_1_rare",
		chainId = "fishing",
		title = "Rare Specimen",
		description = "Catch 1 rare-or-better fish.",
		requiredJob = "fishing",
		objective = {
			type = "count",
			event = "fish_caught",
			goal = 1,
			filters = { minRarityTier = 3 },
		},
		reward = { money = 1500 },
	},

	-- Hacking chain
	visit_hacking_npc = {
		id = "visit_hacking_npc",
		chainId = "hacking",
		title = "TOR Onion Browser",
		description = "Visit the Hacking Job Giver NPC and confirm the Hacker job.",
		objective = { type = "visit_npc", tag = "HackingJobGiver", goal = 1 },
		reward = { money = 500 },
	},
	hack_atm_3 = {
		id = "hack_atm_3",
		chainId = "hacking",
		title = "Script Kiddie",
		description = "Successfully hack 3 ATMs.",
		requiredJob = "hacking",
		objective = { type = "count", event = "atm_hacked", goal = 3 },
		reward = { money = 3000 },
	},
	hack_atm_8 = {
		id = "hack_atm_8",
		chainId = "hacking",
		title = "Terminal Runner",
		description = "Successfully hack 8 ATMs.",
		requiredJob = "hacking",
		objective = { type = "count", event = "atm_hacked", goal = 8 },
		reward = { money = 7000 },
	},
	hack_atm_15 = {
		id = "hack_atm_15",
		chainId = "hacking",
		title = "Ghost In The Grid",
		description = "Successfully hack 15 ATMs.",
		requiredJob = "hacking",
		objective = { type = "count", event = "atm_hacked", goal = 15 },
		reward = { money = 13000 },
	},
}

-- Each chain advances stage-by-stage.
-- All quests in the same stage are active at the same time.
-- Next stage unlocks once every quest in current stage has been claimed.
QuestConfig.Chains = {
    fishing = {
		displayName = "Fishing",
		stages = {
			{ "visit_fishing_npc" },
			{ "fish_10_any", "fish_1_big", "fish_1_rare" },
		},
	},
	burglary = {
		displayName = "Burglary",
		stages = {
			{ "visit_thief_npc" },
			{ "rob_house_1" },
			{ "rob_house_10", "rob_house_25", "rob_house_50" },
		},
	},
	hacking = {
		displayName = "Hacking",
		stages = {
			{ "visit_hacking_npc" },
			{ "hack_atm_3" },
            { "hack_atm_8", "hack_atm_15" },
		},
	},
}

local chainIds = {}
for chainId in pairs(QuestConfig.Chains) do
	table.insert(chainIds, chainId)
end
table.sort(chainIds)

function QuestConfig.getQuest(questId)
	return QuestConfig.Quests[questId]
end

function QuestConfig.getChainIds()
	return chainIds
end

function QuestConfig.getStageQuestIds(chainId, stageIndex)
	local chain = QuestConfig.Chains[chainId]
	if not chain or typeof(stageIndex) ~= "number" then
		return nil
	end
	return chain.stages[stageIndex]
end

function QuestConfig.getFirstStageIndex(chainId)
	local chain = QuestConfig.Chains[chainId]
	if not chain or #chain.stages == 0 then
		return nil
	end
	return 1
end

function QuestConfig.getNextStageIndex(chainId, stageIndex)
	local chain = QuestConfig.Chains[chainId]
	if not chain then
		return nil
	end
	local nextIndex = stageIndex + 1
	if nextIndex > #chain.stages then
		return nil
	end
	return nextIndex
end

function QuestConfig.getObjectiveGoal(questId)
	local quest = QuestConfig.getQuest(questId)
	if not quest or not quest.objective then
		return 1
	end
	return math.max(1, tonumber(quest.objective.goal) or 1)
end

return QuestConfig
