--[[
	SubscriptionConfig
	Recurring subscriptions. Vice Premium is a monthly Roblox Subscription
	(create it on the Creator Dashboard > Monetization > Subscriptions, then
	paste its id below). While subscriptionId is empty it is treated as "not
	subscribed" live, but the VicePremium attribute can be toggled in Studio
	for testing.
]]
local SubscriptionConfig = {}

SubscriptionConfig.VicePremium = {
	subscriptionId = "",            -- TODO: e.g. "EXP1234567890" from the dashboard
	groupId        = 256574334,     -- in-group players get the higher multiplier
	attribute      = "VicePremium", -- replicated to clients for the checkmark / store UI

	multiplier      = 1.5,  -- 1.5x on eligible income
	groupMultiplier = 1.6,  -- 1.6x if also in the group
	discount        = 0.10, -- 10% off all purchases

	-- Income sources that get the Vice Premium bonus ("jobs / working" income).
	-- These are the legit earn tags currently emitted by the game. Adjust to
	-- match exactly which streams you consider "jobs".
	earnSources = {
		fishing  = true,
		sell     = true,
		quest    = true,
		car_sale = true,
	},
}

return SubscriptionConfig
