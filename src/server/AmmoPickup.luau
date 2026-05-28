-- Ammo Pickup Service
-- Runs from ServerScriptService and binds touch handlers to ammo pickup parts in Workspace.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local InventoryService = require(script.Parent:WaitForChild("InventoryService"))

local DEFAULT_AMMO_TYPE = "pistolammo"
local DEFAULT_AMMO_AMOUNT = 30
local PICKUP_COOLDOWN = 1
local INITIAL_SCAN_YIELD_INTERVAL = 500

local KNOWN_AMMO_NAMES = {
	pistolammo = true,
	smgammo = true,
	rifleammo = true,
	arammo = true,
	shotgunammo = true,
	sniperammo = true,
}

local boundPickups = {}
local claimedPickups = {}

local function normalizeName(name)
	return string.lower(string.gsub(name or "", "%s+", ""))
end

local function isPotentialPickupInstance(instance)
	if not instance then
		return false
	end

	local ammoType = instance:GetAttribute("AmmoType")
	if type(ammoType) == "string" and ammoType ~= "" then
		return true
	end

	return KNOWN_AMMO_NAMES[normalizeName(instance.Name)] == true
end

local function findCharacterFromHit(hit)
	if not hit then
		return nil
	end

	local candidate = hit.Parent
	if candidate and candidate:FindFirstChildOfClass("Humanoid") then
		return candidate
	end

	if candidate and candidate.Parent and candidate.Parent:FindFirstChildOfClass("Humanoid") then
		return candidate.Parent
	end

	return nil
end

local function readConfigFromInstance(instance)
	if not instance then
		return nil, nil
	end

	local ammoType = instance:GetAttribute("AmmoType")
	local ammoAmount = instance:GetAttribute("AmmoAmount")
	if type(ammoType) == "string" then
		return string.lower(ammoType), tonumber(ammoAmount) or DEFAULT_AMMO_AMOUNT
	end

	return nil, nil
end

local function resolvePickupConfig(instance)
	local current = instance
	local matchedContainer = nil
	local matchedType = nil
	local matchedAmount = nil

	while current and current ~= Workspace do
		local ammoType, ammoAmount = readConfigFromInstance(current)
		if ammoType then
			matchedContainer = current
			matchedType = ammoType
			matchedAmount = ammoAmount
		end

		if not matchedType and normalizeName(current.Name) == "pistolammo" then
			matchedContainer = current
			matchedType = "pistolammo"
			matchedAmount = DEFAULT_AMMO_AMOUNT
		end

		current = current.Parent
	end

	return matchedContainer, matchedType, matchedAmount
end

local function resolveTouchPart(pickupContainer)
	if pickupContainer:IsA("BasePart") then
		return pickupContainer
	end

	if pickupContainer:IsA("Model") then
		if pickupContainer.PrimaryPart then
			return pickupContainer.PrimaryPart
		end

		for _, descendant in ipairs(pickupContainer:GetDescendants()) do
			if descendant:IsA("BasePart") then
				return descendant
			end
		end
	end

	return nil
end

local function fireAmmoUpdate(player, ammoType)
	local remotesFolder = ReplicatedStorage:FindFirstChild("PistolAmmoRemotes")
	if not remotesFolder then
		return
	end

	local changeAmmoEvent = remotesFolder:FindFirstChild("ChangeAmmoAndClip")
	if changeAmmoEvent and changeAmmoEvent:IsA("RemoteEvent") then
		local updatedAmmo = InventoryService.GetCarriedCount(player, ammoType)
		changeAmmoEvent:FireClient(player, updatedAmmo, updatedAmmo > 0)
	end
end

local function bindPickup(part)
	if part:FindFirstAncestorOfClass("Tool") then
		return
	end

	local characterModel = part:FindFirstAncestorOfClass("Model")
	if characterModel and characterModel:FindFirstChildOfClass("Humanoid") then
		return
	end

	local pickupContainer, ammoType, ammoAmount = resolvePickupConfig(part)
	if not pickupContainer or not ammoType then
		return
	end

	if boundPickups[pickupContainer] then
		return
	end

	local touchPart = resolveTouchPart(pickupContainer)
	if not touchPart then
		return
	end

	boundPickups[pickupContainer] = true

	touchPart.Touched:Connect(function(hit)
		if claimedPickups[pickupContainer] then
			return
		end

		local character = findCharacterFromHit(hit)
		if not character then
			return
		end

		local player = Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end

		claimedPickups[pickupContainer] = true

		local granted = InventoryService.GrantCarriedItem(player, ammoType, ammoAmount)
		if granted <= 0 then
			claimedPickups[pickupContainer] = nil
			warn("[AmmoPickup] Failed to grant pickup:", ammoType)
			return
		end

		fireAmmoUpdate(player, ammoType)
		print("[AmmoPickup] " .. player.Name .. " picked up " .. granted .. " " .. ammoType)

		if pickupContainer ~= Workspace then
			pickupContainer:Destroy()
		else
			touchPart:Destroy()
		end
	end)
end

Workspace.DescendantAdded:Connect(function(descendant)
	if (descendant:IsA("BasePart") or descendant:IsA("Model")) and isPotentialPickupInstance(descendant) then
		bindPickup(descendant)
	end
end)

task.spawn(function()
	local initialScanCount = 0
	for _, descendant in ipairs(Workspace:GetDescendants()) do
		if (descendant:IsA("BasePart") or descendant:IsA("Model")) and isPotentialPickupInstance(descendant) then
			bindPickup(descendant)
		end

		initialScanCount += 1
		if initialScanCount % INITIAL_SCAN_YIELD_INTERVAL == 0 then
			task.wait()
		end
	end
end)

print("[AmmoPickup] Global pickup service initialized")

return true
