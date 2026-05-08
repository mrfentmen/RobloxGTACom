--[[
	BuildingInteriorToProps

	Scans heavy Buildings for interior/decoration sub-models and moves them
	to the chunk's Props folder so they become streamable by distance.

	The building shell (walls, roof, exterior) stays in Buildings (always loaded).
	Only named interior sub-folders/models matching INTERIOR_KEYWORDS are moved.

	CONFIG:
	  DRY_RUN = true   → only prints what would be moved, no changes
	  DRY_RUN = false  → actually reparents

	  MIN_PARTS_TO_MOVE — skip sub-models with fewer parts than this threshold
	                       (avoids moving tiny items that don't matter)

	  INTERIOR_KEYWORDS — case-insensitive substrings matched against the
	                       immediate child name inside a building model

	  TARGET_BUILDINGS  — optional explicit list of {chunk, buildingName} pairs
	                       to restrict scanning to known heavy buildings.
	                       Set to nil to scan ALL buildings in all districts.
]]

local CONFIG = {
	DRY_RUN          = true,
	MIN_PARTS_TO_MOVE = 10,   -- only move sub-models with ≥ this many parts

	-- Sub-model names inside buildings to treat as moveable interior decoration
	INTERIOR_KEYWORDS = {
		-- furniture
		"furniture", "interior", "decor", "decoration",
		"table", "chair", "sofa", "couch", "seat",
		"desk", "shelf", "shelve", "cabinet", "wardrobe", "closet",
		"bed", "mattress", "pillow",
		"lamp", "light", "chandelier",
		"tv", "television", "monitor", "computer",
		"fridge", "stove", "kitchen", "oven", "sink",
		"bathroom", "toilet", "shower",
		"plant", "pot", "vase",
		"rug", "carpet", "curtain",
		"painting", "picture", "frame", "artwork",
		-- vehicle decoration
		"car", "vehicle",
		-- misc
		"prop", "detail", "clutter",
		-- portuguese (ComezainaRestaurante)
		"balcao", "balcão", "cozinha", "mesa", "cadeira",
		"primeiroAndar", "segundoandar", "cachoeira",
	},

	-- Exact instance names to never move, regardless of keyword match.
	-- Use this to protect structural floors or mismatched names.
	EXCLUDE_NAMES = {
		"PrimeiroAndar",    -- ComezainaRestaurante 1st floor (structural)
		"SegundoAndar",     -- ComezainaRestaurante 2nd floor (structural)
		"Car Dealership",   -- building structure matched 'car' by accident
	},

	-- Set to nil to scan all buildings, or provide a list to restrict:
	-- { { chunk = "Chunk_HC_0_z0", building = "BLD_HighClass_Unknown_01" }, ... }
	TARGET_BUILDINGS = nil,
}

-- ─── helpers ─────────────────────────────────────────────────────────────────

local excludeSet: { [string]: boolean } = {}
for _, name in ipairs(CONFIG.EXCLUDE_NAMES) do
	excludeSet[name] = true
end

local function matchesKeyword(name: string): boolean
	if excludeSet[name] then
		return false
	end
	local lowered = string.lower(name)
	for _, kw in ipairs(CONFIG.INTERIOR_KEYWORDS) do
		if string.find(lowered, string.lower(kw), 1, true) then
			return true
		end
	end
	return false
end

local function countParts(root: Instance): number
	local n = 0
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then n += 1 end
	end
	return n
end

local function ensurePropsFolder(chunkFolder: Instance): Folder
	local existing = chunkFolder:FindFirstChild("Props")
	if existing and existing:IsA("Folder") then
		return existing :: Folder
	end
	if CONFIG.DRY_RUN then
		local dummy = Instance.new("Folder")
		dummy.Name = "Props"
		return dummy
	end
	local created = Instance.new("Folder")
	created.Name = "Props"
	created.Parent = chunkFolder
	return created
end

local function uniqueName(propsFolder: Instance, baseName: string): string
	if not propsFolder:FindFirstChild(baseName) then
		return baseName
	end
	local i = 2
	while propsFolder:FindFirstChild(baseName .. "_" .. i) do
		i += 1
	end
	return baseName .. "_" .. i
end

-- ─── main ────────────────────────────────────────────────────────────────────

local cityAssets = workspace:FindFirstChild("CityAssets")
if not cityAssets then
	error("[BuildingInteriorToProps] workspace.CityAssets not found")
end

local DISTRICTS = { "LowClassDistrict", "MidClassDistrict", "HighClassDistrict" }

local totalMoved  = 0
local totalDryRun = 0
local totalSkipped = 0

-- Build a lookup for targeted buildings if provided
local targetLookup: { [string]: { [string]: boolean } }? = nil
if CONFIG.TARGET_BUILDINGS then
	targetLookup = {}
	for _, rule in ipairs(CONFIG.TARGET_BUILDINGS) do
		if not targetLookup[rule.chunk] then
			targetLookup[rule.chunk] = {}
		end
		targetLookup[rule.chunk][rule.building] = true
	end
end

for _, districtName in ipairs(DISTRICTS) do
	local district = cityAssets:FindFirstChild(districtName)
	if not district then
		warn(string.format("[BuildingInteriorToProps] district not found: %s", districtName))
		continue
	end

	for _, chunk in ipairs(district:GetChildren()) do
		if not chunk:IsA("Folder") or not string.find(chunk.Name, "^Chunk_") then
			continue
		end

		local buildingsFolder = chunk:FindFirstChild("Buildings")
		if not buildingsFolder or not buildingsFolder:IsA("Folder") then
			continue
		end

		local chunkTargets = targetLookup and targetLookup[chunk.Name]

		for _, buildingContainer in ipairs(buildingsFolder:GetChildren()) do
			-- Filter by target list if set
			if chunkTargets and not chunkTargets[buildingContainer.Name] then
				continue
			end

			-- Collect interior candidates from direct children
			local toMove: { { item: Instance, partCount: number } } = {}

			local function checkChild(child: Instance)
				if not (child:IsA("Model") or child:IsA("Folder")) then
					return
				end
				if not matchesKeyword(child.Name) then
					return
				end
				local parts = countParts(child)
				if parts < CONFIG.MIN_PARTS_TO_MOVE then
					totalSkipped += 1
					return
				end
				table.insert(toMove, { item = child, partCount = parts })
			end

			-- Check direct children of the building container
			for _, child in ipairs(buildingContainer:GetChildren()) do
				checkChild(child)
			end

			-- Also check one level deeper (e.g. Building > Model > Interior)
			if buildingContainer:IsA("Model") or buildingContainer:IsA("Folder") then
				for _, child in ipairs(buildingContainer:GetChildren()) do
					if child:IsA("Model") or child:IsA("Folder") then
						for _, grandchild in ipairs(child:GetChildren()) do
							checkChild(grandchild)
						end
					end
				end
			end

			if #toMove == 0 then
				continue
			end

			local propsFolder = ensurePropsFolder(chunk)

			for _, entry in ipairs(toMove) do
				local item = entry.item
				local newName = uniqueName(propsFolder, "PRP_BldInterior_" .. item.Name)

				if CONFIG.DRY_RUN then
					totalDryRun += 1
					print(string.format(
						"[DRY-RUN]  parts=%-4d  %s  →  %s/Props/%s",
						entry.partCount,
						item:GetFullName(),
						chunk.Name,
						newName
					))
				else
					item.Name = newName
					item.Parent = propsFolder
					totalMoved += 1
					print(string.format(
						"[MOVED]  parts=%-4d  %s/Props/%s  (was in %s)",
						entry.partCount,
						chunk.Name,
						newName,
						districtName
					))
				end
			end
		end
	end
end

print("---")
if CONFIG.DRY_RUN then
	print(string.format(
		"[BuildingInteriorToProps] DRY RUN — %d items would move to Props  |  %d skipped (< %d parts)",
		totalDryRun, totalSkipped, CONFIG.MIN_PARTS_TO_MOVE
	))
	warn("Set CONFIG.DRY_RUN = false to apply changes.")
else
	print(string.format(
		"[BuildingInteriorToProps] Done — %d interior groups moved to Props  |  %d skipped",
		totalMoved, totalSkipped
	))
end
