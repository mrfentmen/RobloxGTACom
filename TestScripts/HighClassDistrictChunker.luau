--[[
HighClassDistrictChunker

Run this in Roblox Studio (Command Bar or temporary Script) to scaffold chunk folders
and move district content into local chunk buckets.

Default mode is DRY_RUN so nothing moves until you set DRY_RUN = false.
]]

local CONFIG = {
	DRY_RUN = true,
	CHUNK_SIZE = 512,
	DISTRICT_PATH = { "CityAssets", "HighClassDistrict" },
	PROCESS_HOMES = true,
	CHUNK_PREFIX = "Chunk_HC_",
}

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

local function roundDownToChunk(value: number, size: number): number
	return math.floor(value / size)
end

local function getChunkName(position: Vector3): string
	local x = roundDownToChunk(position.X, CONFIG.CHUNK_SIZE)
	local z = roundDownToChunk(position.Z, CONFIG.CHUNK_SIZE)
	return string.format("%s%d_z%d", CONFIG.CHUNK_PREFIX, x, z)
end

local function getRepresentativePosition(instance: Instance): Vector3?
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	if instance:IsA("BasePart") then
		return instance.Position
	end
	local part = instance:FindFirstChildWhichIsA("BasePart", true)
	if part then
		return part.Position
	end
	return nil
end

local function getModelFootprint(instance: Instance): Vector3?
	if instance:IsA("Model") then
		local _, size = instance:GetBoundingBox()
		return size
	end
	if instance:IsA("BasePart") then
		return instance.Size
	end
	return nil
end

local function isInsideExistingChunk(instance: Instance): boolean
	local current = instance.Parent
	while current do
		if string.find(current.Name, "^" .. CONFIG.CHUNK_PREFIX) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function classifyCategory(instance: Instance, sourceFolderName: string): string
	local loweredName = string.lower(instance.Name)
	local loweredSource = string.lower(sourceFolderName)

	if string.find(loweredName, "decor")
		or string.find(loweredName, "tree")
		or string.find(loweredName, "forest")
		or string.find(loweredName, "lake")
		or string.find(loweredName, "fish")
		or string.find(loweredName, "nature")
	then
		return "Props"
	end

	if loweredSource == "roads"
		or string.find(loweredName, "road")
		or string.find(loweredName, "street")
		or string.find(loweredName, "sidewalk")
		or string.find(loweredName, "curb")
		or string.find(loweredName, "lane")
		or string.find(loweredName, "turn")
		or string.find(loweredName, "slip")
		or string.find(loweredName, "ramp")
		or string.find(loweredName, "intersection")
		or string.find(loweredName, "junction")
		or string.find(loweredName, "roundabout")
		or string.find(loweredName, "tunnel")
		or string.find(loweredName, "bridge")
		or string.find(loweredName, "avenue")
		or string.find(loweredName, "boulevard")
	then
		return "Roads"
	end

	if string.find(loweredName, "prompt")
		or string.find(loweredName, "trigger")
		or string.find(loweredName, "spawn")
		or string.find(loweredName, "npc")
		or loweredSource == "gameplay"
	then
		return "Gameplay"
	end

	if loweredSource == "buildings"
		or loweredSource == "homes"
		or string.find(loweredName, "building")
		or string.find(loweredName, "house")
		or string.find(loweredName, "mansion")
		or string.find(loweredName, "mansoin")
		or string.find(loweredName, "hospital")
		or string.find(loweredName, "apartment")
		or string.find(loweredName, "club")
		or string.find(loweredName, "office")
		or string.find(loweredName, "dealership")
		or string.find(loweredName, "dock")
	then
		return "Buildings"
	end

	return "Props"
end

local function ensureChunkFolders(districtFolder: Instance, chunkName: string): { [string]: Folder }
	local chunkFolder = districtFolder:FindFirstChild(chunkName)
	if not chunkFolder then
		chunkFolder = Instance.new("Folder")
		chunkFolder.Name = chunkName
		chunkFolder.Parent = districtFolder
	end

	local result: { [string]: Folder } = {}
	for _, category in ipairs({ "Buildings", "Roads", "Props", "Gameplay" }) do
		local categoryFolder = chunkFolder:FindFirstChild(category)
		if not categoryFolder then
			categoryFolder = Instance.new("Folder")
			categoryFolder.Name = category
			categoryFolder.Parent = chunkFolder
		end
		result[category] = categoryFolder :: Folder
	end
	return result
end

local function shouldProcessFolder(folderName: string): boolean
	local lowered = string.lower(folderName)
	if lowered == "homes" then
		return CONFIG.PROCESS_HOMES
	end
	if lowered == "interiors" then
		return false
	end
	if string.find(folderName, "^" .. CONFIG.CHUNK_PREFIX) then
		return false
	end
	return true
end

local function moveDistrictContent()
	local district = findByPath(workspace, CONFIG.DISTRICT_PATH)
	if not district then
		error("Could not find workspace/CityAssets/HighClassDistrict")
	end

	local moved = 0
	local skippedNoPosition = 0
	local skippedAlreadyChunked = 0
	local flaggedLarge = 0
	local createdChunks: { [string]: boolean } = {}

	for _, sourceFolder in ipairs(district:GetChildren()) do
		if sourceFolder:IsA("Folder") and shouldProcessFolder(sourceFolder.Name) then
			for _, child in ipairs(sourceFolder:GetChildren()) do
				if isInsideExistingChunk(child) then
					skippedAlreadyChunked += 1
					continue
				end

				local position = getRepresentativePosition(child)
				if not position then
					skippedNoPosition += 1
					continue
				end

				local chunkName = getChunkName(position)
				local category = classifyCategory(child, sourceFolder.Name)

				local footprint = getModelFootprint(child)
				if footprint and (footprint.X > CONFIG.CHUNK_SIZE * 0.8 or footprint.Z > CONFIG.CHUNK_SIZE * 0.8) then
					child:SetAttribute("NeedsManualSplit", true)
					flaggedLarge += 1
				end

				if CONFIG.DRY_RUN then
					print(string.format("[DRY-RUN] %s -> %s/%s", child:GetFullName(), chunkName, category))
					createdChunks[chunkName] = true
					moved += 1
				else
					local chunkFolders = ensureChunkFolders(district, chunkName)
					child.Parent = chunkFolders[category]
					createdChunks[chunkName] = true
					moved += 1
				end
			end
		end
	end

	-- Also catch loose models/parts sitting directly at the district root
	-- (not inside any named sub-folder), common in pre-split scenes.
	for _, child in ipairs(district:GetChildren()) do
		if child:IsA("Folder") then
			continue
		end
		if isInsideExistingChunk(child) then
			skippedAlreadyChunked += 1
			continue
		end

		local position = getRepresentativePosition(child)
		if not position then
			skippedNoPosition += 1
			continue
		end

		local chunkName = getChunkName(position)
		local category = classifyCategory(child, "root")

		local footprint = getModelFootprint(child)
		if footprint and (footprint.X > CONFIG.CHUNK_SIZE * 0.8 or footprint.Z > CONFIG.CHUNK_SIZE * 0.8) then
			child:SetAttribute("NeedsManualSplit", true)
			flaggedLarge += 1
		end

		if CONFIG.DRY_RUN then
			print(string.format("[DRY-RUN ROOT] %s -> %s/%s", child:GetFullName(), chunkName, category))
			createdChunks[chunkName] = true
			moved += 1
		else
			local chunkFolders = ensureChunkFolders(district, chunkName)
			child.Parent = chunkFolders[category]
			createdChunks[chunkName] = true
			moved += 1
		end
	end

	print("-------------------")
	print("HighClassDistrictChunker Report")
	print(string.format("Mode: %s", CONFIG.DRY_RUN and "DRY_RUN" or "APPLY"))
	print(string.format("Moved/Classified: %d", moved))
	print(string.format("Skipped (no position): %d", skippedNoPosition))
	print(string.format("Skipped (already chunked): %d", skippedAlreadyChunked))
	print(string.format("Flagged large objects: %d", flaggedLarge))
	print(string.format("Chunk count touched: %d", (function()
		local count = 0
		for _ in pairs(createdChunks) do
			count += 1
		end
		return count
	end)()))
	print("-------------------")

	if CONFIG.DRY_RUN then
		warn("DRY_RUN is true. No objects were moved. Set CONFIG.DRY_RUN = false to apply.")
	end
end

moveDistrictContent()
