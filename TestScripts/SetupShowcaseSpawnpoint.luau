--[[
	SetupShowcaseSpawnpoint - Studio Command Bar Script
	Run in Roblox Studio Command Bar (View > Command Bar).

	Select the ShowcaseSpawnpoint BasePart in the Explorer, then run this script.
	It stamps all showcase attributes with their defaults so you can tune them
	in the Properties > Attributes panel while the game is running.
--]]

local Selection = game:GetService("Selection")
local RunService = game:GetService("RunService")

local OVERWRITE_EXISTING_ATTRIBUTES = true

if not RunService:IsStudio() then
	error("[SetupShowcaseSpawnpoint] This script is intended for Roblox Studio only.")
end

local ATTRIBUTES = {
	-- Camera
	{ name = "ShowcaseCamLookHeight",  value = 2.0,    desc = "Y-offset of camera look-at point" },
	{ name = "ShowcaseCamHeight",      value = 10.0,   desc = "Y-offset of camera above spawn" },
	{ name = "ShowcaseCamDistance",    value = 0.0,    desc = "Z-distance from spawn (forward/back)" },
	{ name = "ShowcaseCamOffsetX",     value = 5.0,    desc = "Camera X offset (left/right)" },
	{ name = "ShowcaseCamOffsetZ",     value = 0.0,    desc = "Camera Z offset (extra depth)" },
	{ name = "ShowcaseCamFov",         value = 45.0,   desc = "Camera field of view (degrees)" },

	-- Car position offset from spawn point
	{ name = "ShowcaseCarOffsetX",     value = 2.0,    desc = "Car X offset from spawn" },
	{ name = "ShowcaseCarOffsetY",     value = 0.0,    desc = "Car Y offset from spawn" },
	{ name = "ShowcaseCarOffsetZ",     value = 0.0,    desc = "Car Z offset from spawn" },

	-- Car rotation (Euler angles, degrees)
	{ name = "ShowcaseCarPitch",       value = 0.0,    desc = "Car pitch rotation (degrees)" },
	{ name = "ShowcaseCarYaw",         value = 0.0,    desc = "Car yaw rotation (degrees)" },
	{ name = "ShowcaseCarRoll",        value = -90.0,  desc = "Car roll rotation (degrees)" },

	-- Car display scale (1 = full size, 0.5 = half size)
	{ name = "ShowcaseCarScale",       value = 0.5,    desc = "Preview car scale (1=full, 0.5=half)" },

	-- Spin rotation
	{ name = "ShowcaseSpinEnabled",    value = true,   desc = "Enable/disable spin animation" },
	{ name = "ShowcaseSpinSpeedDeg",   value = 20.0,   desc = "Spin speed in degrees/second" },
	{ name = "ShowcaseSpinAxisX",      value = 0.0,    desc = "Spin axis X (normalized)" },
	{ name = "ShowcaseSpinAxisY",      value = 1.0,    desc = "Spin axis Y (normalized, default=up)" },
	{ name = "ShowcaseSpinAxisZ",      value = 0.0,    desc = "Spin axis Z (normalized)" },
	{ name = "ShowcaseSpinSpace",      value = "Local", desc = "Spin space: 'Local' or 'World'" },
}

local selected = Selection:Get()
if #selected == 0 then
	warn("[SetupShowcaseSpawnpoint] Nothing selected. Select the ShowcaseSpawnpoint Part first.")
	return
end

local processed = 0
for _, instance in ipairs(selected) do
	if not instance:IsA("BasePart") then
		warn(string.format("[SetupShowcaseSpawnpoint] Skipping '%s' — not a BasePart.", instance:GetFullName()))
		continue
	end

	for _, attr in ipairs(ATTRIBUTES) do
		if OVERWRITE_EXISTING_ATTRIBUTES or instance:GetAttribute(attr.name) == nil then
			instance:SetAttribute(attr.name, attr.value)
		end
	end

	processed += 1
	print(string.format("[SetupShowcaseSpawnpoint] Stamped %d attributes on '%s'.", #ATTRIBUTES, instance:GetFullName()))
end

if processed == 0 then
	warn("[SetupShowcaseSpawnpoint] No BaseParts were processed. Select a BasePart tagged ShowcaseSpawnpoint.")
else
	print(string.format("[SetupShowcaseSpawnpoint] Done. Open Properties > Attributes to tune the showcase in real time."))
end
