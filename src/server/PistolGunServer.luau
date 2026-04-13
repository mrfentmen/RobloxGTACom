-- Pistol Gun Server Script with Ammo Management
-- Place inside the Tool as "GunScript_Server" (Script, not LocalScript)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local InventoryService = require(ServerScriptService:WaitForChild("InventoryService"))

local function ensureRemote(parent, className, name)
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local obj = Instance.new(className)
	obj.Name = name
	obj.Parent = parent
	return obj
end

-- Get AmmoManager
local AmmoManager
if _G.AmmoManager then
	AmmoManager = _G.AmmoManager
else
	print("[PistolGunServer] Waiting for AmmoManager...")
	while not _G.AmmoManager do
		game:GetService("RunService").Heartbeat:wait()
	end
	AmmoManager = _G.AmmoManager
end

print("[PistolGunServer] AmmoManager loaded successfully")

-- Host ammo remotes globally so mixed tool setups can still consume ammo.
local RemotesFolder = ReplicatedStorage:FindFirstChild("PistolAmmoRemotes")
if not RemotesFolder then
	RemotesFolder = Instance.new("Folder")
	RemotesFolder.Name = "PistolAmmoRemotes"
	RemotesFolder.Parent = ReplicatedStorage
end

local UseAmmo = ensureRemote(RemotesFolder, "RemoteFunction", "UseAmmo")
local ChangeAmmoAndClip = ensureRemote(RemotesFolder, "RemoteEvent", "ChangeAmmoAndClip")
local GetAmmoState = ensureRemote(RemotesFolder, "RemoteFunction", "GetAmmoState")

local AMMO_TYPE = "pistolammo"

-- Handle ammo consumption request from client
UseAmmo.OnServerInvoke = function(Player, ammoType, amount)
	if not Player or not ammoType or not amount then
		print("[PistolGunServer] Invalid UseAmmo call: Player=" .. tostring(Player) .. ", ammoType=" .. tostring(ammoType) .. ", amount=" .. tostring(amount))
		return false
	end
	
	local remainingAmmo = InventoryService.GetCarriedCount(Player, ammoType)
	print("[PistolGunServer] Ammo check for " .. Player.Name .. ": " .. remainingAmmo)
	ChangeAmmoAndClip:FireClient(Player, remainingAmmo, remainingAmmo > 0)
	return remainingAmmo >= amount
end

GetAmmoState.OnServerInvoke = function(Player, ammoType)
	local queryType = ammoType or AMMO_TYPE
	return InventoryService.GetCarriedCount(Player, queryType)
end
