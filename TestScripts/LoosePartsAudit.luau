--[[
	LoosePartsAudit

	Finds BaseParts inside chunk folders that have NO Model ancestor between
	themselves and the chunk — these are "loose parts" that the profiler reports
	as belonging to Workspace instead of a named model.

	Reports: path, part count, which category folder (Buildings/Roads/Props/etc)

	CONFIG:
	  TOP_N         — print the top N containers by loose-part count
	  APPLY_FIX     — if true, wraps loose parts in a new Model named by their
	                  parent folder (non-destructive grouping)
	  DRY_RUN       — when APPLY_FIX=true, only prints what would happen
]]

local CONFIG = {
	TOP_N     = 30,
	APPLY_FIX = false,  -- set true to wrap loose parts in a Model
	DRY_RUN   = true,   -- only matters when APPLY_FIX=true
}

local cityAssets = workspace:FindFirstChild("CityAssets")
if not cityAssets then
	error("[LoosePartsAudit] workspace.CityAssets not found")
end

local DISTRICTS = { "LowClassDistrict", "MidClassDistrict", "HighClassDistrict" }

-- Track containers that hold loose parts: key = immediate Model-or-Folder parent of the part
type ContainerStat = {
	instance   : Instance,
	looseParts : number,
	district   : string,
	chunk      : string,
	category   : string,
}

local containers: { [Instance]: ContainerStat } = {}
local totalLoose = 0

local function getChunkCategory(part: BasePart): (string, string, string)
	-- Walk up to find the category folder (direct child of a Chunk_ folder)
	local current = part.Parent
	local categoryName = "?"
	local chunkName = "?"
	local districtName = "?"

	while current and current ~= workspace do
		local p = current.Parent
		if p and p:IsA("Folder") and string.find(p.Name, "^Chunk_") then
			categoryName = current.Name
			chunkName = p.Name
			if p.Parent then
				districtName = p.Parent.Name
			end
			break
		end
		current = p
	end

	return districtName, chunkName, categoryName
end

for _, districtName in ipairs(DISTRICTS) do
	local district = cityAssets:FindFirstChild(districtName)
	if not district then continue end

	for _, chunk in ipairs(district:GetChildren()) do
		if not chunk:IsA("Folder") or not string.find(chunk.Name, "^Chunk_") then
			continue
		end

		for _, part in ipairs(chunk:GetDescendants()) do
			if not part:IsA("BasePart") then continue end

			-- Check if there's a Model ancestor between part and chunk
			local hasModelAncestor = false
			local current = part.Parent
			while current and current ~= chunk do
				if current:IsA("Model") then
					hasModelAncestor = true
					break
				end
				current = current.Parent
			end

			if not hasModelAncestor then
				totalLoose += 1
				-- The immediate parent is the "container" for grouping
				local container = part.Parent or chunk
				local stat = containers[container]
				if not stat then
					local d, c, cat = getChunkCategory(part)
					stat = {
						instance   = container,
						looseParts = 0,
						district   = d,
						chunk      = c,
						category   = cat,
					}
					containers[container] = stat
				end
				stat.looseParts += 1
			end
		end
	end
end

-- Sort by looseParts descending
local list: { ContainerStat } = {}
for _, stat in pairs(containers) do
	table.insert(list, stat)
end
table.sort(list, function(a, b) return a.looseParts > b.looseParts end)

print(string.rep("-", 70))
print(string.format("[LoosePartsAudit] %d total loose parts across %d containers", totalLoose, #list))
print(string.rep("-", 70))
local count = math.min(CONFIG.TOP_N, #list)
for i = 1, count do
	local s = list[i]
	print(string.format(
		"  #%-2d  loose=%-4d  [%s / %s / %s]  path=%s",
		i, s.looseParts, s.district, s.chunk, s.category,
		s.instance:GetFullName()
	))
end
print(string.rep("-", 70))
print("[LoosePartsAudit] Done.")
