--[[
	MapHeavyModelProfiler

	Standalone profiler — paste into a Script in ServerScriptService or run
	from the command bar while in Edit mode (Studio → View → Command Bar).

	Scans all districts under CityAssets and prints the top N heaviest models
	ranked by  score = parts + (meshParts * 4).

	CONFIG:
	  TOP_N          — how many entries to print per district + combined
	  DISTRICT_SCOPE — nil = all districts, or e.g. "LowClassDistrict"
	  CHUNK_FILTER   — nil = all chunks, or e.g. "Chunk_LC_0_z0"
	  SHOW_PER_DISTRICT — print per-district tables in addition to combined
]]

local CONFIG = {
	TOP_N           = 20,      -- bump this if you want a longer list
	DISTRICT_SCOPE  = nil,     -- nil = all; "LowClassDistrict" / "MidClassDistrict" / "HighClassDistrict"
	CHUNK_FILTER    = nil,     -- nil = all chunks; e.g. "Chunk_LC_0_z0"
	SHOW_PER_DISTRICT = true,  -- also print per-district breakdown
}

-- ─── helpers ──────────────────────────────────────────────────────────────────

type ModelStat = {
	instance : Instance,
	parts    : number,
	meshParts: number,
	score    : number,
	district : string,
}

local function computeScore(parts: number, meshParts: number): number
	return parts + meshParts * 4
end

local function getOwnerModel(part: BasePart, fallback: Instance): Instance
	local m = part:FindFirstAncestorWhichIsA("Model")
	return m or fallback
end

local function printTable(label: string, stats: { ModelStat }, topN: number)
	print(string.rep("-", 60))
	print(string.format("[Profiler] %s  (top %d)", label, topN))
	print(string.rep("-", 60))
	local count = math.min(topN, #stats)
	if count == 0 then
		print("  (no models found)")
		return
	end
	for i = 1, count do
		local s = stats[i]
		print(string.format(
			"  #%-2d  score=%-5d  parts=%-5d  mesh=%-4d  %s",
			i, s.score, s.parts, s.meshParts,
			s.instance:GetFullName()
		))
	end
end

local function sortStats(tbl: { [Instance]: ModelStat }): { ModelStat }
	local list: { ModelStat } = {}
	for _, stat in pairs(tbl) do
		stat.score = computeScore(stat.parts, stat.meshParts)
		table.insert(list, stat)
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		if a.meshParts ~= b.meshParts then return a.meshParts > b.meshParts end
		return a.parts > b.parts
	end)
	return list
end

-- ─── scan ─────────────────────────────────────────────────────────────────────

local cityAssets = workspace:FindFirstChild("CityAssets")
if not cityAssets then
	error("[Profiler] workspace.CityAssets not found — make sure the map is loaded")
end

local DISTRICTS = { "LowClassDistrict", "MidClassDistrict", "HighClassDistrict" }

-- combined across all districts
local combined: { [Instance]: ModelStat } = {}
-- per-district
local perDistrict: { [string]: { [Instance]: ModelStat } } = {}

local totalParts  = 0
local totalModels = 0

for _, districtName in ipairs(DISTRICTS) do
	if CONFIG.DISTRICT_SCOPE and CONFIG.DISTRICT_SCOPE ~= districtName then
		continue
	end

	local district = cityAssets:FindFirstChild(districtName)
	if not district then
		warn(string.format("[Profiler] district not found: %s (skipped)", districtName))
		continue
	end

	local dStats: { [Instance]: ModelStat } = {}

	for _, chunk in ipairs(district:GetChildren()) do
		if not chunk:IsA("Folder") or not string.find(chunk.Name, "^Chunk_") then
			continue
		end

		if CONFIG.CHUNK_FILTER and chunk.Name ~= CONFIG.CHUNK_FILTER then
			continue
		end

		for _, part in ipairs(chunk:GetDescendants()) do
			if not part:IsA("BasePart") then continue end

			totalParts += 1
			local owner = getOwnerModel(part, chunk)

			-- per-district
			local dStat = dStats[owner]
			if not dStat then
				dStat = { instance = owner, parts = 0, meshParts = 0, score = 0, district = districtName }
				dStats[owner] = dStat
			end
			dStat.parts += 1
			if part:IsA("MeshPart") then dStat.meshParts += 1 end

			-- combined
			local cStat = combined[owner]
			if not cStat then
				cStat = { instance = owner, parts = 0, meshParts = 0, score = 0, district = districtName }
				combined[owner] = cStat
				totalModels += 1
			end
			cStat.parts += 1
			if part:IsA("MeshPart") then cStat.meshParts += 1 end
		end
	end

	perDistrict[districtName] = dStats
end

-- ─── print results ────────────────────────────────────────────────────────────

print(string.format("\n[Profiler] Scan complete — %d total parts across %d unique models", totalParts, totalModels))

if CONFIG.SHOW_PER_DISTRICT then
	for _, districtName in ipairs(DISTRICTS) do
		if CONFIG.DISTRICT_SCOPE and CONFIG.DISTRICT_SCOPE ~= districtName then continue end
		local dStats = perDistrict[districtName]
		if not dStats then continue end
		local sorted = sortStats(dStats)
		printTable(districtName, sorted, CONFIG.TOP_N)
	end
end

-- combined table last
local combinedSorted = sortStats(combined)
printTable("ALL DISTRICTS COMBINED", combinedSorted, CONFIG.TOP_N)

print("[Profiler] Done.")
