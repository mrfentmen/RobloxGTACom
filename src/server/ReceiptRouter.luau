--[[
	ReceiptRouter
	The single owner of MarketplaceService.ProcessReceipt for the whole game.
	Services register a handler per developer-product id:

		ReceiptRouter.RegisterHandler(productId, function(player, receiptInfo)
			-- grant the thing; return true on success, false to retry later
		end)

	Adds central idempotency: each granted PurchaseId is recorded (DataStore +
	in-memory), so a product is never granted twice even across rejoins.
]]
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local DataStoreAdapter = require(script.Parent.DataStoreAdapter)

local ReceiptRouter = {}

local handlers = {}        -- [productId:number] = function(player, receiptInfo) -> boolean
local processedCache = {}  -- [userId] = { [purchaseId] = true }
local historyStore = nil

local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
local RETRY = Enum.ProductPurchaseDecision.NotProcessedYet

function ReceiptRouter.RegisterHandler(productId, handler)
	productId = tonumber(productId)
	if not productId or typeof(handler) ~= "function" then
		return
	end
	if handlers[productId] then
		warn("[ReceiptRouter] handler already registered for product " .. tostring(productId) .. " (overwriting)")
	end
	handlers[productId] = handler
end

local function alreadyGranted(userId, purchaseId)
	local cache = processedCache[userId]
	if cache and cache[purchaseId] then
		return true
	end
	if historyStore then
		local ok, val = pcall(function()
			return historyStore:GetAsync(purchaseId)
		end)
		if ok and val then
			return true
		end
	end
	return false
end

local function recordGranted(userId, purchaseId)
	processedCache[userId] = processedCache[userId] or {}
	processedCache[userId][purchaseId] = true
	if historyStore then
		pcall(function()
			historyStore:SetAsync(purchaseId, true)
		end)
	end
end

local function process(receiptInfo)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return RETRY -- player left; Roblox will retry when they return
	end

	if alreadyGranted(receiptInfo.PlayerId, receiptInfo.PurchaseId) then
		return GRANTED
	end

	local handler = handlers[receiptInfo.ProductId]
	if not handler then
		warn("[ReceiptRouter] no handler registered for product " .. tostring(receiptInfo.ProductId))
		return RETRY
	end

	local ok, granted = pcall(handler, player, receiptInfo)
	if not ok then
		warn("[ReceiptRouter] handler error for product " .. tostring(receiptInfo.ProductId) .. ": " .. tostring(granted))
		return RETRY
	end
	if granted == true then
		recordGranted(receiptInfo.PlayerId, receiptInfo.PurchaseId)
		return GRANTED
	end
	return RETRY
end

function ReceiptRouter.Init()
	local ok, store = pcall(function()
		return DataStoreAdapter.GetDataStore("ReceiptHistory")
	end)
	if ok then
		historyStore = store
	else
		warn("[ReceiptRouter] could not open ReceiptHistory datastore; idempotency is in-memory only")
	end

	Players.PlayerRemoving:Connect(function(player)
		processedCache[player.UserId] = nil
	end)

	MarketplaceService.ProcessReceipt = process
end

return ReceiptRouter
