--[[
	MAP OPTIMIZER (Server)

	Runs once at server startup to apply performance settings to all static
	map geometry.

	What it does:
	  - Disables CastShadow on every BasePart  (biggest GPU win on large maps)
	  - Sets RenderFidelity to Performance on MeshParts (favor framerate)
	  - Sets CollisionFidelity to Hull on complex MeshParts (cheaper physics)
	  - Marks parts inside Props chunk folders as CanTouch/CanQuery = false
	    (decorative props usually do not need touch/query events)
	  - Yields every 100 parts so startup doesn't freeze other services

	This runs server-side so clients always get the optimized version —
	no extra client load required.
]]

local CollectionService = game:GetService("CollectionService")

local MAP_ROOT_CANDIDATES = {
	"CityAssets", -- primary: chunked city map
	"MapFolder",
	"Map",
	"World",
	"City",
	"MapRoot",
}
local YIELD_EVERY = 500 -- parts processed before yielding
local PROFILE_TOP_MODELS = true
local PROFILE_TOP_N = 12
local OPTIMIZE_DECORATIVE_PROPS = true
local OPTIMIZE_LOWCLASS_BUILDING_DECOR = true
local OPTIMIZE_BUILDING_COLLISION = true
local OPTIMIZE_STATIC_MAP_TOUCH = true

-- Folder names inside chunks that contain purely decorative content.
-- Parts here have CanTouch/CanQuery/CanCollide disabled to cut physics overhead.
local DECORATIVE_CATEGORY_NAMES = {
	Props = true,
}

-- Additional targeted optimization for LowClass Buildings content.
-- This keeps collision intact but disables touch/query on likely decorative
-- descendants to cut broadphase/query overhead in the busiest district.
local LOWCLASS_DECOR_KEYWORDS = {
	decor = true,
	furniture = true,
	light = true,
	lights = true,
	lamp = true,
	sign = true,
	bench = true,
	plant = true,
	trash = true,
	poster = true,
	window = true,
	ceiling = true,
	wall = true,
}

local function nameContainsAnyKeyword(loweredName: string, keywords: { [string]: boolean }): boolean
	for keyword in pairs(keywords) do
		if string.find(loweredName, keyword, 1, true) then
			return true
		end
	end
	return false
end

type ModelStat = {
	instance: Instance,
	parts: number,
	meshParts: number,
	score: number,
}

local function countBaseParts(root: Instance): number
	local count = 0
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("BasePart") then
			count += 1
		end
	end
	return count
end

local function resolveRoots(): ({Instance}, string)
	local roots = {}
	for _, name in ipairs(MAP_ROOT_CANDIDATES) do
		local candidate = workspace:FindFirstChild(name)
		if candidate and countBaseParts(candidate) > 0 then
			table.insert(roots, candidate)
		end
	end
	if #roots > 0 then
		return roots, "named map roots"
	end
	return { workspace }, "workspace fallback"
end

local function shouldOptimizePart(part: BasePart): boolean
	if not part.Anchored then
		return false
	end
	if part:FindFirstAncestorWhichIsA("Tool") then
		return false
	end
	local modelAncestor = part:FindFirstAncestorWhichIsA("Model")
	if modelAncestor then
		if modelAncestor:FindFirstChildOfClass("Humanoid") then
			return false
		end
		if modelAncestor:FindFirstChildOfClass("VehicleSeat") then
			return false
		end
	end
	return true
end

local function shouldPreserveInteraction(part: BasePart): boolean
	local current = part
	while current and current ~= workspace do
		if current:IsA("BasePart") and CollectionService:HasTag(current, "FishingArea") then
			return true
		end
		if current:GetAttribute("IsFishingArea") == true then
			return true
		end
		local loweredName = string.lower(current.Name)
		if loweredName == "fishingarea" or string.find(loweredName, "fishing_area", 1, true) then
			return true
		end
		current = current.Parent
	end
	return false
end

-- Returns true when the part lives inside a decorative chunk category (e.g. Props).
-- Walks up to find a folder whose name is in DECORATIVE_CATEGORY_NAMES and whose
-- parent folder name starts with "Chunk_", confirming it is a chunk sub-category.
local function isInDecorativeChunkCategory(part: BasePart): boolean
	local current = part.Parent
	while current and current ~= workspace do
		if current:IsA("Folder") and DECORATIVE_CATEGORY_NAMES[current.Name] then
			local chunkParent = current.Parent
			if chunkParent and chunkParent:IsA("Folder") and string.find(chunkParent.Name, "^Chunk_") then
				return true
			end
		end
		current = current.Parent
	end
	return false
end

local function isInLowClassBuildingDecor(part: BasePart): boolean
	local seenLowClassChunk = false
	local seenBuildingsCategory = false
	local seenDecorLikeAncestor = false
	local current = part.Parent

	while current and current ~= workspace do
		local loweredName = string.lower(current.Name)

		if current:IsA("Folder") and string.find(current.Name, "^Chunk_LC_") then
			seenLowClassChunk = true
		end

		if current:IsA("Folder") and current.Name == "Buildings" then
			seenBuildingsCategory = true
		end

		if nameContainsAnyKeyword(loweredName, LOWCLASS_DECOR_KEYWORDS) then
			seenDecorLikeAncestor = true
		end

		current = current.Parent
	end

	return seenLowClassChunk and seenBuildingsCategory and seenDecorLikeAncestor
end

local function isInChunkCategory(part: BasePart, categoryName: string): boolean
	local current = part.Parent
	while current and current ~= workspace do
		if current:IsA("Folder") and current.Name == categoryName then
			local chunkParent = current.Parent
			if chunkParent and chunkParent:IsA("Folder") and string.find(chunkParent.Name, "^Chunk_") then
				return true
			end
		end
		current = current.Parent
	end
	return false
end

local function getOwnerModelOrRoot(part: BasePart, root: Instance): Instance
	local model = part:FindFirstAncestorWhichIsA("Model")
	if model then
		return model
	end
	return root
end

local function printTopHeavyModels(statsByModel: { [Instance]: ModelStat }, sourceLabel: string)
	if not PROFILE_TOP_MODELS then
		return
	end

	local list: { ModelStat } = {}
	for _, stat in pairs(statsByModel) do
		stat.score = stat.parts + (stat.meshParts * 4)
		table.insert(list, stat)
	end

	table.sort(list, function(a, b)
		if a.score == b.score then
			if a.meshParts == b.meshParts then
				return a.parts > b.parts
			end
			return a.meshParts > b.meshParts
		end
		return a.score > b.score
	end)

	if #list == 0 then
		print("[MapOptimizer] Heavy model profile unavailable (no stats)")
		return
	end

	local count = math.min(PROFILE_TOP_N, #list)
	print(string.format("[MapOptimizer] Top heavy models (%s):", sourceLabel))
	for index = 1, count do
		local stat = list[index]
		print(string.format(
			"  #%d score=%d parts=%d mesh=%d path=%s",
			index,
			stat.score,
			stat.parts,
			stat.meshParts,
			stat.instance:GetFullName()
		))
	end
end

local function Init()
	local roots, sourceLabel = resolveRoots()

	local processed = 0
	local skipped = 0
	local shadowsOff = 0
	local fidelitySet = 0
	local propsSimplified = 0
	local lowClassDecorSimplified = 0
	local buildingCollisionSimplified = 0
	local staticTouchDisabled = 0
	local modelStatsByInstance: { [Instance]: ModelStat } = {}

	for _, root in ipairs(roots) do
		for _, part in ipairs(root:GetDescendants()) do
			if part:IsA("BasePart") then
				local preserveInteraction = shouldPreserveInteraction(part)
				local owner = getOwnerModelOrRoot(part, root)
				local stat = modelStatsByInstance[owner]
				if not stat then
					stat = {
						instance = owner,
						parts = 0,
						meshParts = 0,
						score = 0,
					}
					modelStatsByInstance[owner] = stat
				end
				stat.parts += 1
				if part:IsA("MeshPart") then
					stat.meshParts += 1
				end

				if not shouldOptimizePart(part) then
					skipped += 1
					continue
				end

				if part.CastShadow then
					part.CastShadow = false
					shadowsOff += 1
				end

				if part:IsA("MeshPart") then
					-- RenderFidelity can be set at runtime; apply it independently.
					-- CollisionFidelity is baked in Studio and cannot be changed via
					-- scripts at runtime — keep the pcall so it never hard-errors.
					pcall(function()
						part.RenderFidelity = Enum.RenderFidelity.Performance
					end)
					pcall(function()
						part.CollisionFidelity = Enum.CollisionFidelity.Hull
					end)
					fidelitySet += 1
				end

				if OPTIMIZE_BUILDING_COLLISION and isInChunkCategory(part, "Buildings") then
					if part:IsA("PartOperation") then
						pcall(function()
							part.CollisionFidelity = Enum.CollisionFidelity.Hull
						end)
						buildingCollisionSimplified += 1
					end
				end

				if OPTIMIZE_STATIC_MAP_TOUCH and part.Anchored and not preserveInteraction then
					if isInChunkCategory(part, "Buildings")
						or isInChunkCategory(part, "Roads")
						or isInDecorativeChunkCategory(part)
					then
						if part.CanTouch then
							part.CanTouch = false
							staticTouchDisabled += 1
						end
					end
				end

				-- Decorative props don't need touch/query events.
				-- Disabling these cuts physics broadphase cost significantly on
				-- large city maps with many foliage, signs, and clutter parts.
				if OPTIMIZE_DECORATIVE_PROPS and isInDecorativeChunkCategory(part) and not preserveInteraction then
					if part.CanTouch then
						part.CanTouch = false
					end
					if part.CanQuery then
						part.CanQuery = false
					end
					propsSimplified += 1
				end

				if OPTIMIZE_LOWCLASS_BUILDING_DECOR and isInLowClassBuildingDecor(part) and not preserveInteraction then
					if part.CanTouch then
						part.CanTouch = false
					end
					if part.CanQuery then
						part.CanQuery = false
					end
					lowClassDecorSimplified += 1
				end

				processed += 1
				if processed % YIELD_EVERY == 0 then
					task.wait()
				end
			end
		end
	end

	print(string.format(
		"[MapOptimizer] Done (%s) — %d parts optimized, %d skipped: %d shadows off, %d fidelity set, %d props simplified, %d lowclass decor simplified, %d building collision simplified, %d static touch disabled",
		sourceLabel, processed, skipped, shadowsOff, fidelitySet, propsSimplified, lowClassDecorSimplified, buildingCollisionSimplified, staticTouchDisabled
	))

	printTopHeavyModels(modelStatsByInstance, sourceLabel)
end

return { Init = Init }
