--[[
HighClassDistrictRootCleanup

Moves remaining objects from root-level district folders into chunk folders.

Default mode is DRY_RUN. Set APPLY = true to move items.
Homes are excluded by default.
]]

local CONFIG = {
	APPLY = false,
	CHUNK_SIZE = 512,
	DISTRICT_PATH = { "CityAssets", "HighClassDistrict" },
	CHUNK_PREFIX = "Chunk_HC_",
	PROCESS_HOMES = false,
	DELETE_EMPTY_SOURCE_FOLDERS = false,

	-- Root folders to process. Add/remove as needed.
	SOURCE_FOLDERS = {
		"Buildings",
		"High",
		-- Homes is auto-included when PROCESS_HOMES = true
	},
}

local CATEGORIES = {
	Buildings = true,
	Roads = true,
	Props = true,
	Gameplay = true,
}

local function buildSourceFolderList(): { string }
	local result = {}
	local seen: { [string]: boolean } = {}

	for _, name in ipairs(CONFIG.SOURCE_FOLDERS) do
		if not seen[name] then
			table.insert(result, name)
			seen[name] = true
		end
	end

	if CONFIG.PROCESS_HOMES and not seen["Homes"] then
		table.insert(result, "Homes")
	end

	return result
end

local function findByPath(root: Instance, path: { string }): Instance?
	local current: Instance? = root
	for _, name in ipairs(path) do
		if not current then
			return nil
		end
		current = current:FindFirstChild(name)
	end
	return current
end

local function floorToChunk(v: number, chunkSize: number): number
	return math.floor(v / chunkSize)
end

local function getChunkName(position: Vector3): string
	local x = floorToChunk(position.X, CONFIG.CHUNK_SIZE)
	local z = floorToChunk(position.Z, CONFIG.CHUNK_SIZE)
	return string.format("%s%d_z%d", CONFIG.CHUNK_PREFIX, x, z)
end

local function getRepresentativePosition(instance: Instance): Vector3?
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	if instance:IsA("BasePart") then
		return instance.Position
	end
	local anyPart = instance:FindFirstChildWhichIsA("BasePart", true)
	if anyPart then
		return anyPart.Position
	end
	return nil
end

local function ensureCategoryFolder(district: Instance, chunkName: string, category: string): Folder
	local chunk = district:FindFirstChild(chunkName)
	if not chunk then
		chunk = Instance.new("Folder")
		chunk.Name = chunkName
		chunk.Parent = district
	end

	local folder = chunk:FindFirstChild(category)
	if folder and folder:IsA("Folder") then
		return folder
	end

	local created = Instance.new("Folder")
	created.Name = category
	created.Parent = chunk
	return created
end

local function inferCategory(instanceName: string, sourceFolderName: string): string
	local source = string.lower(sourceFolderName)
	local name = string.lower(instanceName)

	if source == "buildings"
		or string.find(name, "building")
		or string.find(name, "hospital")
		or string.find(name, "apartment")
		or string.find(name, "club")
		or string.find(name, "office")
		or string.find(name, "dealership")
		or string.find(name, "dock")
		or string.find(name, "restaurant")
		or string.find(name, "restaurante")
		or string.sub(instanceName, 1, 4) == "BLD_"
	then
		return "Buildings"
	end

	if string.find(name, "road")
		or string.find(name, "street")
		or string.find(name, "sidewalk")
		or string.find(name, "curb")
		or string.sub(instanceName, 1, 3) == "RD_"
	then
		return "Roads"
	end

	if string.find(name, "prompt")
		or string.find(name, "trigger")
		or string.find(name, "spawn")
		or string.find(name, "npc")
		or string.sub(instanceName, 1, 4) == "GMP_"
	then
		return "Gameplay"
	end

	return "Props"
end

local function cleanupRootFolders()
	local district = findByPath(workspace, CONFIG.DISTRICT_PATH)
	if not district then
		error("Could not find workspace/CityAssets/HighClassDistrict")
	end

	local moved = 0
	local skippedNoPosition = 0
	local skippedMissingSource = 0
	local skippedEmptySource = 0
	local sourceFoldersProcessed = 0
	local touchedChunks: { [string]: boolean } = {}
	local sourceFolders = buildSourceFolderList()

	for _, sourceName in ipairs(sourceFolders) do
		if sourceName == "Homes" and not CONFIG.PROCESS_HOMES then
			print("[SKIP] Homes is disabled by config")
			continue
		end

		local sourceFolder = district:FindFirstChild(sourceName)
		if not sourceFolder or not sourceFolder:IsA("Folder") then
			skippedMissingSource += 1
			print(string.format("[SKIP] Missing source folder: %s", sourceName))
			continue
		end

		sourceFoldersProcessed += 1
		print(string.format("[SOURCE] %s has %d direct child(ren)", sourceName, #sourceFolder:GetChildren()))

		if #sourceFolder:GetChildren() == 0 then
			skippedEmptySource += 1
			print(string.format("[SKIP] Source folder is already empty: %s", sourceName))
			continue
		end

		for _, child in ipairs(sourceFolder:GetChildren()) do
			local pos = getRepresentativePosition(child)
			if not pos then
				skippedNoPosition += 1
				print(string.format("[SKIP] No position available: %s", child:GetFullName()))
				continue
			end

			local chunkName = getChunkName(pos)
			local category = inferCategory(child.Name, sourceName)
			if not CATEGORIES[category] then
				category = "Props"
			end

			if CONFIG.APPLY then
				local targetFolder = ensureCategoryFolder(district, chunkName, category)
				child.Parent = targetFolder
				print(string.format("[MOVED] %s -> %s/%s", child.Name, chunkName, category))
			else
				print(string.format("[DRY-RUN] %s -> %s/%s", child:GetFullName(), chunkName, category))
			end

			touchedChunks[chunkName] = true
			moved += 1
		end

		if CONFIG.APPLY and CONFIG.DELETE_EMPTY_SOURCE_FOLDERS and #sourceFolder:GetChildren() == 0 then
			sourceFolder:Destroy()
			print(string.format("[DELETED] Empty source folder removed: %s", sourceName))
		end
	end

	local chunkCount = 0
	for _ in pairs(touchedChunks) do
		chunkCount += 1
	end

	print("-------------------")
	print("HighClassDistrict Root Cleanup")
	print(string.format("Mode: %s", CONFIG.APPLY and "APPLY" or "DRY_RUN"))
	print(string.format("Source folders processed: %d", sourceFoldersProcessed))
	print(string.format("Moved/Classified: %d", moved))
	print(string.format("Touched chunks: %d", chunkCount))
	print(string.format("Skipped (no position): %d", skippedNoPosition))
	print(string.format("Skipped (missing source folder): %d", skippedMissingSource))
	print(string.format("Skipped (empty source folder): %d", skippedEmptySource))
	print("-------------------")

	if not CONFIG.APPLY then
		warn("Dry run only. Set CONFIG.APPLY = true to apply moves.")
	end
end

cleanupRootFolders()
