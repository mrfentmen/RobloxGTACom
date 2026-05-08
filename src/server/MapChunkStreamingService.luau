--[[
MapChunkStreamingService

Runtime server-side chunk content streaming based on player location.

Expected hierarchy:
Workspace
  CityAssets
    <AnyDistrict>
      Chunk_*_z*
        Buildings
        Roads
        Props
        Gameplay

Safe defaults:
- Roads + Gameplay remain loaded.
- Buildings + Props can be streamed by distance.
- Service only runs when workspace attribute EnableChunkRuntimeStreaming = true.
]]

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local MapChunkStreamingService = {}

local CONFIG = {
	EnableAttribute = "EnableChunkRuntimeStreaming",
	StatsAttributePrefix = "ChunkStream_",
	CityAssetsFolderName = "CityAssets",
	ChunkNamePattern = "Chunk_",
	StorageRootName = "StreamedMapChunks",
	ChunkSize = 512,
	LoadRadiusInChunks = 1,
	UnloadRadiusInChunks = 1,
	UpdateIntervalSeconds = 0.45,
	MaxFolderMovesPerTick = 6,
	-- Velocity-aware streaming: skip unloads when a player is moving faster than
	-- this speed (studs/s). Loads still proceed to avoid pop-in ahead of the player.
	-- Roblox default run speed is ~16 studs/s; 18 leaves a small buffer.
	UnloadSuppressSpeedThreshold = 18,
	CategoryRadii = {
		-- Consistency profile: keep nearby data resident longer to avoid
		-- movement hitches from rapid load/unload churn.
		Props = { load = 1, unload = 2 },
		Buildings = { load = 1, unload = 2 },
	},
	-- Optional override: stream Buildings only for selected districts.
	-- This is a targeted compromise: keep Buildings always loaded by default,
	-- but unload heavy districts (e.g. HighClass) when players are far away.
	StreamBuildingsInDistricts = {
		LowClassDistrict = true,
		MidClassDistrict = true,
		HighClassDistrict = true,
	},

	-- Keep these categories in workspace at all times.
	AlwaysLoadedCategories = {
		Buildings = true,
		Roads = true,
		Gameplay = true,
	},

	-- Only these categories are candidates for runtime unload/load.
	StreamedCategories = {
		Props = true,
	},
}

type ChunkRecord = {
	chunkFolder: Folder,
	districtFolder: Folder,
	x: number,
	z: number,
	streamFolders: { Folder },
	storageChunkFolder: Folder,
}

local running = false
local chunkRecords: { ChunkRecord } = {}
local chunkByFolder: { [Instance]: ChunkRecord } = {}

-- Velocity tracking: store last sampled world positions per player (UserId → Vector3)
local lastPlayerPositions: { [number]: Vector3 } = {}
local lastUpdateTime: number = 0

local function setStat(name: string, value: any)
	workspace:SetAttribute(CONFIG.StatsAttributePrefix .. name, value)
end

local function publishStats(playersCount: number, loadedFolders: number, storedFolders: number, loadedThisTick: number, unloadedThisTick: number)
	setStat("Enabled", true)
	setStat("Players", playersCount)
	setStat("TotalChunks", #chunkRecords)
	setStat("LoadedFolders", loadedFolders)
	setStat("StoredFolders", storedFolders)
	setStat("LastLoads", loadedThisTick)
	setStat("LastUnloads", unloadedThisTick)
end

local function getCityAssetsFolder(): Folder?
	local folder = workspace:FindFirstChild(CONFIG.CityAssetsFolderName)
	if folder and folder:IsA("Folder") then
		return folder
	end
	return nil
end

local function parseChunkCoordinates(chunkName: string): (number?, number?)
	local xStr, zStr = string.match(chunkName, "_(-?%d+)_z(-?%d+)$")
	if not xStr or not zStr then
		return nil, nil
	end
	return tonumber(xStr), tonumber(zStr)
end

local function ensureStoragePath(storageRoot: Folder, districtName: string, chunkName: string): Folder
	local districtFolder = storageRoot:FindFirstChild(districtName)
	if not districtFolder then
		districtFolder = Instance.new("Folder")
		districtFolder.Name = districtName
		districtFolder.Parent = storageRoot
	end

	local chunkFolder = districtFolder:FindFirstChild(chunkName)
	if chunkFolder and chunkFolder:IsA("Folder") then
		return chunkFolder
	end

	local created = Instance.new("Folder")
	created.Name = chunkName
	created.Parent = districtFolder
	return created
end

local function isChunkFolder(folder: Instance): boolean
	if not folder:IsA("Folder") then
		return false
	end
	return string.find(folder.Name, "^" .. CONFIG.ChunkNamePattern) ~= nil
end

local function shouldStreamCategory(categoryFolder: Instance, districtName: string): boolean
	if not categoryFolder:IsA("Folder") then
		return false
	end

	if categoryFolder.Name == "Buildings" and CONFIG.StreamBuildingsInDistricts[districtName] then
		return true
	end

	if CONFIG.AlwaysLoadedCategories[categoryFolder.Name] then
		return false
	end
	return CONFIG.StreamedCategories[categoryFolder.Name] == true
end

local function registerChunk(storageRoot: Folder, districtFolder: Folder, chunkFolder: Folder)
	if chunkByFolder[chunkFolder] then
		return
	end

	local x, z = parseChunkCoordinates(chunkFolder.Name)
	if x == nil or z == nil then
		warn("[MapChunkStreamingService] Skipping chunk with unparseable coordinates: " .. chunkFolder:GetFullName())
		return
	end

	local streamFolders = {}
	for _, child in ipairs(chunkFolder:GetChildren()) do
		if shouldStreamCategory(child, districtFolder.Name) then
			table.insert(streamFolders, child)
		end
	end

	local storageChunkFolder = ensureStoragePath(storageRoot, districtFolder.Name, chunkFolder.Name)

	local record: ChunkRecord = {
		chunkFolder = chunkFolder,
		districtFolder = districtFolder,
		x = x,
		z = z,
		streamFolders = streamFolders,
		storageChunkFolder = storageChunkFolder,
	}

	table.insert(chunkRecords, record)
	chunkByFolder[chunkFolder] = record
end

local function refreshStreamFolders(record: ChunkRecord)
	local existing: { [Instance]: boolean } = {}
	for _, folder in ipairs(record.streamFolders) do
		existing[folder] = true
	end

	for _, child in ipairs(record.chunkFolder:GetChildren()) do
		if shouldStreamCategory(child, record.districtFolder.Name) and not existing[child] then
			table.insert(record.streamFolders, child)
		end
	end
end

-- Returns chunk positions AND updates velocity tracking state.
-- Also returns whether any player is moving fast enough to suppress unloads.
local function getPlayerChunkPositions(): ({ { x: number, z: number } }, boolean)
	local result = {}
	local now = tick()
	local dt = (lastUpdateTime > 0) and (now - lastUpdateTime) or CONFIG.UpdateIntervalSeconds
	dt = math.max(dt, 0.01) -- guard against zero
	lastUpdateTime = now

	local anyFast = false

	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		if not character then
			lastPlayerPositions[player.UserId] = nil
			continue
		end

		local samplePosition: Vector3? = nil
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			samplePosition = root.Position
		else
			-- Downed/ragdoll states may temporarily lose HumanoidRootPart.
			-- Fallback to model pivot so streaming still tracks player location.
			local ok, pivot = pcall(function()
				return character:GetPivot()
			end)
			if ok then
				samplePosition = pivot.Position
			end
		end

		if samplePosition then
			-- Velocity check
			local prev = lastPlayerPositions[player.UserId]
			if prev then
				local speed = (samplePosition - prev).Magnitude / dt
				if speed >= CONFIG.UnloadSuppressSpeedThreshold then
					anyFast = true
				end
			end
			lastPlayerPositions[player.UserId] = samplePosition

			local x = math.floor(samplePosition.X / CONFIG.ChunkSize)
			local z = math.floor(samplePosition.Z / CONFIG.ChunkSize)
			table.insert(result, { x = x, z = z })
		end
	end

	-- Clean up entries for players who left
	for userId in pairs(lastPlayerPositions) do
		if not Players:GetPlayerByUserId(userId) then
			lastPlayerPositions[userId] = nil
		end
	end

	return result, anyFast
end

local function isWithinRadius(chunkX: number, chunkZ: number, positions: { { x: number, z: number } }, radius: number): boolean
	for _, pos in ipairs(positions) do
		local dx = math.abs(chunkX - pos.x)
		local dz = math.abs(chunkZ - pos.z)
		if math.max(dx, dz) <= radius then
			return true
		end
	end
	return false
end

local function getCategoryRadii(categoryName: string): (number, number)
	local defaultsLoad = CONFIG.LoadRadiusInChunks
	local defaultsUnload = CONFIG.UnloadRadiusInChunks
	local byCategory = CONFIG.CategoryRadii[categoryName]
	if typeof(byCategory) ~= "table" then
		return defaultsLoad, defaultsUnload
	end

	local loadRadius = tonumber(byCategory.load) or defaultsLoad
	local unloadRadius = tonumber(byCategory.unload) or defaultsUnload
	return loadRadius, unloadRadius
end

local function loadStreamFolder(record: ChunkRecord, folder: Folder): boolean
	if folder.Parent == record.chunkFolder then
		return false
	end
	folder.Parent = record.chunkFolder
	return true
end

local function unloadStreamFolder(record: ChunkRecord, folder: Folder): boolean
	if folder.Parent == record.storageChunkFolder then
		return false
	end
	folder.Parent = record.storageChunkFolder
	return true
end

local function updateStreaming()
	local playerChunks, anyPlayerFast = getPlayerChunkPositions()
	local loadedFolders = 0
	local storedFolders = 0
	local loadedThisTick = 0
	local unloadedThisTick = 0
	local movedThisTick = 0

	if #playerChunks == 0 then
		for _, record in ipairs(chunkRecords) do
			refreshStreamFolders(record)
			for _, folder in ipairs(record.streamFolders) do
				if folder.Parent == record.chunkFolder then
					loadedFolders += 1
				elseif folder.Parent == record.storageChunkFolder then
					storedFolders += 1
				end
			end
		end
		publishStats(0, loadedFolders, storedFolders, 0, 0)
		return
	end

	for _, record in ipairs(chunkRecords) do
		refreshStreamFolders(record)

		for _, folder in ipairs(record.streamFolders) do
			local loadRadius, unloadRadius = getCategoryRadii(folder.Name)
			local shouldLoad = isWithinRadius(record.x, record.z, playerChunks, loadRadius)
			local canUnload = not isWithinRadius(record.x, record.z, playerChunks, unloadRadius)

			local canMove = movedThisTick < CONFIG.MaxFolderMovesPerTick

			if canMove then
				if shouldLoad then
					if loadStreamFolder(record, folder) then
						loadedThisTick += 1
						movedThisTick += 1
					end
				elseif canUnload and not anyPlayerFast then
					-- Suppress unloads while any player is moving fast to avoid
					-- reparent cost coinciding with movement frames.
					if unloadStreamFolder(record, folder) then
						unloadedThisTick += 1
						movedThisTick += 1
					end
				end
			end

			if folder.Parent == record.chunkFolder then
				loadedFolders += 1
			elseif folder.Parent == record.storageChunkFolder then
				storedFolders += 1
			end
		end
	end

	publishStats(#playerChunks, loadedFolders, storedFolders, loadedThisTick, unloadedThisTick)
end

local function discoverChunks(storageRoot: Folder)
	local cityAssets = getCityAssetsFolder()
	if not cityAssets then
		warn("[MapChunkStreamingService] Workspace.CityAssets not found; service idle")
		return
	end

	for _, district in ipairs(cityAssets:GetChildren()) do
		if district:IsA("Folder") then
			for _, child in ipairs(district:GetChildren()) do
				if isChunkFolder(child) and child:IsA("Folder") then
					registerChunk(storageRoot, district, child)
				end
			end
		end
	end
end

function MapChunkStreamingService.Init()
	if running then
		return
	end

	if workspace:GetAttribute(CONFIG.EnableAttribute) ~= true then
		setStat("Enabled", false)
		print("[MapChunkStreamingService] Disabled. Set workspace attribute EnableChunkRuntimeStreaming = true to run.")
		return
	end

	local storageRoot = ServerStorage:FindFirstChild(CONFIG.StorageRootName)
	if not storageRoot then
		storageRoot = Instance.new("Folder")
		storageRoot.Name = CONFIG.StorageRootName
		storageRoot.Parent = ServerStorage
	end

	discoverChunks(storageRoot :: Folder)
	publishStats(0, 0, 0, 0, 0)

	running = true
	print(string.format("[MapChunkStreamingService] Active with %d chunk(s)", #chunkRecords))

	task.spawn(function()
		while running do
			local ok, err = pcall(updateStreaming)
			if not ok then
				warn("[MapChunkStreamingService] update error: " .. tostring(err))
			end
			task.wait(CONFIG.UpdateIntervalSeconds)
		end
	end)
end

return MapChunkStreamingService
