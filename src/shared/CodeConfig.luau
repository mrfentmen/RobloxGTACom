local CodeConfig = {}

-- Usage modes:
--   per_player_once  -> each player can redeem once
--   global_once      -> only first player globally can redeem
--   global_unlimited -> everyone can redeem unlimited times
--   server_limited   -> limited uses per server instance

CodeConfig.Codes = {
	N3W5T = {
		description = "Starter drop for every player.",
		usage = {
			mode = "per_player_once",
		},
		rewards = {
			money = 750,
			items = {
				{ itemId = "bandage", amount = 2 },
				{ itemId = "lockpick", amount = 1 },
			},
		},
	},

	F1RST = {
		description = "First player in the world to claim wins this jackpot.",
		usage = {
			mode = "global_once",
		},
		rewards = {
			money = 15000,
			shield = 100,
			weapons = {
				{ itemId = "glock", amount = 1 },
			},
		},
	},

	HYPE5 = {
		description = "Community hype code with unlimited global use.",
		usage = {
			mode = "global_unlimited",
		},
		rewards = {
			money = 1,
			tools = {
				{ itemId = "lockpick", amount = 1 },
				{ itemId = "hackchip", amount = 1 },
				{ itemId = "pistolammo", amount = 1 },
			},
			shield = 1,
		},
	},

	D3ALS = {
		description = "Limited server-wide uses for burst sessions.",
		usage = {
			mode = "server_limited",
			serverMaxUses = 15,
		},
		rewards = {
			money = 2000,
			items = {
				{ itemId = "bandage", amount = 2 },
				{ itemId = "shotgunammo", amount = 8 },
				{ itemId = "smgammo", amount = 15 },
			},
			health = 30,
			shield = 20,
		},
	},

	F1SHR = {
		description = "Fishing boost code for each player.",
		usage = {
			mode = "per_player_once",
		},
		rewards = {
			money = 1200,
			tools = {
				{ itemId = "fishingrod_2", amount = 1 },
			},
			items = {
				{ itemId = "fish_rare", amount = 2 },
			},
		},
	},

	TH3F7 = {
		description = "Thief starter kit for each player.",
		usage = {
			mode = "per_player_once",
		},
		rewards = {
			money = 1800,
			tools = {
				{ itemId = "lockpick", amount = 3 },
				{ itemId = "pistolammo", amount = 12 },
			},
			shield = 15,
		},
	},

	H4CKR = {
		description = "Hacker support package for each player.",
		usage = {
			mode = "per_player_once",
		},
		rewards = {
			money = 2000,
			tools = {
				{ itemId = "hackchip", amount = 2 },
				{ itemId = "signalbooster", amount = 1 },
			},
			health = 20,
		},
	},
}

function CodeConfig.normalize(code)
	if typeof(code) ~= "string" then
		return ""
	end
	local trimmed = string.gsub(code, "^%s*(.-)%s*$", "%1")
	return string.upper(trimmed)
end

function CodeConfig.getCode(code)
	return CodeConfig.Codes[CodeConfig.normalize(code)]
end

return CodeConfig
