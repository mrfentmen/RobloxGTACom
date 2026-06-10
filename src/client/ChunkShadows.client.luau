local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")

local localPlayer = Players.LocalPlayer

local CONFIG = {
	CityAssetsFolderName = "CityAssets",
	ChunkPrefix = "Chunk_",
	ChunkSize = 512,
	UpdateIntervalSeconds = 0.4,
	EnabledAttribute = "EnableLocalChunkShadows",
	Debug = false,
}

local cityAssets = Workspace:WaitForChild(CONFIG.CityAssetsFolderName, 30)
if not cityAssets or not cityAssets:IsA("Folder") then
	warn("[ChunkShadows] CityAssets folder not found")
	return
end

local chunkByFolder = {}
local chunksByKey = {}
local activeChunks = {}

local function debugLog(...)
	if CONFIG.Debug then
		print("[ChunkShadows]", ...)
	end
end

local function parseChunkCoordinates(chunkName)
	local xStr, zStr = string.match(chunkName, "_(-?%d+)_z(-?%d+)$")
	if not xStr or not zStr then
		return nil, nil
	end
	return tonumber(xStr), tonumber(zStr)
end

local function isChunkFolder(instance)
	if not instance:IsA("Folder") then
		return false
	end
	return string.find(instance.Name, "^" .. CONFIG.ChunkPrefix) ~= nil
end

local function chunkKey(x, z)
	return tostring(x) .. ":" .. tostring(z)
end

local function setPartShadow(part, enabled)
	-- Never re-enable shadows on parts we deliberately disabled (tagged NoCastShadow).
	if enabled and CollectionService:HasTag(part, "NoCastShadow") then
		enabled = false
	end
	if part.CastShadow ~= enabled then
		part.CastShadow = enabled
	end
end

local function setChunkShadow(chunkFolder, enabled)
	for _, desc in ipairs(chunkFolder:GetDescendants()) do
		if desc:IsA("BasePart") then
			setPartShadow(desc, enabled)
		end
	end
end

local function registerChunkFolder(folder)
	if chunkByFolder[folder] then
		return
	end

	local x, z = parseChunkCoordinates(folder.Name)
	if x == nil or z == nil then
		return
	end

	local key = chunkKey(x, z)
	local info = {
		x = x,
		z = z,
		key = key,
	}
	chunkByFolder[folder] = info
	chunksByKey[key] = chunksByKey[key] or {}
	chunksByKey[key][folder] = true

	folder.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			setPartShadow(desc, activeChunks[folder] == true)
		end
	end)

	folder.AncestryChanged:Connect(function(_, parent)
		if parent then
			return
		end
		local existing = chunkByFolder[folder]
		if not existing then
			return
		end
		local byKey = chunksByKey[existing.key]
		if byKey then
			byKey[folder] = nil
			if next(byKey) == nil then
				chunksByKey[existing.key] = nil
			end
		end
		chunkByFolder[folder] = nil
		activeChunks[folder] = nil
	end)

	debugLog("Registered chunk", folder:GetFullName(), key)
end

local function getPlayerChunkKey()
	local character = localPlayer.Character
	if not character then
		return nil
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end

	local x = math.floor(root.Position.X / CONFIG.ChunkSize)
	local z = math.floor(root.Position.Z / CONFIG.ChunkSize)
	return chunkKey(x, z)
end

local function disableAllActiveChunks()
	for folder in pairs(activeChunks) do
		setChunkShadow(folder, false)
	end
	table.clear(activeChunks)
end

local function activateChunkKey(key)
	local desired = chunksByKey[key] or {}

	for folder in pairs(activeChunks) do
		if not desired[folder] then
			setChunkShadow(folder, false)
			activeChunks[folder] = nil
		end
	end

	for folder in pairs(desired) do
		if not activeChunks[folder] then
			setChunkShadow(folder, true)
			activeChunks[folder] = true
		end
	end
end

for _, instance in ipairs(cityAssets:GetDescendants()) do
	if isChunkFolder(instance) then
		registerChunkFolder(instance)
	end
end

cityAssets.DescendantAdded:Connect(function(instance)
	if isChunkFolder(instance) then
		registerChunkFolder(instance)
	end
end)

-- Ensure a predictable baseline: no chunk shadows until we identify current chunk.
for folder in pairs(chunkByFolder) do
	setChunkShadow(folder, false)
end

local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < CONFIG.UpdateIntervalSeconds then
		return
	end
	elapsed = 0

	if Workspace:GetAttribute(CONFIG.EnabledAttribute) == false then
		disableAllActiveChunks()
		return
	end

	local key = getPlayerChunkKey()
	if not key then
		disableAllActiveChunks()
		return
	end

	activateChunkKey(key)
end)
