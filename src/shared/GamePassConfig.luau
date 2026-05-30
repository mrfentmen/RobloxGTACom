--[[
	GamePassConfig
	One-time game passes only. (Vice Premium is a recurring subscription -> see
	SubscriptionConfig. Repeatable items -> see ProductConfig.)
	Fill real ids from the Creator Dashboard; id <= 0 = not configured.
	Server reads ownership via GamePassService; clients read player:GetAttribute("GP_<Key>").
]]
local GamePassConfig = {}

GamePassConfig.AttributePrefix = "GP_"

GamePassConfig.Passes = {
	SkipCrate = {
		id = 0,
		displayName = "Skip Crate Spinning",
		priceHint = 199,
		enabled = true,
	},
}

return GamePassConfig
