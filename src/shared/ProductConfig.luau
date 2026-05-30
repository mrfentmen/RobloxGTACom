--[[
	ProductConfig — Developer Products (repeatable). Fill real ids from the
	Creator Dashboard (Monetization > Developer Products). id <= 0 = not
	configured (handler not registered).
]]
local ProductConfig = {}

ProductConfig.Currency = {
	Small       = { id = 0, amount = 2000,    displayName = "2,000 Cash" },
	More        = { id = 0, amount = 10000,   displayName = "10,000 Cash" },
	Medium      = { id = 0, amount = 50000,   displayName = "50,000 Cash" },
	Crazy       = { id = 0, amount = 200000,  displayName = "200,000 Cash" },
	Rich        = { id = 0, amount = 500000,  displayName = "500,000 Cash" },
	Millionaire = { id = 0, amount = 1000000, displayName = "1,000,000 Cash" },
	Elite       = { id = 0, amount = 3000000, displayName = "3,000,000 Cash" },
}

-- Instant weapons (grant weapon item + ammo). item/ammoItem ids are best-guess
-- from CombatService weapon profiles; VERIFY against your inventory item ids
-- (Bat and Molotov ids left blank to confirm).
ProductConfig.Weapons = {
	Knife          = { id = 0, displayName = "Knife",           item = "knife",          ammoItem = nil,           ammoAmount = 0 },
	Bat            = { id = 0, displayName = "Bat",             item = "",               ammoItem = nil,           ammoAmount = 0 },
	SilencedPistol = { id = 0, displayName = "Silenced Pistol", item = "silencedpistol", ammoItem = "pistolammo",  ammoAmount = 60 },
	MP5            = { id = 0, displayName = "MP5",             item = "mp5",            ammoItem = "smgammo",     ammoAmount = 120 },
	DoubleBarrel   = { id = 0, displayName = "Double Barrel",   item = "doublebarrel",   ammoItem = "shotgunammo", ammoAmount = 24 },
	Sniper         = { id = 0, displayName = "Sniper",          item = "sniper",         ammoItem = "sniperAmmo",  ammoAmount = 20 },
	Molotov        = { id = 0, displayName = "Molotov",         item = "",               ammoItem = nil,           ammoAmount = 0 },
	RPG            = { id = 0, displayName = "RPG",             item = "rpg",            ammoItem = nil,           ammoAmount = 0 },
}

ProductConfig.Items = {
	Armor    = { id = 0, displayName = "Armor",       itemId = "bodyarmor", count = 1 },
	Bandages = { id = 0, displayName = "5x Bandages", itemId = "bandage",   count = 5 },
}

ProductConfig.Boosts = {
	SafeMode    = { id = 0, displayName = "20 min Safe Mode",    durationSeconds = 1200 },
	DoubleMoney = {
		id = 0, displayName = "20 min Double Money", durationSeconds = 1200, multiplier = 2,
		-- working/job income that gets doubled (stacks with Vice Premium)
		sources = { fishing = true, sell = true, quest = true, car_sale = true },
	},
}

return ProductConfig
