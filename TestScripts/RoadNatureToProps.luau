--[[
	RoadNatureToProps

	Moves decorative "Nature" sub-models out of Roads intersections and into
	the chunk's Props folder so they become streamable by distance.

	Pattern targeted:
	  Chunk_XX_*/Roads/<Intersection model>/Nature  →  Chunk_XX_*/Props/Nature_<chunkName>_<index>

	Also catches any child of a Roads model whose name matches NATURE_KEYWORDS.

	CONFIG:
	  DRY_RUN = true   → only prints what would be moved, no changes
	  DRY_RUN = false  → actually reparents the instances

	Safe to run multiple times — already-moved items won't be double-moved
	because they will no longer live under Roads.
]]

local CONFIG = {
	DRY_RUN = false,   -- set to false to apply changes

	-- Names of children inside Roads models to treat as moveable decoration.
	-- Case-insensitive substring match.
	NATURE_KEYWORDS = {
		"nature",
		"foliage",
		"vegetation",
		"plants",
		"trees",
		"shrubs",
		"grass",
	},

	-- Only Roads children that are Models or Folders are eligible (skip BaseParts directly under Roads).
	-- Set to false to also move loose BasePart decorations.
	MODELS_ONLY = true,
}

-- ─── helpers ──────────────────────────────────────────────────────────────────

local function matchesNatureKeyword(name: string): boolean
	local lowered = string.lower(name)
	for _, kw in ipairs(CONFIG.NATURE_KEYWORDS) do
		if string.find(lowered, kw, 1, true) then
			return true
		end
	end
	return false
end

local function ensurePropsFolder(chunkFolder: Instance): Folder
	local existing = chunkFolder:FindFirstChild("Props")
	if existing and existing:IsA("Folder") then
		return existing :: Folder
	end
	if CONFIG.DRY_RUN then
		-- Return a dummy; we won't actually parent to it
		local dummy = Instance.new("Folder")
		dummy.Name = "Props"
		return dummy
	end
	local created = Instance.new("Folder")
	created.Name = "Props"
	created.Parent = chunkFolder
	return created
end

-- ─── main ─────────────────────────────────────────────────────────────────────

local cityAssets = workspace:FindFirstChild("CityAssets")
if not cityAssets then
	error("[RoadNatureToProps] workspace.CityAssets not found")
end

local DISTRICTS = { "LowClassDistrict", "MidClassDistrict", "HighClassDistrict" }

local totalMoved  = 0
local totalDryRun = 0
local totalSkipped = 0

for _, districtName in ipairs(DISTRICTS) do
	local district = cityAssets:FindFirstChild(districtName)
	if not district then
		warn(string.format("[RoadNatureToProps] district not found: %s", districtName))
		continue
	end

	local districtMoved = 0

	for _, chunk in ipairs(district:GetChildren()) do
		if not chunk:IsA("Folder") or not string.find(chunk.Name, "^Chunk_") then
			continue
		end

		local roadsFolder = chunk:FindFirstChild("Roads")
		if not roadsFolder or not roadsFolder:IsA("Folder") then
			continue
		end

		-- Collect candidates first so we don't mutate while iterating
		local toMove: { Instance } = {}

		for _, roadModel in ipairs(roadsFolder:GetChildren()) do
			-- roadModel is e.g. "T Intersection", "Intersection", "Double Lane Road"
			for _, child in ipairs(roadModel:GetChildren()) do
				local eligible = CONFIG.MODELS_ONLY
					and (child:IsA("Model") or child:IsA("Folder"))
					or true

				if eligible and matchesNatureKeyword(child.Name) then
					table.insert(toMove, child)
				end
			end
		end

		if #toMove == 0 then
			continue
		end

		local propsFolder = ensurePropsFolder(chunk)

		for index, item in ipairs(toMove) do
			-- Build a unique name to avoid collisions in Props
			local newName = string.format("PRP_RoadNature_%s_%02d", chunk.Name, index)

			if CONFIG.DRY_RUN then
				totalDryRun += 1
				print(string.format(
					"[DRY-RUN] would move  %s  →  %s/Props/%s",
					item:GetFullName(), chunk.Name, newName
				))
			else
				item.Name = newName
				item.Parent = propsFolder
				totalMoved += 1
				districtMoved += 1
				print(string.format(
					"[MOVED]  %s  →  %s/Props/%s",
					districtName, chunk.Name, newName
				))
			end
		end
	end

	if not CONFIG.DRY_RUN and districtMoved > 0 then
		print(string.format("[RoadNatureToProps] %s: moved %d nature groups to Props", districtName, districtMoved))
	end
end

print("---")
if CONFIG.DRY_RUN then
	print(string.format("[RoadNatureToProps] DRY RUN complete — %d items would be moved to Props", totalDryRun))
	warn("Set CONFIG.DRY_RUN = false to apply changes.")
else
	print(string.format("[RoadNatureToProps] Done — %d nature groups moved to Props (now streamable)", totalMoved))
end
