--[[
	ProductService — registers all developer-product handlers with ReceiptRouter.
	Handlers only register when their id > 0 (configured on the dashboard).
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProductConfig   = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ProductConfig"))
local ReceiptRouter   = require(script.Parent.ReceiptRouter)
local MoneyService    = require(script.Parent.MoneyService)
local InventoryService= require(script.Parent.InventoryService)
local BoostService    = require(script.Parent.BoostService)

local ProductService = {}

local function reg(id, handler)
	if id and id > 0 then
		ReceiptRouter.RegisterHandler(id, handler)
	end
end

local function registerCurrency()
	for _, def in pairs(ProductConfig.Currency) do
		local amount = tonumber(def.amount) or 0
		reg(def.id, function(player)
			if amount <= 0 then return false end
			MoneyService.AddMoney(player, amount) -- no source => purchased cash never multiplied
			return true
		end)
	end
end

local function registerWeapons()
	for _, def in pairs(ProductConfig.Weapons) do
		local item, ammoItem, ammoAmount = def.item, def.ammoItem, def.ammoAmount
		reg(def.id, function(player)
			if not item or item == "" then
				warn("[ProductService] weapon product has no item id: " .. tostring(def.displayName))
				return false
			end
			local ok = pcall(function()
				InventoryService.GrantCarriedItem(player, item, 1)
				if ammoItem and (ammoAmount or 0) > 0 then
					InventoryService.GrantCarriedItem(player, ammoItem, ammoAmount)
				end
			end)
			return ok
		end)
	end
end

local function registerItems()
	for _, def in pairs(ProductConfig.Items) do
		local itemId, count = def.itemId, def.count or 1
		reg(def.id, function(player)
			if not itemId or itemId == "" then return false end
			local ok = pcall(function()
				InventoryService.GrantCarriedItem(player, itemId, count)
			end)
			return ok
		end)
	end
end

local function registerBoosts()
	local sm = ProductConfig.Boosts.SafeMode
	reg(sm.id, function(player)
		BoostService.GiveSafeMode(player, sm.durationSeconds)
		return true
	end)
	local dm = ProductConfig.Boosts.DoubleMoney
	reg(dm.id, function(player)
		BoostService.GiveDoubleMoney(player, dm.durationSeconds)
		return true
	end)
end

function ProductService.Init()
	registerCurrency()
	registerWeapons()
	registerItems()
	registerBoosts()
end

return ProductService
