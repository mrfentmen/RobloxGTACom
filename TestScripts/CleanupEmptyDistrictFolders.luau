--[[
CleanupEmptyDistrictFolders

Run in Roblox Studio after chunking to remove empty leftover folders.

Safety behavior:
- Preserves district roots.
- Preserves chunk folders (Chunk_LC_*, Chunk_MC_*, Chunk_HC_*).
- Preserves standard chunk category folders (Buildings, Roads, Props, Gameplay)
  when they are direct children of a chunk folder.

Default mode is DRY_RUN.
]]

local CONFIG = {
	DRY_RUN = true,
	CITY_ASSETS_NAME = "CityAssets",
	DISTRICT_NAMES = {
		"LowClassDistrict",
		"MidClassDistrict",
		"HighClassDistrict",
	},
	CHUNK_PREFIXES = {
		"Chunk_LC_",
		"Chunk_MC_",
		"Chunk_HC_",
	},
}

local CATEGORY_FOLDERS = {
	Buildings = true,
	Roads = true,
	Props = true,
	Gameplay = true,
}

local function isChunkFolderName(name: string): boolean
	for _, prefix in ipairs(CONFIG.CHUNK_PREFIXES) do
		if string.find(name, "^" .. prefix) then
			return true
		end
	end
	return false
end

local function isPreservedFolder(folder: Folder, districtRoot: Instance): boolean
	if folder == districtRoot then
		return true
	end

	if isChunkFolderName(folder.Name) then
		return true
	end

	local parent = folder.Parent
	if parent and parent:IsA("Folder") and isChunkFolderName(parent.Name) and CATEGORY_FOLDERS[folder.Name] then
		return true
	end

	return false
end

local function cleanupEmptyFolders(root: Instance, districtRoot: Instance, stats: { [string]: number })
	for _, child in ipairs(root:GetChildren()) do
		cleanupEmptyFolders(child, districtRoot, stats)
	end

	if not root:IsA("Folder") then
		return
	end

	if isPreservedFolder(root, districtRoot) then
		return
	end

	if #root:GetChildren() > 0 then
		return
	end

	stats.found += 1
	if CONFIG.DRY_RUN then
		print(string.format("[DRY-RUN DELETE] %s", root:GetFullName()))
	else
		print(string.format("[DELETED] %s", root:GetFullName()))
		root:Destroy()
		stats.deleted += 1
	end
end

local function run()
	local cityAssets = workspace:FindFirstChild(CONFIG.CITY_ASSETS_NAME)
	if not cityAssets then
		error("Could not find workspace/" .. CONFIG.CITY_ASSETS_NAME)
	end

	local grandTotalFound = 0
	local grandTotalDeleted = 0
	local pass = 0

	-- Loop until no more empty folders are found (handles newly-cascaded empties)
	repeat
		pass += 1
		local passFound = 0
		local passDeleted = 0

		for _, districtName in ipairs(CONFIG.DISTRICT_NAMES) do
			local district = cityAssets:FindFirstChild(districtName)
			if not district then
				warn("District not found, skipping: " .. districtName)
				continue
			end

			local stats = { found = 0, deleted = 0 }
			cleanupEmptyFolders(district, district, stats)

			passFound += stats.found
			passDeleted += stats.deleted

			if stats.found > 0 then
				print(string.format("[DISTRICT | Pass %d] %s -> found: %d, deleted: %d", pass, districtName, stats.found, stats.deleted))
			end
		end

		grandTotalFound += passFound
		grandTotalDeleted += passDeleted

		if passFound == 0 then
			break
		end

		if CONFIG.DRY_RUN then
			-- In dry-run mode there are no real deletions, so stop after first pass
			break
		end
	until false

	print("-------------------")
	print("CleanupEmptyDistrictFolders Report")
	print(string.format("Mode: %s | Passes: %d", CONFIG.DRY_RUN and "DRY_RUN" or "APPLY", pass))
	print(string.format("Empty folders found: %d", grandTotalFound))
	print(string.format("Empty folders deleted: %d", grandTotalDeleted))
	print("-------------------")

	if CONFIG.DRY_RUN then
		warn("DRY_RUN is true. No folders were deleted. Set CONFIG.DRY_RUN = false to apply.")
	end
end

run()
