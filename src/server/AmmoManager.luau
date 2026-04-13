local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Player ammo inventory: { [userId] = { [ammoType] = amount } }
local PlayerAmmoInventory = {}

local AmmoManager = {}

-- Define ammo types and their item IDs
local AMMO_TYPES = {
	pistolammo = {
		displayName = "Pistol Ammo",
		weapons = { "pistol", "glock", "deserteagle", "revolver", "m1911", "silencedpistol" },
	},
	smgammo = {
		displayName = "SMG Ammo",
		weapons = { "uzi", "mp5", "tec9" },
	},
	rifleammo = {
		displayName = "Rifle Ammo",
		weapons = { "m4a1", "ak47", "scarl" },
	},
	arammo = {
		displayName = "AR Ammo",
		weapons = { "ar" },
	},
	shotgunammo = {
		displayName = "Shotgun Ammo",
		weapons = { "pump", "tactical", "doublebarrel" },
	},
	sniperAmmo = {
		displayName = "Sniper Ammo",
		weapons = { "sniper" },
	},
}

local function getPlayerAmmoInventory(player)
	local userId = player.UserId
	if not PlayerAmmoInventory[userId] then
		PlayerAmmoInventory[userId] = {}
		for ammoType, _ in pairs(AMMO_TYPES) do
			PlayerAmmoInventory[userId][ammoType] = 0
		end
	end
	return PlayerAmmoInventory[userId]
end

local function addAmmoToPlayer(player, ammoType, amount)
	if not AMMO_TYPES[ammoType] then
		warn("Unknown ammo type:", ammoType)
		return false
	end
	
	local inventory = getPlayerAmmoInventory(player)
	inventory[ammoType] = (inventory[ammoType] or 0) + amount
	
	return true
end

local function removeAmmoFromPlayer(player, ammoType, amount)
	if not AMMO_TYPES[ammoType] then
		return false
	end
	
	local inventory = getPlayerAmmoInventory(player)
	local currentAmmo = inventory[ammoType] or 0
	
	if currentAmmo < amount then
		return false
	end
	
	inventory[ammoType] = currentAmmo - amount
	return true
end

local function getAmmoForPlayer(player, ammoType)
	if not AMMO_TYPES[ammoType] then
		return 0
	end
	
	local inventory = getPlayerAmmoInventory(player)
	return inventory[ammoType] or 0
end

local function getAmmoTypeForWeapon(weaponId)
	for ammoType, data in pairs(AMMO_TYPES) do
		for _, weapon in ipairs(data.weapons) do
			if weapon == weaponId then
				return ammoType
			end
		end
	end
	return nil
end

-- Handle player leaving
Players.PlayerRemoving:Connect(function(player)
	PlayerAmmoInventory[player.UserId] = nil
end)

-- Public API for ammo operations
function AmmoManager.GiveAmmo(player, ammoType, amount)
	return addAmmoToPlayer(player, ammoType, amount)
end

function AmmoManager.UseAmmo(player, ammoType, amount)
	return removeAmmoFromPlayer(player, ammoType, amount)
end

function AmmoManager.GetAmmo(player, ammoType)
	return getAmmoForPlayer(player, ammoType)
end

function AmmoManager.GetAmmoTypeForWeapon(weaponId)
	return getAmmoTypeForWeapon(weaponId)
end

function AmmoManager.GetAmmoTypes()
	return AMMO_TYPES
end

function AmmoManager.GetPlayerInventory(player)
	return getPlayerAmmoInventory(player)
end

-- Initialize existing players
for _, player in ipairs(Players:GetPlayers()) do
	getPlayerAmmoInventory(player)
end

Players.PlayerAdded:Connect(function(player)
	getPlayerAmmoInventory(player)
end)

return AmmoManager
