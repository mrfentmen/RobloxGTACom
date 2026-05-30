--[[
	BoostService — timed consumable boosts driven by player attributes:
	  DoubleMoney / DoubleMoneyUntil  -> earnings x2 on working income
	  SafeMode    / SafeModeUntil     -> CombatService blocks all damage to/from
	Buying again extends the active timer. Booleans are cleared on expiry.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProductConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ProductConfig"))
local MoneyService = require(script.Parent.MoneyService)

local BoostService = {}
local DOUBLE_SOURCES = ProductConfig.Boosts.DoubleMoney.sources or {}

local function isActive(player, kind)
	if not player then return false end
	local untilT = player:GetAttribute(kind .. "Until")
	return typeof(untilT) == "number" and os.time() < untilT
end

function BoostService:IsActive(player, kind)
	return isActive(player, kind)
end

local function activate(player, kind, duration)
	local now = os.time()
	local current = player:GetAttribute(kind .. "Until")
	local base = math.max(typeof(current) == "number" and current or 0, now)
	local newUntil = base + duration
	player:SetAttribute(kind .. "Until", newUntil)
	player:SetAttribute(kind, true)
	task.delay((newUntil - now) + 0.5, function()
		if player and player.Parent then
			local exp = player:GetAttribute(kind .. "Until")
			if typeof(exp) ~= "number" or os.time() >= exp then
				player:SetAttribute(kind, false)
			end
		end
	end)
end

function BoostService.GiveDoubleMoney(player, duration)
	activate(player, "DoubleMoney", duration or ProductConfig.Boosts.DoubleMoney.durationSeconds or 1200)
end

function BoostService.GiveSafeMode(player, duration)
	activate(player, "SafeMode", duration or ProductConfig.Boosts.SafeMode.durationSeconds or 1200)
end

function BoostService.Init()
	-- Double money: stacks multiplicatively with Vice Premium.
	MoneyService.RegisterEarnMultiplierProvider(function(player, source)
		if not source or not DOUBLE_SOURCES[source] then return 1 end
		if isActive(player, "DoubleMoney") then
			return ProductConfig.Boosts.DoubleMoney.multiplier or 2
		end
		return 1
	end)
end

return BoostService
