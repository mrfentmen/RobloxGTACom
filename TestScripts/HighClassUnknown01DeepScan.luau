--[[
	HighClassUnknown01DeepScan

	Method #4: deep scan the heavy building
	  Chunk_HC_0_z0/Buildings/BLD_HighClass_Unknown_01

	What it does:
	- Prints top-heavy descendants (containers with many BaseParts)
	- Tags likely moveable interior/decor candidates by keyword
	- Optional move mode to reparent matched candidates to chunk Props

	Run in Command Bar while map is loaded.
]]

local CONFIG = {
	TOP_N = 60,
	TOP_PART_GROUPS = 25,
	MIN_PARTS_REPORT = 12,
	MIN_PARTS_MOVE = 20,
	DRY_RUN_MOVE = true,
	APPLY_MOVE = false,

	TARGET_CHUNK = "Chunk_HC_0_z0",
	TARGET_BUILDING = "BLD_HighClass_Unknown_01",

	INTERIOR_KEYWORDS = {
		"decor", "interior", "furniture", "table", "chair", "sofa", "desk",
		"lamp", "light", "tv", "monitor", "computer", "kitchen", "bathroom",
		"shelf", "cabinet", "bed", "toilet", "shower", "plant", "curtain",
		"painting", "carpet", "prop", "detail", "clutter",
	},

	EXCLUDE_EXACT = {
		["Walls"] = true,
		["Wall"] = true,
		["Roof"] = true,
		["Ceiling"] = true,
		["Floor"] = true,
	},
}

type Stat = {
	instance: Instance,
	parts: number,
	depth: number,
	candidate: boolean,
}

type PartNameStat = {
	name: string,
	count: number,
	meshCount: number,
	unionCount: number,
}

local function countParts(root: Instance): number
	local n = 0
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

local function containsKeyword(name: string): boolean
	local lowered = string.lower(name)
	for _, kw in ipairs(CONFIG.INTERIOR_KEYWORDS) do
		if string.find(lowered, kw, 1, true) then
			return true
		end
	end
	return false
end

local function depthFrom(root: Instance, node: Instance): number
	local depth = 0
	local cur = node.Parent
	while cur and cur ~= root do
		depth += 1
		cur = cur.Parent
	end
	return depth
end

local function printFlatPartBreakdown(target: Instance)
	local byName: { [string]: PartNameStat } = {}
	local totalParts = 0
	local totalMesh = 0
	local totalUnion = 0

	for _, d in ipairs(target:GetDescendants()) do
		if d:IsA("BasePart") then
			totalParts += 1
			if d:IsA("MeshPart") then
				totalMesh += 1
			end
			if d:IsA("PartOperation") then
				totalUnion += 1
			end

			local stat = byName[d.Name]
			if not stat then
				stat = {
					name = d.Name,
					count = 0,
					meshCount = 0,
					unionCount = 0,
				}
				byName[d.Name] = stat
			end
			stat.count += 1
			if d:IsA("MeshPart") then
				stat.meshCount += 1
			end
			if d:IsA("PartOperation") then
				stat.unionCount += 1
			end
		end
	end

	local list: { PartNameStat } = {}
	for _, stat in pairs(byName) do
		table.insert(list, stat)
	end

	table.sort(list, function(a, b)
		if a.count == b.count then
			if a.meshCount == b.meshCount then
				return a.unionCount > b.unionCount
			end
			return a.meshCount > b.meshCount
		end
		return a.count > b.count
	end)

	print(string.rep("-", 80))
	print(string.format("[HighClassUnknown01DeepScan] Flat part breakdown: parts=%d mesh=%d unions=%d", totalParts, totalMesh, totalUnion))
	local show = math.min(CONFIG.TOP_PART_GROUPS, #list)
	for i = 1, show do
		local s = list[i]
		print(string.format(
			"  [PART-GROUP] #%-2d count=%-4d mesh=%-4d union=%-4d name=%s",
			i,
			s.count,
			s.meshCount,
			s.unionCount,
			s.name
		))
	end
end

local cityAssets = workspace:FindFirstChild("CityAssets")
if not cityAssets then
	error("[HighClassUnknown01DeepScan] workspace.CityAssets not found")
end

local district = cityAssets:FindFirstChild("HighClassDistrict")
if not district then
	error("[HighClassUnknown01DeepScan] HighClassDistrict not found")
end

local chunk = district:FindFirstChild(CONFIG.TARGET_CHUNK)
if not chunk or not chunk:IsA("Folder") then
	error("[HighClassUnknown01DeepScan] target chunk not found")
end

local buildings = chunk:FindFirstChild("Buildings")
if not buildings or not buildings:IsA("Folder") then
	error("[HighClassUnknown01DeepScan] Buildings folder not found")
end

local target = buildings:FindFirstChild(CONFIG.TARGET_BUILDING)
if not target then
	error("[HighClassUnknown01DeepScan] target building not found: " .. CONFIG.TARGET_BUILDING)
end

local props = chunk:FindFirstChild("Props")
if not props and CONFIG.APPLY_MOVE and not CONFIG.DRY_RUN_MOVE then
	props = Instance.new("Folder")
	props.Name = "Props"
	props.Parent = chunk
end

local stats: { Stat } = {}
for _, d in ipairs(target:GetDescendants()) do
	if d:IsA("Model") or d:IsA("Folder") then
		local parts = countParts(d)
		if parts >= CONFIG.MIN_PARTS_REPORT then
			local candidate = (not CONFIG.EXCLUDE_EXACT[d.Name]) and containsKeyword(d.Name)
			table.insert(stats, {
				instance = d,
				parts = parts,
				depth = depthFrom(target, d),
				candidate = candidate,
			})
		end
	end
end

table.sort(stats, function(a, b)
	if a.parts == b.parts then
		return a.instance:GetFullName() < b.instance:GetFullName()
	end
	return a.parts > b.parts
end)

print(string.rep("-", 80))
print(string.format("[HighClassUnknown01DeepScan] target=%s", target:GetFullName()))
print(string.format("[HighClassUnknown01DeepScan] report entries=%d (min parts=%d)", #stats, CONFIG.MIN_PARTS_REPORT))
print(string.rep("-", 80))

local show = math.min(CONFIG.TOP_N, #stats)
for i = 1, show do
	local s = stats[i]
	print(string.format(
		"  #%-2d parts=%-4d depth=%-2d candidate=%s path=%s",
		i,
		s.parts,
		s.depth,
		tostring(s.candidate),
		s.instance:GetFullName()
	))
end

if #stats <= 1 then
	print("[HighClassUnknown01DeepScan] No nested heavy subcontainers found; running direct BasePart breakdown...")
	printFlatPartBreakdown(target)
end

if CONFIG.APPLY_MOVE then
	local moved = 0
	for _, s in ipairs(stats) do
		if s.candidate and s.parts >= CONFIG.MIN_PARTS_MOVE then
			local baseName = "PRP_Unknown01_" .. s.instance.Name
			local name = baseName
			local n = 2
			while props and props:FindFirstChild(name) do
				name = baseName .. "_" .. n
				n += 1
			end

			if CONFIG.DRY_RUN_MOVE then
				print(string.format("[DRY-RUN-MOVE] parts=%d %s -> %s/Props/%s", s.parts, s.instance:GetFullName(), chunk.Name, name))
			else
				s.instance.Name = name
				s.instance.Parent = props
				moved += 1
				print(string.format("[MOVED] parts=%d %s/Props/%s", s.parts, chunk.Name, name))
			end
		end
	end

	if CONFIG.DRY_RUN_MOVE then
		warn("[HighClassUnknown01DeepScan] Move dry run complete. Set DRY_RUN_MOVE=false to apply.")
	else
		print(string.format("[HighClassUnknown01DeepScan] Move complete: %d candidates moved", moved))
	end
end

print("[HighClassUnknown01DeepScan] Done.")
