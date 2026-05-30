--[[
	SubscriptionService (server)
	Tracks Vice Premium subscription status and applies its perks:
	  - 1.5x (1.6x in-group) on eligible income, via MoneyService earn provider
	  - 10% off all purchases, via MoneyService spend-discount provider
	  - Verified checkmark, via the VicePremium attribute (PhoneService reads it)
	Replicates status to clients through the VicePremium player attribute.
]]
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SubscriptionConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SubscriptionConfig"))
local MoneyService = require(script.Parent.MoneyService)

local SubscriptionService = {}
local VICE = SubscriptionConfig.VicePremium
local activeCache = {} -- [userId] = bool

local function setActive(player, active)
	active = active and true or false
	activeCache[player.UserId] = active
	player:SetAttribute(VICE.attribute, active)
end

function SubscriptionService:HasVicePremium(player)
	if not player then return false end
	local c = activeCache[player.UserId]
	if c ~= nil then return c end
	return player:GetAttribute(VICE.attribute) == true
end

local function isInGroup(player)
	if not VICE.groupId or VICE.groupId <= 0 then return false end
	local ok, res = pcall(function() return player:IsInGroup(VICE.groupId) end)
	return ok and res == true
end

function SubscriptionService:GetEarnMultiplier(player)
	if not self:HasVicePremium(player) then return 1 end
	return isInGroup(player) and VICE.groupMultiplier or VICE.multiplier
end

local function refresh(player)
	if not VICE.subscriptionId or VICE.subscriptionId == "" then
		-- Not configured: leave the attribute alone so it can be toggled in Studio.
		return
	end
	local ok, status = pcall(function()
		return MarketplaceService:GetUserSubscriptionStatusAsync(player, VICE.subscriptionId)
	end)
	if ok and status then
		setActive(player, status.IsSubscribed == true)
	end
end

local function registerProviders()
	-- Earnings multiplier on eligible (job/work) income.
	MoneyService.RegisterEarnMultiplierProvider(function(player, source)
		if not source or not VICE.earnSources[source] then
			return 1
		end
		return SubscriptionService:GetEarnMultiplier(player)
	end)

	-- 10% off all purchases (TrySpendMoney path: guns, cars, property, items).
	MoneyService.RegisterSpendDiscountProvider(function(player, amount)
		if SubscriptionService:HasVicePremium(player) then
			return VICE.discount or 0
		end
		return 0
	end)
end

function SubscriptionService.Init()
	registerProviders()

	if MarketplaceService.PromptSubscriptionPurchaseFinished then
		MarketplaceService.PromptSubscriptionPurchaseFinished:Connect(function(player, subscriptionId, didTryPurchasing)
			if subscriptionId == VICE.subscriptionId then
				task.spawn(refresh, player)
			end
		end)
	end

	Players.PlayerAdded:Connect(function(p) task.spawn(refresh, p) end)
	Players.PlayerRemoving:Connect(function(p) activeCache[p.UserId] = nil end)
	for _, p in ipairs(Players:GetPlayers()) do task.spawn(refresh, p) end
end

return SubscriptionService
