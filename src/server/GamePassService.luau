--[[
	GamePassService (server)
	Tracks one-time game pass ownership and replicates it to clients via a
	GP_<Key> player attribute. Perks read ownership through
	GamePassService:Owns(player, "<Key>") (server) or the attribute (client).
]]
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GamePassConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GamePassConfig"))

local GamePassService = {}
local PREFIX = GamePassConfig.AttributePrefix or "GP_"
local ownership = {} -- [userId] = { [passKey] = bool }

local function attrName(passKey)
	return PREFIX .. passKey
end

local function setOwned(player, passKey, owned)
	owned = owned and true or false
	local cache = ownership[player.UserId]
	if not cache then cache = {}; ownership[player.UserId] = cache end
	cache[passKey] = owned
	player:SetAttribute(attrName(passKey), owned)
end

function GamePassService:Owns(player, passKey)
	if not player then return false end
	local cache = ownership[player.UserId]
	if cache and cache[passKey] ~= nil then return cache[passKey] end
	return player:GetAttribute(attrName(passKey)) == true
end

local function findPassKeyById(passId)
	for passKey, entry in pairs(GamePassConfig.Passes) do
		if entry.id and entry.id > 0 and entry.id == passId then
			return passKey
		end
	end
	return nil
end

local function refreshPass(player, passKey, entry)
	if not entry.id or entry.id <= 0 then
		return -- not configured; attribute left for Studio testing
	end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, entry.id)
	end)
	if ok then
		setOwned(player, passKey, owns)
	else
		warn("[GamePassService] ownership check failed for " .. passKey)
	end
end

local function refreshAll(player)
	for passKey, entry in pairs(GamePassConfig.Passes) do
		if entry.enabled ~= false then
			refreshPass(player, passKey, entry)
		end
	end
end

function GamePassService.Init()
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		if not wasPurchased then return end
		local passKey = findPassKeyById(passId)
		if passKey then setOwned(player, passKey, true) end
	end)

	Players.PlayerAdded:Connect(function(player) task.spawn(refreshAll, player) end)
	Players.PlayerRemoving:Connect(function(player) ownership[player.UserId] = nil end)
	for _, player in ipairs(Players:GetPlayers()) do task.spawn(refreshAll, player) end
end

return GamePassService
