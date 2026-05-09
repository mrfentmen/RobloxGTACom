--[[
	TagHomeDoors - Studio Command Bar Script
	Run this in the Studio Command Bar (View > Command Bar) or as a Script in ServerScriptService with RunContext = Plugin.

	What it does:
	  1. Finds every Model named "E to Open Door" anywhere in the Workspace.
	  2. For each one, walks its descendants and tags every BasePart with the
	     "BurglaryDoor" CollectionService tag plus the attributes that
	     PropertyOwnershipService / BurglaryService look for.
	  3. Also marks the Model itself with IsHomeDoorModel = true so the server
	     can skip re-scanning.

	After running, open the Properties panel on any door part and confirm you
	see IsBurglaryDoor = true and the tag "BurglaryDoor" in the Tags list.
--]]

local CollectionService = game:GetService("CollectionService")
local DOOR_MODEL_NAME  = "E to Open Door"
local BURGLARY_TAG     = "BurglaryDoor"

local function tagDoorModel(model)
	-- Mark the model container itself.
	model:SetAttribute("IsHomeDoorModel", true)

	-- Find the "Door" child (the moving panel) — tag its BaseParts.
	-- Also fall back to tagging ALL BaseParts in the model so nothing is missed.
	local tagged = 0
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			-- Skip the base/floor slab if it is very flat (< 0.5 studs tall in any axis).
			-- The actual door panel will be taller.  Adjust threshold if needed.
			local minDim = math.min(desc.Size.X, desc.Size.Y, desc.Size.Z)
			local isDoorPanel = minDim >= 0.2  -- nearly every non-paper-thin part qualifies

			if isDoorPanel then
				CollectionService:AddTag(desc, BURGLARY_TAG)
				desc:SetAttribute("IsBurglaryDoor",              true)
				desc:SetAttribute("IsHomeDoor",                  true)
				desc:SetAttribute("RequirePurchaseForOwnership", true)
				desc.CanCollide = true
				desc.CanQuery   = true
				tagged += 1
			end
		end
	end
	return tagged
end

-- Walk entire workspace tree.
local modelsFound = 0
local partsTagged = 0

local function scanContainer(container)
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Model") and child.Name == DOOR_MODEL_NAME then
			modelsFound += 1
			partsTagged += tagDoorModel(child)
		end
		-- Recurse regardless so we find nested models too.
		scanContainer(child)
	end
end

scanContainer(workspace)

print(string.format(
	"[TagHomeDoors] Done. Found %d '%s' models, tagged %d BaseParts with '%s'.",
	modelsFound, DOOR_MODEL_NAME, partsTagged, BURGLARY_TAG
))

if modelsFound == 0 then
	warn("[TagHomeDoors] No models named '" .. DOOR_MODEL_NAME .. "' were found in Workspace. " ..
		"Make sure the doors are loaded before running this script.")
end
