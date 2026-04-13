-- AmmoManager Init Script
-- Place this as a Script in ServerScriptService to initialize the ammo system
-- Name it "AmmoManagerInit" or similar

local AmmoManager = require(script.Parent:WaitForChild("AmmoManager"))
local InventoryService = require(script.Parent:WaitForChild("InventoryService"))
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Make it globally accessible so other scripts can require it
_G.AmmoManager = AmmoManager

local function ensureRemote(parent, className, name)
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local remote = Instance.new(className)
	remote.Name = name
	remote.Parent = parent
	return remote
end

local remotesFolder = ReplicatedStorage:FindFirstChild("PistolAmmoRemotes")
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "PistolAmmoRemotes"
	remotesFolder.Parent = ReplicatedStorage
end

local UseAmmo = ensureRemote(remotesFolder, "RemoteFunction", "UseAmmo")
local ChangeAmmoAndClip = ensureRemote(remotesFolder, "RemoteEvent", "ChangeAmmoAndClip")
local GetAmmoState = ensureRemote(remotesFolder, "RemoteFunction", "GetAmmoState")
local ReloadAmmo = ensureRemote(remotesFolder, "RemoteFunction", "ReloadAmmo")
local GetWeaponDurability = ensureRemote(remotesFolder, "RemoteFunction", "GetWeaponDurability")
local ConsumeWeaponDurability = ensureRemote(remotesFolder, "RemoteFunction", "ConsumeWeaponDurability")

UseAmmo.OnServerInvoke = function(player, ammoType, amount)
	if not player or not ammoType or not amount then
		return false
	end

	if type(amount) ~= "number" or amount <= 0 then
		return false
	end

	local remaining = InventoryService.GetCarriedCount(player, ammoType)
	ChangeAmmoAndClip:FireClient(player, remaining, remaining > 0)
	return remaining >= amount
end

GetAmmoState.OnServerInvoke = function(player, ammoType)
	local queryType = ammoType or "pistolammo"
	return InventoryService.GetCarriedCount(player, queryType)
end

-- Handle reload request (refill clip from inventory reserve)
ReloadAmmo.OnServerInvoke = function(Player, ammoType, amountToReload)
	if not Player or not ammoType or not amountToReload or amountToReload <= 0 then
		return 0
	end

	local availableAmmo = InventoryService.GetCarriedCount(Player, ammoType)
	local reloadAmount = math.min(amountToReload, availableAmmo)

	if reloadAmount <= 0 then
		ChangeAmmoAndClip:FireClient(Player, availableAmmo, availableAmmo > 0)
		return 0
	end

	local consumed = InventoryService.TryConsumeCarriedUnchecked(Player, ammoType, reloadAmount)
	if not consumed then
		local remainingOnFail = InventoryService.GetCarriedCount(Player, ammoType)
		ChangeAmmoAndClip:FireClient(Player, remainingOnFail, remainingOnFail > 0)
		return 0
	end

	local remainingAmmo = InventoryService.GetCarriedCount(Player, ammoType)
	ChangeAmmoAndClip:FireClient(Player, remainingAmmo, remainingAmmo > 0)
	return reloadAmount
end

GetWeaponDurability.OnServerInvoke = function(player, weaponItemId)
	if not player or typeof(weaponItemId) ~= "string" then
		return nil
	end

	local durability, maxDurability, broken = InventoryService.GetEquippedWeaponDurability(player, weaponItemId)
	if durability == nil or maxDurability == nil then
		return nil
	end

	return {
		durability = durability,
		maxDurability = maxDurability,
		broken = broken == true,
	}
end

ConsumeWeaponDurability.OnServerInvoke = function(player, weaponItemId, amount)
	if not player or typeof(weaponItemId) ~= "string" then
		return {
			success = false,
			broken = true,
		}
	end

	local success, durability, maxDurability, broken = InventoryService.ConsumeEquippedWeaponDurability(player, weaponItemId, amount)
	return {
		success = success == true,
		durability = durability,
		maxDurability = maxDurability,
		broken = broken == true,
	}
end

print("[AmmoManagerInit] Global pistol ammo remotes initialized")

return true
