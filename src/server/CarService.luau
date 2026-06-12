local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoneyService = require(script.Parent.MoneyService)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))
local SoundManager = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundManager"))
local sharedLocalCarController = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LocalCarController")

local CarService = {}

local CAR_TAG = "car"
local STORE_TAG = "Store"
local LOW_DEALERSHIP_TAG = "LowDealership"
local LOW_DEALERSHIP_LEGACY_TAG = "LowDeakership"
local MED_DEALERSHIP_TAG = "MedDealership"
local MED_DEALERSHIP_LEGACY_TAG = "MediumDealership"
local HIGH_DEALERSHIP_TAG = "HighDealership"
local CAR_SPAWN_POINT_TAG = "CarSpawnPoint"
local SHOWCASE_SPAWN_POINT_TAG = "ShowcaseSpawnpoint"
local ROADS_TAG = "Roads"
local ROAD_TAG = "Road"
local ROAD_TAG_LOWER = "road"
local OWNED_OWNER_USER_ID_ATTR = "OwnedVehicleOwnerUserId"
local OWNED_VEHICLE_ID_ATTR = "OwnedVehicleId"
local OWNED_TEMPLATE_NAME_ATTR = "OwnedVehicleTemplateName"
local OWNED_TIER_ATTR = "OwnedVehicleTier"
local TEMPLATE_NAME_ATTR = "VehicleTemplateName"
local TEMPLATE_DISPLAY_NAME_ATTR = "VehicleDisplayName"
local TEMPLATE_PRICE_ATTR = "VehiclePrice"
local TEMPLATE_TIER_ATTR = "DealershipTier"
local TEMPLATE_MARKER_ATTR = "VehicleTemplate"
local DEALERSHIP_PROMPT_NAME = "DealershipPrompt"
local OWNED_VEHICLE_DATASTORE = "PlayerOwnedVehicles_v1"
local OWNED_AUTOSAVE_SECONDS = 60
local TEMPLATE_ROOT_NAMES = { "VehicleTemplates", "CarTemplates", "Cars" }
local DEALERSHIP_TEMPLATE_ROOT_NAME = "Dealership"
local DEALERSHIP_ACCESS_SECONDS = 120
local CITY_ASSETS_FOLDER_NAME = "CityAssets"
local CHUNK_NAME_PREFIX = "Chunk_"
local CHUNK_SIZE = 512
local DEFAULT_HEIGHT = 5
local DEFAULT_SPEED = 60
local DEFAULT_TURN_SPEED = 2.4
local DEFAULT_ACCEL = 22
local DEFAULT_BRAKE = 30
local DEFAULT_STEER_RESPONSE = 10
local DEFAULT_SLIP_DAMPING = 6
local DEFAULT_SUSPENSION_P = 1800
local DEFAULT_SUSPENSION_D = 240
local DEFAULT_GYRO_P = 5000
local DEFAULT_GYRO_D = 650
local STEERING_PARTICLE_MIN_SPEED = 5
local CAR_HEIGHT_DIAGNOSTICS = RunService:IsStudio()
local CAR_HEIGHT_ALERT_THRESHOLD = 2.5
local MAX_SPAWN_CORRECTION_ATTEMPTS = 2
local AUTO_FLIP_TRIGGER_SECONDS = 1.25
local AUTO_FLIP_COOLDOWN_SECONDS = 2
local AUTO_FLIP_MAX_LINEAR_SPEED = 10
local AUTO_FLIP_MAX_ANGULAR_SPEED = 3
local SPAWN_GROUND_CLEARANCE = 1
local MIN_EFFECTIVE_HEIGHT = 2.1
local AUTO_FIX_TAGGED_CARS = true
local AUTO_FIX_CLEAR_OWNERSHIP_ATTRS_IN_STUDIO = true
local ENABLE_LEGACY_LOCAL_CAR_SCRIPT = true
local DEFAULT_STEERING_WHEEL_ANGLE = math.rad(28)
local EXPLICIT_WHEEL_TOKENS = { "_flw", "_frw", "_rlw", "_rrw" }
local CAR_WHEEL_TAG = "CarWheel"
local CAR_WHEEL_ATTR = "CarWheel"
local CAR_WHEEL_POSITION_ATTR = "WheelPosition"
local WHEEL_POSITION_ORDER = { "fl", "fr", "rl", "rr" }

local isWheelWeld

local AUTO_FIX_CONFIG_DEFAULTS = {
	Height = 2.4, -- Prevent chassis/body from bottoming out on uneven roads
	Speed = 60,
	TurnSpeed = 3.5,
	Acceleration = 22,
	Braking = 30,
	SteerResponse = 10,
	SlipDamping = 6,
	SuspensionP = 1500,
	SuspensionD = 350,
	GyroP = 4000,
	GyroD = 850,
}
local DEALERSHIP_SPAWN_MAX_HEIGHT_OFFSET = 8
local DEALERSHIP_DEFAULT_PRICES = {
	low = 7500,
	med = 18000,
	high = 42000,
}

local cars = {}
local steppedConnection = nil
local registerCar
local findOwnedRecordByTemplate
local logCarHeightDiagnostics
local ownedStore = DataStoreAdapter.GetDataStore(OWNED_VEHICLE_DATASTORE)
local ownedByUserId = {}
local ownedDirtyByUserId = {}
local activeOwnedModelByUserId = {}
local dealershipPromptConnections = {}
local dealershipAccessUntilByUserId = {}
local dealershipAccessInstanceByUserId = {}
local dealershipRemotes = {}
local inventoryChangedCallback = nil
local noticeCallback = nil

local function fireInventoryChanged(player)
	if inventoryChangedCallback and player then
		inventoryChangedCallback(player)
	end
end

local function sendNotice(player, message)
	if noticeCallback and player and typeof(message) == "string" and message ~= "" then
		noticeCallback(player, message)
	end
end

local function findHumanoidRootPart(player)
	local character = player and player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
end

local function newOwnedData()
	return {
		vehicles = {},
		order = {},
	}
end

local function markOwnedDirty(player)
	if player then
		ownedDirtyByUserId[player.UserId] = true
	end
end

local function getOwnedData(player)
	local data = ownedByUserId[player.UserId]
	if not data then
		data = newOwnedData()
		ownedByUserId[player.UserId] = data
	end
	return data
end

local function sanitizeOwnedData(raw)
	local data = newOwnedData()
	if typeof(raw) ~= "table" then
		return data
	end

	local rawVehicles = raw.vehicles
	if typeof(rawVehicles) == "table" then
		for vehicleId, info in pairs(rawVehicles) do
			if typeof(vehicleId) == "string" and typeof(info) == "table" then
				local templateName = info.templateName
				local tier = info.tier
				if typeof(templateName) == "string" and templateName ~= "" and typeof(tier) == "string" then
					data.vehicles[vehicleId] = {
						vehicleId = vehicleId,
						templateName = templateName,
						displayName = typeof(info.displayName) == "string" and info.displayName or templateName,
						tier = string.lower(tier),
						price = typeof(info.price) == "number" and math.max(0, math.floor(info.price)) or 0,
						purchasedAt = typeof(info.purchasedAt) == "number" and info.purchasedAt or os.time(),
					}
				end
			end
		end
	end

	local rawOrder = raw.order
	if typeof(rawOrder) == "table" then
		for _, vehicleId in ipairs(rawOrder) do
			if typeof(vehicleId) == "string" and data.vehicles[vehicleId] then
				table.insert(data.order, vehicleId)
			end
		end
	end

	for vehicleId, _ in pairs(data.vehicles) do
		local present = false
		for _, orderedId in ipairs(data.order) do
			if orderedId == vehicleId then
				present = true
				break
			end
		end
		if not present then
			table.insert(data.order, vehicleId)
		end
	end

	return data
end

local function serializeOwnedData(data)
	return {
		vehicles = data.vehicles,
		order = data.order,
	}
end

local function saveOwnedData(player)
	local data = ownedByUserId[player.UserId]
	if not data then
		return false
	end

	local key = string.format("u_%d", player.UserId)
	local payload = serializeOwnedData(data)
	for attempt = 1, 3 do
		local ok = pcall(function()
			ownedStore:UpdateAsync(key, function()
				return payload
			end)
		end)
		if ok then
			ownedDirtyByUserId[player.UserId] = nil
			return true
		end
		task.wait(attempt)
	end
	return false
end

local function loadOwnedData(player)
	local key = string.format("u_%d", player.UserId)
	local loaded = nil
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return ownedStore:GetAsync(key)
		end)
		if ok then
			loaded = result
			break
		end
		task.wait(attempt)
	end
	ownedByUserId[player.UserId] = sanitizeOwnedData(loaded)
	fireInventoryChanged(player)
end

local function tierForDealership(instance)
	if CollectionService:HasTag(instance, LOW_DEALERSHIP_TAG) or CollectionService:HasTag(instance, LOW_DEALERSHIP_LEGACY_TAG) then
		return "low"
	end
	if CollectionService:HasTag(instance, MED_DEALERSHIP_TAG) or CollectionService:HasTag(instance, MED_DEALERSHIP_LEGACY_TAG) then
		return "med"
	end
	if CollectionService:HasTag(instance, HIGH_DEALERSHIP_TAG) then
		return "high"
	end
	local lowered = string.lower(instance.Name)
	if string.find(lowered, "low", 1, true) then
		return "low"
	end
	if string.find(lowered, "med", 1, true) or string.find(lowered, "medium", 1, true) then
		return "med"
	end
	if string.find(lowered, "high", 1, true) then
		return "high"
	end
	return nil
end

local function resolvePromptPart(instance)
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		if instance.PrimaryPart then
			return instance.PrimaryPart
		end
		return instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function getTierPrice(tier)
	return DEALERSHIP_DEFAULT_PRICES[tier] or DEALERSHIP_DEFAULT_PRICES.low
end

local function getTierFolderName(tier)
	if tier == "low" then
		return "Low"
	end
	if tier == "med" then
		return "Mid"
	end
	if tier == "high" then
		return "High"
	end
	return nil
end

local function getTaggedRoadParts()
	local roads = {}
	for _, tagName in ipairs({ ROADS_TAG, ROAD_TAG, ROAD_TAG_LOWER }) do
		for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
			if instance:IsA("BasePart") then
				table.insert(roads, instance)
			end
		end
	end
	return roads
end

local function parseChunkCoordinates(chunkName)
	local xStr, zStr = string.match(chunkName, "_(-?%d+)_z(-?%d+)$")
	if not xStr or not zStr then
		return nil, nil
	end
	return tonumber(xStr), tonumber(zStr)
end

local function isChunkFolder(instance)
	return instance and instance:IsA("Folder") and string.find(instance.Name, "^" .. CHUNK_NAME_PREFIX) ~= nil
end

local function findAncestorChunk(instance)
	local current = instance
	while current do
		if isChunkFolder(current) then
			return current
		end
		current = current.Parent
	end
	return nil
end

local function isRoadPart(instance)
	if not instance or not instance:IsA("BasePart") then
		return false
	end
	if CollectionService:HasTag(instance, ROADS_TAG) or CollectionService:HasTag(instance, ROAD_TAG) or CollectionService:HasTag(instance, ROAD_TAG_LOWER) then
		return true
	end
	local current = instance.Parent
	while current do
		if current.Name == "Roads" then
			return true
		end
		current = current.Parent
	end
	return false
end

local function collectRoadParts(root, out)
	if not root then
		return
	end
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("BasePart") then
			table.insert(out, descendant)
		end
	end
end

local function getChunkFromPlayerPosition(player)
	local root = findHumanoidRootPart(player)
	if not root then
		return nil
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character }
	params.IgnoreWater = true

	for _, yOffset in ipairs({ 12, 48, 120 }) do
		local origin = root.Position + Vector3.new(0, yOffset, 0)
		local result = workspace:Raycast(origin, Vector3.new(0, -400, 0), params)
		if result and result.Instance then
			local chunk = findAncestorChunk(result.Instance)
			if chunk then
				return chunk
			end
		end
	end

	return nil
end

local function collectNeighborChunkRoads(chunk, out)
	if not chunk or not chunk.Parent then
		return
	end

	local chunkX, chunkZ = parseChunkCoordinates(chunk.Name)
	if chunkX == nil or chunkZ == nil then
		collectRoadParts(chunk:FindFirstChild("Roads"), out)
		return
	end

	for dz = -1, 1 do
		for dx = -1, 1 do
			local neighborName = string.format("Chunk_%s_%d_z%d", string.match(chunk.Name, "^Chunk_([A-Z]+)_") or "", chunkX + dx, chunkZ + dz)
			local neighbor = chunk.Parent:FindFirstChild(neighborName)
			if neighbor and neighbor:IsA("Folder") then
				collectRoadParts(neighbor:FindFirstChild("Roads"), out)
			end
		end
	end
end

local function getCandidateRoadPartsNearPlayer(player, preferredSpawnPart)
	local root = findHumanoidRootPart(player)
	if not root then
		return {}
	end

	local roads = {}
	local seen = {}
	local function addRoad(road)
		if road and road:IsA("BasePart") and not seen[road] then
			seen[road] = true
			table.insert(roads, road)
		end
	end

	if isRoadPart(preferredSpawnPart) then
		addRoad(preferredSpawnPart)
	end

	local playerChunk = getChunkFromPlayerPosition(player)
	if playerChunk then
		collectNeighborChunkRoads(playerChunk, roads)
	end

	if #roads == 0 then
		local cityAssets = workspace:FindFirstChild(CITY_ASSETS_FOLDER_NAME)
		if cityAssets and cityAssets:IsA("Folder") then
			for _, district in ipairs(cityAssets:GetChildren()) do
				if district:IsA("Folder") then
					for _, chunk in ipairs(district:GetChildren()) do
						if isChunkFolder(chunk) then
							collectRoadParts(chunk:FindFirstChild("Roads"), roads)
						end
					end
				end
			end
		end
	end

	if #roads == 0 then
		for _, road in ipairs(getTaggedRoadParts()) do
			addRoad(road)
		end
	end

	table.sort(roads, function(a, b)
		local aDx = a.Position.X - root.Position.X
		local aDz = a.Position.Z - root.Position.Z
		local bDx = b.Position.X - root.Position.X
		local bDz = b.Position.Z - root.Position.Z
		local aHorizontal = (aDx * aDx) + (aDz * aDz)
		local bHorizontal = (bDx * bDx) + (bDz * bDz)
		if aHorizontal ~= bHorizontal then
			return aHorizontal < bHorizontal
		end
		return math.abs(a.Position.Y - root.Position.Y) < math.abs(b.Position.Y - root.Position.Y)
	end)

	return roads
end

local function getRoadSurfacePosition(roadPart, extentsY)
	return roadPart.Position + (roadPart.CFrame.UpVector * (roadPart.Size.Y * 0.5))
end

local function getRoadHitPosition(roads, worldPosition)
	if #roads == 0 then
		return nil, nil
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = roads
	params.IgnoreWater = true

	local origin = Vector3.new(worldPosition.X, worldPosition.Y + 250, worldPosition.Z)
	local result = workspace:Raycast(origin, Vector3.new(0, -900, 0), params)
	if result and result.Instance and result.Instance:IsA("BasePart") and result.Instance.CanCollide then
		return result.Position, result.Instance
	end

	return nil, nil
end

local function getRoadSurfacePositionNearPlayer(player, roads, extentsY)
	local root = findHumanoidRootPart(player)
	if not root or #roads == 0 then
		return nil, nil
	end

	local offsets = {
		Vector3.new(0, 0, 0),
		Vector3.new(8, 0, 0),
		Vector3.new(-8, 0, 0),
		Vector3.new(0, 0, 8),
		Vector3.new(0, 0, -8),
		Vector3.new(14, 0, 14),
		Vector3.new(-14, 0, 14),
		Vector3.new(14, 0, -14),
		Vector3.new(-14, 0, -14),
		Vector3.new(20, 0, 0),
		Vector3.new(-20, 0, 0),
		Vector3.new(0, 0, 20),
		Vector3.new(0, 0, -20),
	}

	for _, offset in ipairs(offsets) do
		local hitPosition, roadPart = getRoadHitPosition(roads, root.Position + offset)
		if hitPosition and roadPart then
			return hitPosition, roadPart
		end
	end

	return nil, nil
end

local function partHasExplicitWheelToken(part)
	local lowered = string.lower(part.Name)
	return string.find(lowered, "_flw", 1, true) ~= nil
		or string.find(lowered, "_frw", 1, true) ~= nil
		or string.find(lowered, "_rlw", 1, true) ~= nil
		or string.find(lowered, "_rrw", 1, true) ~= nil
end

local function getPartBottomOffsetYRelativeToCFrame(part, referenceCFrame)
	local localRight = referenceCFrame:VectorToObjectSpace(part.CFrame.RightVector)
	local localUp = referenceCFrame:VectorToObjectSpace(part.CFrame.UpVector)
	local localLook = referenceCFrame:VectorToObjectSpace(part.CFrame.LookVector)
	local halfHeightY =
		(math.abs(localRight.Y) * part.Size.X * 0.5)
		+ (math.abs(localUp.Y) * part.Size.Y * 0.5)
		+ (math.abs(localLook.Y) * part.Size.Z * 0.5)
	local centerY = referenceCFrame:PointToObjectSpace(part.Position).Y
	return centerY - halfHeightY
end

local function getModelLowestBottomOffsetY(model, referenceCFrame)
	local lowestWheelY = math.huge
	local lowestPartY = math.huge
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			local bottomY = getPartBottomOffsetYRelativeToCFrame(descendant, referenceCFrame)
			if bottomY < lowestPartY then
				lowestPartY = bottomY
			end
			if partHasExplicitWheelToken(descendant) and bottomY < lowestWheelY then
				lowestWheelY = bottomY
			end
		end
	end
	if lowestWheelY ~= math.huge then
		return lowestWheelY
	end
	if lowestPartY ~= math.huge then
		return lowestPartY
	end
	return 0
end

local function makeUprightSpawnCFrame(position, forward)
	local flatForward = Vector3.new(forward.X, 0, forward.Z)
	if flatForward.Magnitude < 0.01 then
		flatForward = Vector3.new(0, 0, -1)
	else
		flatForward = flatForward.Unit
	end
	return CFrame.lookAt(position, position + flatForward, Vector3.yAxis)
end

local function alignSpawnCFrameToSurface(model, baseCFrame, surfacePosition)
	local uprightBaseCFrame = makeUprightSpawnCFrame(baseCFrame.Position, baseCFrame.LookVector)
	local lowestOffsetY = getModelLowestBottomOffsetY(model, uprightBaseCFrame)
	local lift = SPAWN_GROUND_CLEARANCE - lowestOffsetY
	local adjustedPosition = surfacePosition + Vector3.new(0, lift, 0)
	return makeUprightSpawnCFrame(adjustedPosition, uprightBaseCFrame.LookVector)
end

local function computeRoadSpawnCandidates(player, extentsY, fallbackForward, preferredSpawnPart)
	local candidates = {}
	local seenRoads = {}
	local roads = getCandidateRoadPartsNearPlayer(player, preferredSpawnPart)
	local roadSurfacePosition, hitRoad = getRoadSurfacePositionNearPlayer(player, roads, extentsY)
	if roadSurfacePosition and hitRoad then
		local forward = Vector3.new(hitRoad.CFrame.LookVector.X, 0, hitRoad.CFrame.LookVector.Z)
		if forward.Magnitude < 0.01 then
			forward = fallbackForward
		else
			forward = forward.Unit
		end
		table.insert(candidates, {
			cframe = makeUprightSpawnCFrame(roadSurfacePosition, forward),
			road = hitRoad,
		})
		seenRoads[hitRoad] = true
	end

	for _, road in ipairs(roads) do
		if road and road:IsDescendantOf(workspace) and not seenRoads[road] then
			local forward = Vector3.new(road.CFrame.LookVector.X, 0, road.CFrame.LookVector.Z)
			if forward.Magnitude < 0.01 then
				forward = fallbackForward
			else
				forward = forward.Unit
			end
			local roadPos = getRoadSurfacePosition(road, extentsY)
			table.insert(candidates, {
				cframe = makeUprightSpawnCFrame(roadPos, forward),
				road = road,
			})
		end
	end
	return candidates
end

local function getTemplateRoots()
	local roots = {}
	local dealershipRoot = ReplicatedStorage:FindFirstChild(DEALERSHIP_TEMPLATE_ROOT_NAME)
	if dealershipRoot then
		for _, tierName in ipairs({ "Low", "Mid", "High" }) do
			local tierFolder = dealershipRoot:FindFirstChild(tierName)
			if tierFolder then
				table.insert(roots, tierFolder)
			end
		end
		table.insert(roots, dealershipRoot)
	end

	for _, rootName in ipairs(TEMPLATE_ROOT_NAMES) do
		local root = ReplicatedStorage:FindFirstChild(rootName)
		if root then
			table.insert(roots, root)
		end
	end

	if #roots == 0 then
		table.insert(roots, ReplicatedStorage)
	end

	return roots
end

local function getDealershipTierFolder(tier)
	local dealershipRoot = ReplicatedStorage:FindFirstChild(DEALERSHIP_TEMPLATE_ROOT_NAME)
	if not dealershipRoot then
		return nil
	end
	local tierFolderName = getTierFolderName(tier)
	if not tierFolderName then
		return nil
	end
	local tierFolder = dealershipRoot:FindFirstChild(tierFolderName)
	if tierFolder then
		return tierFolder
	end
	return nil
end

local function isVehicleTemplateModel(model)
	if not model:IsA("Model") then
		return false
	end
	if model:GetAttribute(OWNED_OWNER_USER_ID_ATTR) ~= nil then
		return false
	end
	if model:GetAttribute(TEMPLATE_MARKER_ATTR) == true then
		return true
	end
	if CollectionService:HasTag(model, CAR_TAG) then
		return true
	end
	return model:FindFirstChild("Configurations", true) ~= nil
		and model:FindFirstChild("Chassis", true) ~= nil
		and model:FindFirstChild("DriveSeat", true) ~= nil
end

local function findTemplateInRoots(predicate)
	for _, root in ipairs(getTemplateRoots()) do
		for _, descendant in ipairs(root:GetDescendants()) do
			if descendant:IsA("Model") and isVehicleTemplateModel(descendant) and predicate(descendant) then
				return descendant
			end
		end
	end
	return nil
end

local function findTemplateInTierFolder(tier, templateName)
	local tierFolder = getDealershipTierFolder(tier)
	if not tierFolder then
		return nil
	end

	if typeof(templateName) == "string" and templateName ~= "" then
		for _, descendant in ipairs(tierFolder:GetDescendants()) do
			if descendant:IsA("Model") and descendant.Name == templateName and isVehicleTemplateModel(descendant) then
				return descendant
			end
		end
	end

	for _, descendant in ipairs(tierFolder:GetDescendants()) do
		if descendant:IsA("Model") and isVehicleTemplateModel(descendant) then
			return descendant
		end
	end

	return nil
end

local function getDealershipCatalog(player, tier)
	local data = getOwnedData(player)
	local catalog = {}
	local tierFolder = getDealershipTierFolder(tier)
	if not tierFolder then
		return catalog
	end

	for _, model in ipairs(tierFolder:GetChildren()) do
		if model:IsA("Model") and isVehicleTemplateModel(model) then
			local price = model:GetAttribute(TEMPLATE_PRICE_ATTR)
			if typeof(price) ~= "number" then
				price = getTierPrice(tier)
			end
			price = math.max(0, math.floor(price))
			local displayName = model:GetAttribute(TEMPLATE_DISPLAY_NAME_ATTR)
			if typeof(displayName) ~= "string" or displayName == "" then
				displayName = model.Name
			end
			local owned = findOwnedRecordByTemplate(data, model.Name) ~= nil
			table.insert(catalog, {
				templateName = model.Name,
				displayName = displayName,
				price = price,
				owned = owned,
				tier = tier,
			})
		end
	end

	table.sort(catalog, function(a, b)
		return a.price < b.price
	end)

	return catalog
end

local function findTemplateInDealership(dealership)
	local explicitName = dealership:GetAttribute(TEMPLATE_NAME_ATTR)
	if typeof(explicitName) == "string" and explicitName ~= "" then
		local tier = tierForDealership(dealership)
		local byTierName = findTemplateInTierFolder(tier, explicitName)
		if byTierName then
			return byTierName
		end
		local namedTemplate = findTemplateInRoots(function(model)
			return model.Name == explicitName
		end)
		if namedTemplate then
			return namedTemplate
		end
	end

	for _, descendant in ipairs(dealership:GetDescendants()) do
		if descendant:IsA("Model") and CollectionService:HasTag(descendant, CAR_TAG) then
			return descendant
		end
	end

	for _, descendant in ipairs(dealership:GetDescendants()) do
		if descendant:IsA("Model") and descendant:GetAttribute(TEMPLATE_MARKER_ATTR) == true then
			return descendant
		end
	end

	return nil
end

local function findTemplateByTier(tier)
	local inTierFolder = findTemplateInTierFolder(tier)
	if inTierFolder then
		return inTierFolder
	end

	local byTier = findTemplateInRoots(function(model)
		local taggedTier = model:GetAttribute(TEMPLATE_TIER_ATTR)
		return typeof(taggedTier) == "string" and string.lower(taggedTier) == tier
	end)
	if byTier then
		return byTier
	end

	local byName = findTemplateInRoots(function(model)
		local lowered = string.lower(model.Name)
		return string.find(lowered, tier, 1, true) ~= nil
	end)
	if byName then
		return byName
	end

	return findTemplateInRoots(function()
		return true
	end)
end

local function findNearestTaggedSpawn(dealership, tagName)
	local dealershipOriginPart = resolvePromptPart(dealership)
	local dealershipOriginPos = dealershipOriginPart and dealershipOriginPart.Position or nil
	local bestPart = nil
	local bestDistance = math.huge
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsA("BasePart") then
			if tagged:IsDescendantOf(dealership) then
				return tagged
			end
			if dealershipOriginPos then
				local distance = (tagged.Position - dealershipOriginPos).Magnitude
				if distance < bestDistance then
					bestDistance = distance
					bestPart = tagged
				end
			elseif not bestPart then
				bestPart = tagged
			end
		end
	end
	return bestPart
end

local function resolveShowcaseSpawnPointForDealership(dealership)
	local showcaseTagged = findNearestTaggedSpawn(dealership, SHOWCASE_SPAWN_POINT_TAG)
	if showcaseTagged then
		return showcaseTagged
	end

	local namedShowcase = dealership:FindFirstChild(SHOWCASE_SPAWN_POINT_TAG, true)
	if namedShowcase and namedShowcase:IsA("BasePart") then
		return namedShowcase
	end

	return nil
end

local function resolveVehicleSpawnPointForDealership(dealership)
	local dealershipOriginPart = resolvePromptPart(dealership)
	local taggedSpawn = findNearestTaggedSpawn(dealership, CAR_SPAWN_POINT_TAG)
	if taggedSpawn then
		if dealershipOriginPart and (taggedSpawn.Position.Y - dealershipOriginPart.Position.Y) > DEALERSHIP_SPAWN_MAX_HEIGHT_OFFSET then
			warn(string.format(
				"[CarService] Ignoring elevated dealership spawn point %s for %s (offsetY=%.2f)",
				taggedSpawn:GetFullName(),
				dealership:GetFullName(),
				taggedSpawn.Position.Y - dealershipOriginPart.Position.Y
			))
		else
		return taggedSpawn
		end
	end

	local named = dealership:FindFirstChild(CAR_SPAWN_POINT_TAG, true)
	if named and named:IsA("BasePart") then
		if dealershipOriginPart and (named.Position.Y - dealershipOriginPart.Position.Y) > DEALERSHIP_SPAWN_MAX_HEIGHT_OFFSET then
			warn(string.format(
				"[CarService] Ignoring elevated named dealership spawn point %s for %s (offsetY=%.2f)",
				named:GetFullName(),
				dealership:GetFullName(),
				named.Position.Y - dealershipOriginPart.Position.Y
			))
		else
		return named
		end
	end

	return nil
end

local function getGroundPosition(position, ignoreList, extentsY)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreList
	params.IgnoreWater = true
	local lift = math.max(1, (extentsY * 0.5) + SPAWN_GROUND_CLEARANCE)

	local rayStart = position + Vector3.new(0, 80, 0)
	local result = workspace:Raycast(rayStart, Vector3.new(0, -220, 0), params)
	if result and result.Instance and result.Instance.CanCollide then
		return result.Position + Vector3.new(0, lift, 0)
	end
	return position + Vector3.new(0, lift, 0)
end

local function isSpawnClear(spawnCFrame, extents, ignoreList)
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = ignoreList

	local querySize = Vector3.new(
		math.max(8, extents.X + 2),
		math.max(5, extents.Y + 2),
		math.max(8, extents.Z + 2)
	)

	local parts = workspace:GetPartBoundsInBox(spawnCFrame, querySize, overlap)
	for _, part in ipairs(parts) do
		if part.CanCollide and part.Transparency < 1 then
			return false
		end
	end

	return true
end

local function computeSpawnCFrame(player, templateModel, preferredSpawnPart)
	local root = findHumanoidRootPart(player)
	local extents = templateModel:GetExtentsSize()
	if not root then
		if preferredSpawnPart then
			local baseCFrame = makeUprightSpawnCFrame(preferredSpawnPart.Position, preferredSpawnPart.CFrame.LookVector)
			local surfacePosition = preferredSpawnPart.Position + (preferredSpawnPart.CFrame.UpVector * (preferredSpawnPart.Size.Y * 0.5))
			return alignSpawnCFrameToSurface(templateModel, baseCFrame, surfacePosition)
		end
		return CFrame.new(0, 10, 0)
	end

	local ignore = { player.Character, templateModel }
	local forward = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if forward.Magnitude < 0.01 then
		forward = Vector3.new(0, 0, -1)
	else
		forward = forward.Unit
	end

	if not preferredSpawnPart then
		local right = Vector3.new(root.CFrame.RightVector.X, 0, root.CFrame.RightVector.Z)
		if right.Magnitude < 0.01 then
			right = Vector3.new(1, 0, 0)
		else
			right = right.Unit
		end

		local nearbyOffsets = {
			(forward * 18),
			(forward * 14) + (right * 10),
			(forward * 14) - (right * 10),
			(right * 14),
			-(right * 14),
			(forward * -12),
		}

		for _, offset in ipairs(nearbyOffsets) do
			local targetPosition = root.Position + offset
			local groundedPosition = getGroundPosition(targetPosition, ignore, extents.Y)
			local alignedCFrame = alignSpawnCFrameToSurface(
				templateModel,
				makeUprightSpawnCFrame(groundedPosition, forward),
				groundedPosition
			)
			if isSpawnClear(alignedCFrame, extents, ignore) then
				return alignedCFrame
			end
		end
	end

	local roadCandidates = computeRoadSpawnCandidates(player, extents.Y, forward, preferredSpawnPart)
	for _, candidate in ipairs(roadCandidates) do
		local alignedCFrame = alignSpawnCFrameToSurface(templateModel, candidate.cframe, candidate.cframe.Position)
		if isSpawnClear(alignedCFrame, extents, { player.Character, templateModel, candidate.road }) then
			return alignedCFrame
		end
	end
	if #roadCandidates > 0 then
		return alignSpawnCFrameToSurface(templateModel, roadCandidates[1].cframe, roadCandidates[1].cframe.Position)
	end

	local fallback = root.Position + Vector3.new(0, math.max(8, extents.Y), 0)
	return alignSpawnCFrameToSurface(templateModel, makeUprightSpawnCFrame(fallback, forward), fallback)
end

local function destroyActiveOwnedVehicle(player)
	local active = activeOwnedModelByUserId[player.UserId]
	if active and active.Parent then
		active:Destroy()
	end
	activeOwnedModelByUserId[player.UserId] = nil
end

findOwnedRecordByTemplate = function(data, templateName)
	for _, vehicleId in ipairs(data.order) do
		local record = data.vehicles[vehicleId]
		if record and record.templateName == templateName then
			return record
		end
	end
	return nil
end

local function createVehicleRecord(data, templateModel, tier, price)
	local seed = math.floor(os.clock() * 1000)
	local vehicleId = string.format("%d_%d_%d", os.time(), seed, math.random(1000, 9999))
	local displayName = templateModel:GetAttribute(TEMPLATE_DISPLAY_NAME_ATTR)
	if typeof(displayName) ~= "string" or displayName == "" then
		displayName = templateModel.Name
	end

	data.vehicles[vehicleId] = {
		vehicleId = vehicleId,
		templateName = templateModel.Name,
		displayName = displayName,
		tier = tier,
		price = math.max(0, math.floor(price)),
		purchasedAt = os.time(),
	}
	table.insert(data.order, vehicleId)
	return data.vehicles[vehicleId]
end

local function findTemplateForRecord(record)
	local named = findTemplateInRoots(function(model)
		return model.Name == record.templateName
	end)
	if named then
		return named
	end
	return findTemplateByTier(record.tier)
end

local function spawnOwnedVehicleFromRecord(player, record, preferredSpawnPart)
	local template = findTemplateForRecord(record)
	if not template then
		return false, "No car template found for this vehicle"
	end

	local hadActiveOwnedVehicle = activeOwnedModelByUserId[player.UserId] ~= nil
	destroyActiveOwnedVehicle(player)

	local clone = template:Clone()
	clone:SetAttribute(OWNED_OWNER_USER_ID_ATTR, player.UserId)
	clone:SetAttribute(OWNED_VEHICLE_ID_ATTR, record.vehicleId)
	clone:SetAttribute(OWNED_TEMPLATE_NAME_ATTR, record.templateName)
	clone:SetAttribute(OWNED_TIER_ATTR, record.tier)

	if not CollectionService:HasTag(clone, CAR_TAG) then
		CollectionService:AddTag(clone, CAR_TAG)
	end

	clone.Parent = workspace
	local spawnCFrame = computeSpawnCFrame(player, clone, preferredSpawnPart)
	clone:PivotTo(spawnCFrame)
	if not isSpawnClear(spawnCFrame, clone:GetExtentsSize(), { player.Character, clone }) then
		local retryCFrame = computeSpawnCFrame(player, clone, nil)
		clone:PivotTo(retryCFrame)
	end
	activeOwnedModelByUserId[player.UserId] = clone

	registerCar(clone)
	return true, string.format("%s %s", hadActiveOwnedVehicle and "Respawned" or "Spawned", record.displayName)
end

local function grantDealershipAccess(player, dealership)
	dealershipAccessUntilByUserId[player.UserId] = os.clock() + DEALERSHIP_ACCESS_SECONDS
	dealershipAccessInstanceByUserId[player.UserId] = dealership
end

local function revokeDealershipAccess(player)
	dealershipAccessUntilByUserId[player.UserId] = nil
	dealershipAccessInstanceByUserId[player.UserId] = nil
end

local function hasDealershipAccess(player, expectedDealership)
	local expiresAt = dealershipAccessUntilByUserId[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end
	local dealership = dealershipAccessInstanceByUserId[player.UserId]
	if not dealership or not dealership:IsDescendantOf(workspace) then
		return false
	end
	if expectedDealership and dealership ~= expectedDealership then
		return false
	end
	return true
end

local function openDealershipForPlayer(player, dealership)
	if not dealershipRemotes.opened then
		return
	end
	local tier = tierForDealership(dealership)
	if not tier then
		sendNotice(player, "This dealership has no tier tag")
		return
	end
	grantDealershipAccess(player, dealership)
	local spawnPoint = resolveShowcaseSpawnPointForDealership(dealership)
	local wallet = MoneyService.GetMoney(player)
	dealershipRemotes.opened:FireClient(player, {
		dealershipName = dealership.Name,
		tier = tier,
		vehicles = getDealershipCatalog(player, tier),
		wallet = wallet,
		spawnPart = spawnPoint,
	})
end

local function closeDealershipForPlayer(player)
	revokeDealershipAccess(player)
	if dealershipRemotes.closed then
		dealershipRemotes.closed:FireClient(player)
	end
end

local function purchaseFromDealership(player, dealership, requestedTemplateName)
	local tier = tierForDealership(dealership)
	if not tier then
		sendNotice(player, "This dealership has no tier tag")
		return
	end

	local template = findTemplateInTierFolder(tier, requestedTemplateName)
		or findTemplateInDealership(dealership)
		or findTemplateByTier(tier)
	if not template then
		sendNotice(player, "No vehicle template available for this dealership")
		return
	end

	local data = getOwnedData(player)
	local alreadyOwned = findOwnedRecordByTemplate(data, template.Name)
	if alreadyOwned then
		local spawnPoint = resolveVehicleSpawnPointForDealership(dealership)
		local spawned, message = spawnOwnedVehicleFromRecord(player, alreadyOwned, spawnPoint)
		sendNotice(player, spawned and message or "Could not call owned vehicle")
		fireInventoryChanged(player)
		if spawned then
			closeDealershipForPlayer(player)
		end
		return
	end

	local configuredPrice = template:GetAttribute(TEMPLATE_PRICE_ATTR)
	local price = getTierPrice(tier)
	if typeof(configuredPrice) == "number" then
		price = math.max(0, math.floor(configuredPrice))
	end

	local spent = MoneyService.TrySpendMoney(player, price)
	if typeof(spent) ~= "number" or spent < price then
		sendNotice(player, string.format("Need $%d to purchase this vehicle", price))
		return
	end

	local record = createVehicleRecord(data, template, tier, price)
	markOwnedDirty(player)
	local firstSpawnPoint = resolveVehicleSpawnPointForDealership(dealership)
	local spawned, spawnMessage = spawnOwnedVehicleFromRecord(player, record, firstSpawnPoint)
	if not spawned then
		data.vehicles[record.vehicleId] = nil
		for i, vehicleId in ipairs(data.order) do
			if vehicleId == record.vehicleId then
				table.remove(data.order, i)
				break
			end
		end
		MoneyService.AddMoney(player, price, "car_sale")
		sendNotice(player, spawnMessage)
		return
	end

	sendNotice(player, string.format("Purchased %s for $%d", record.displayName, price))
	fireInventoryChanged(player)
	closeDealershipForPlayer(player)
end

local function ensureDealershipPrompt(dealership)
	local tier = tierForDealership(dealership)
	if not tier then
		return
	end

	local promptPart = resolvePromptPart(dealership)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild(DEALERSHIP_PROMPT_NAME)
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = DEALERSHIP_PROMPT_NAME
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end

	prompt.ActionText = "Buy Vehicle"
	prompt.ObjectText = string.format("%s Dealership", string.upper(string.sub(tier, 1, 1)) .. string.sub(tier, 2))
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	if dealershipPromptConnections[dealership] then
		return
	end

	dealershipPromptConnections[dealership] = prompt.Triggered:Connect(function(player)
		openDealershipForPlayer(player, dealership)
	end)
end

local function ensureDealershipPrompts()
	local DEALERSHIP_TAGS = {
		LOW_DEALERSHIP_TAG, LOW_DEALERSHIP_LEGACY_TAG,
		MED_DEALERSHIP_TAG, MED_DEALERSHIP_LEGACY_TAG,
		HIGH_DEALERSHIP_TAG,
	}
	for _, tag in ipairs(DEALERSHIP_TAGS) do
		for _, instance in ipairs(CollectionService:GetTagged(tag)) do
			ensureDealershipPrompt(instance)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(ensureDealershipPrompt)
	end
end

local function handleDealershipAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "CloseDealership" then
		closeDealershipForPlayer(player)
		return
	end

	if action == "PurchaseVehicle" then
		local dealership = dealershipAccessInstanceByUserId[player.UserId]
		if not dealership or not hasDealershipAccess(player, dealership) then
			sendNotice(player, "Use a dealership first")
			return
		end

		local templateName = payload.templateName
		if typeof(templateName) ~= "string" or templateName == "" then
			sendNotice(player, "Invalid vehicle selection")
			return
		end

		purchaseFromDealership(player, dealership, templateName)
		return
	end

	if action == "RefreshDealership" then
		local dealership = dealershipAccessInstanceByUserId[player.UserId]
		if dealership and hasDealershipAccess(player, dealership) then
			openDealershipForPlayer(player, dealership)
		end
	end
end

local function createDealershipRemotes()
	local folder = ReplicatedStorage:FindFirstChild("CarRemotes")
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "CarRemotes"
		folder.Parent = ReplicatedStorage
	end

	local openedRemote = folder:FindFirstChild("DealershipOpened")
	if openedRemote and not openedRemote:IsA("RemoteEvent") then
		openedRemote:Destroy()
		openedRemote = nil
	end
	if not openedRemote then
		openedRemote = Instance.new("RemoteEvent")
		openedRemote.Name = "DealershipOpened"
		openedRemote.Parent = folder
	end

	local closedRemote = folder:FindFirstChild("DealershipClosed")
	if closedRemote and not closedRemote:IsA("RemoteEvent") then
		closedRemote:Destroy()
		closedRemote = nil
	end
	if not closedRemote then
		closedRemote = Instance.new("RemoteEvent")
		closedRemote.Name = "DealershipClosed"
		closedRemote.Parent = folder
	end

	local actionRemote = folder:FindFirstChild("DealershipAction")
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = "DealershipAction"
		actionRemote.Parent = folder
	end

	dealershipRemotes.opened = openedRemote
	dealershipRemotes.closed = closedRemote
	dealershipRemotes.action = actionRemote

	actionRemote.OnServerEvent:Connect(handleDealershipAction)
end

local function getNumberValue(container, childName, fallback)
	if not container then
		return fallback
	end
	local valueObject = container:FindFirstChild(childName)
	if not valueObject then
		return fallback
	end
	local value = tonumber(valueObject.Value)
	if typeof(value) ~= "number" then
		return fallback
	end
	return value
end

local function ensureNumberValue(parent, name, value, overwrite)
	local node = parent:FindFirstChild(name)
	if node and not node:IsA("NumberValue") then
		node:Destroy()
		node = nil
	end
	if not node then
		node = Instance.new("NumberValue")
		node.Name = name
		node.Parent = parent
		node.Value = value
		return node
	end
	if overwrite then
		node.Value = value
	end
	return node
end

local function hasWeldConstraintBetween(partA, partB)
	for _, child in ipairs(partA:GetChildren()) do
		if child:IsA("WeldConstraint") then
			if (child.Part0 == partA and child.Part1 == partB) or (child.Part0 == partB and child.Part1 == partA) then
				return true
			end
		end
	end
	for _, child in ipairs(partB:GetChildren()) do
		if child:IsA("WeldConstraint") then
			if (child.Part0 == partA and child.Part1 == partB) or (child.Part0 == partB and child.Part1 == partA) then
				return true
			end
		end
	end
	return false
end

local function ensureWeldConstraint(partA, partB)
	if hasWeldConstraintBetween(partA, partB) then
		return
	end
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = partA
	weld.Part1 = partB
	weld.Parent = partA
end

local function ensureCarRuntimeSetup(model)
	if not AUTO_FIX_TAGGED_CARS then
		return
	end

	local configurations = model:FindFirstChild("Configurations", true)
	if configurations and not configurations:IsA("Folder") then
		configurations:Destroy()
		configurations = nil
	end
	if not configurations then
		configurations = Instance.new("Folder")
		configurations.Name = "Configurations"
		configurations.Parent = model
	end
	for name, value in pairs(AUTO_FIX_CONFIG_DEFAULTS) do
		ensureNumberValue(configurations, name, value, true)
	end

	local bboxCFrame, bboxSize = model:GetBoundingBox()
	local chassis = model:FindFirstChild("Chassis", true)
	if chassis and not chassis:IsA("BasePart") then
		chassis:Destroy()
		chassis = nil
	end
	local targetSize = Vector3.new(
		math.max(3, bboxSize.X * 0.6),
		math.max(0.8, bboxSize.Y * 0.35),
		math.max(5, bboxSize.Z * 0.6)
	)
	local bottomClearance = math.max(0.55, bboxSize.Y * 0.12) + 0.3
	local verticalOffset = math.max(0, (bboxSize.Y / 2) - (targetSize.Y / 2) - bottomClearance)
	local chassisCFrame = bboxCFrame * CFrame.new(0, -verticalOffset, 0)
	if not chassis then
		chassis = Instance.new("Part")
		chassis.Name = "Chassis"
		chassis.Size = targetSize
		chassis.Transparency = 1
		chassis.Parent = model
	else
		chassis.Size = targetSize
	end
	chassis.CFrame = chassisCFrame

	local driveSeat = model:FindFirstChild("DriveSeat", true)
	if driveSeat and not (driveSeat:IsA("VehicleSeat") or driveSeat:IsA("Seat")) then
		driveSeat:Destroy()
		driveSeat = nil
	end
	if not driveSeat then
		driveSeat = Instance.new("VehicleSeat")
		driveSeat.Name = "DriveSeat"
		driveSeat.Size = Vector3.new(2, 1, 2)
		driveSeat.CFrame = bboxCFrame * CFrame.new(0, math.max(1.5, bboxSize.Y * 0.15), 0)
		driveSeat.Parent = model
	end

	chassis.Anchored = false
	chassis.CanCollide = true
	chassis.Massless = false
	driveSeat.Anchored = false
	driveSeat.CanCollide = false

	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			if desc ~= chassis and desc ~= driveSeat then
				desc.Massless = true
				desc.CanCollide = false
				ensureWeldConstraint(chassis, desc)
			end
		end
	end

	pcall(function()
		model.PrimaryPart = chassis
	end)

	if AUTO_FIX_CLEAR_OWNERSHIP_ATTRS_IN_STUDIO and RunService:IsStudio() then
		local ownedVehicleId = model:GetAttribute(OWNED_VEHICLE_ID_ATTR)
		if typeof(ownedVehicleId) ~= "string" or ownedVehicleId == "" then
			model:SetAttribute(OWNED_OWNER_USER_ID_ATTR, nil)
		end
	end
end

local function zeroForces(state)
	state.bodyPosition.MaxForce = Vector3.zero
	state.bodyGyro.MaxTorque = Vector3.zero
end

local function computeCarMass(model)
	local total = 0
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			total += descendant:GetMass() * workspace.Gravity
		end
	end
	return total
end

local function round2(value)
	if typeof(value) ~= "number" then
		return nil
	end
	return math.round(value * 100) / 100
end

local function formatDiag(value)
	local rounded = round2(value)
	if rounded == nil then
		return "n/a"
	end
	return string.format("%.2f", rounded)
end

local function raycastGroundDistance(origin, model)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }

	local result = workspace:Raycast(origin, Vector3.new(0, -500, 0), params)
	if not result or not result.Instance or not result.Instance.CanCollide then
		return nil
	end

	return origin.Y - result.Position.Y
end

local function getPartBottomY(part)
	local halfHeightY =
		(math.abs(part.CFrame.RightVector.Y) * part.Size.X * 0.5)
		+ (math.abs(part.CFrame.UpVector.Y) * part.Size.Y * 0.5)
		+ (math.abs(part.CFrame.LookVector.Y) * part.Size.Z * 0.5)
	return part.Position.Y - halfHeightY
end

local function normalizeWheelPositionToken(value)
	if typeof(value) ~= "string" then
		return nil
	end
	local lowered = string.lower(value)
	local compact = string.gsub(lowered, "[^%a]", "")
	if compact == "fl" or compact == "flw" or compact == "frontleft" or compact == "frontleftwheel" then
		return "fl"
	end
	if compact == "fr" or compact == "frw" or compact == "frontright" or compact == "frontrightwheel" then
		return "fr"
	end
	if compact == "rl" or compact == "rlw" or compact == "rearleft" or compact == "rearleftwheel" then
		return "rl"
	end
	if compact == "rr" or compact == "rrw" or compact == "rearright" or compact == "rearrightwheel" then
		return "rr"
	end
	return nil
end

local function nameHasExplicitWheelToken(name)
	local lowered = string.lower(name)
	for _, token in ipairs(EXPLICIT_WHEEL_TOKENS) do
		if string.find(lowered, token, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function getExplicitWheelPositionKey(part)
	local attrKey = normalizeWheelPositionToken(part:GetAttribute(CAR_WHEEL_POSITION_ATTR))
	if attrKey then
		return attrKey
	end
	local nameKey = normalizeWheelPositionToken(part.Name)
	if nameKey then
		return nameKey
	end
	return nil
end

local function isExplicitWheelPart(part)
	return CollectionService:HasTag(part, CAR_WHEEL_TAG)
		or part:GetAttribute(CAR_WHEEL_ATTR) == true
		or getExplicitWheelPositionKey(part) ~= nil
		or nameHasExplicitWheelToken(part.Name)
end

local function nameLooksLikeWheel(name)
	local lowered = string.lower(name)
	return string.find(lowered, "wheel", 1, true) ~= nil
		or string.find(lowered, "tire", 1, true) ~= nil
		or string.find(lowered, "tyre", 1, true) ~= nil
		or string.find(lowered, "rim", 1, true) ~= nil
end

local function hasWheelishAncestor(instance)
	local current = instance.Parent
	while current do
		if nameLooksLikeWheel(current.Name) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function getWheelLikeShapeScore(part)
	local size = part.Size
	local dims = { size.X, size.Y, size.Z }
	table.sort(dims)
	local thinnest = dims[1]
	local middle = dims[2]
	local largest = dims[3]
	if largest <= 0 then
		return 0
	end
	local roundness = 1 - math.abs(largest - middle) / largest
	local thinness = 1 - (thinnest / largest)
	return math.clamp((roundness * 0.6) + (thinness * 0.4), 0, 1)
end

local function getWheelCandidateScore(state, part, bboxCFrame, bboxSize)
	local relative = bboxCFrame:PointToObjectSpace(part.Position)
	local yMin = -bboxSize.Y * 0.5
	local yMax = bboxSize.Y * 0.5
	local yRange = math.max(0.001, yMax - yMin)
	local lowScore = math.clamp((yMax - relative.Y) / yRange, 0, 1)
	local sideScore = math.clamp(math.abs(relative.X) / math.max(0.001, bboxSize.X * 0.5), 0, 1)
	local endScore = math.clamp(math.abs(relative.Z) / math.max(0.001, bboxSize.Z * 0.5), 0, 1)
	local shapeScore = getWheelLikeShapeScore(part)
	local nameBonus = nameLooksLikeWheel(part.Name) and 0.25 or 0
	local ancestorBonus = hasWheelishAncestor(part) and 0.15 or 0
	local jointBonus = part:FindFirstChild("WheelWeld") and 0.2 or 0

	if part == state.chassis or part == state.driveSeat then
		return -1
	end

	return (lowScore * 0.35)
		+ (sideScore * 0.2)
		+ (endScore * 0.15)
		+ (shapeScore * 0.3)
		+ nameBonus
		+ ancestorBonus
		+ jointBonus
end

local function isLikelyWheelPart(state, part, bboxCFrame, bboxSize)
	if not part:IsA("BasePart") or part == state.chassis or part == state.driveSeat then
		return false
	end

	local relative = bboxCFrame:PointToObjectSpace(part.Position)
	local inLowerHalf = relative.Y <= (bboxSize.Y * 0.1)
	local nearSide = math.abs(relative.X) >= (bboxSize.X * 0.18)
	local nearFrontOrRear = math.abs(relative.Z) >= (bboxSize.Z * 0.18)
	local looksLikeWheelName = nameLooksLikeWheel(part.Name) or hasWheelishAncestor(part)
	local hasWheelWeldChild = part:FindFirstChild("WheelWeld") ~= nil
	local score = getWheelCandidateScore(state, part, bboxCFrame, bboxSize)

	return inLowerHalf and (nearSide or nearFrontOrRear) and (
		looksLikeWheelName
		or hasWheelWeldChild
		or score >= 0.72
	)
end

local function addWheelCandidate(wheels, seen, candidate)
	if candidate and candidate:IsA("BasePart") and not seen[candidate] then
		seen[candidate] = true
		table.insert(wheels, candidate)
	end
end

local function getExplicitWheelParts(model)
	local wheels = {}
	local wheelsByPosition = {}
	local unordered = {}
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") and isExplicitWheelPart(descendant) then
			local positionKey = getExplicitWheelPositionKey(descendant)
			if positionKey and not wheelsByPosition[positionKey] then
				wheelsByPosition[positionKey] = descendant
			else
				table.insert(unordered, descendant)
			end
		end
	end
	for _, positionKey in ipairs(WHEEL_POSITION_ORDER) do
		local wheel = wheelsByPosition[positionKey]
		if wheel then
			table.insert(wheels, wheel)
		end
	end
	for _, wheel in ipairs(unordered) do
		table.insert(wheels, wheel)
	end
	return wheels
end

local function getWheelParts(state)
	local wheels = {}
	local seen = {}
	for _, wheel in ipairs(state.wheelParts or {}) do
		if wheel and wheel.Parent then
			addWheelCandidate(wheels, seen, wheel)
		end
	end

	if #wheels >= 4 then
		return wheels
	end

	for _, thruster in ipairs(state.thrusters or {}) do
		if thruster and thruster.Parent then
			local wheelWeld = thruster:FindFirstChild("WheelWeld")
			if isWheelWeld(wheelWeld) and wheelWeld.Part1 and wheelWeld.Part1:IsA("BasePart") and not seen[wheelWeld.Part1] then
				seen[wheelWeld.Part1] = true
				table.insert(wheels, wheelWeld.Part1)
			end
		end
	end

	if #wheels == 0 and state and state.model and state.model.Parent then
		for _, descendant in ipairs(state.model:GetDescendants()) do
			if isWheelWeld(descendant) then
				addWheelCandidate(wheels, seen, descendant.Part1)
				addWheelCandidate(wheels, seen, descendant.Part0)
			end
		end
	end

	if #wheels == 0 and state and state.model and state.model.Parent then
		local bboxCFrame, bboxSize = state.model:GetBoundingBox()
		local candidates = {}
		for _, descendant in ipairs(state.model:GetDescendants()) do
			if descendant:IsA("BasePart") and not seen[descendant] then
				local score = getWheelCandidateScore(state, descendant, bboxCFrame, bboxSize)
				if isLikelyWheelPart(state, descendant, bboxCFrame, bboxSize) then
					table.insert(candidates, {
						part = descendant,
						score = score,
					})
				end
			end
		end
		table.sort(candidates, function(left, right)
			return left.score > right.score
		end)
		for index = 1, math.min(#candidates, 6) do
			addWheelCandidate(wheels, seen, candidates[index].part)
		end
	end

	return wheels
end

local function classifySurfaceInstance(instance)
	if not instance then
		return "none"
	end
	if CollectionService:HasTag(instance, ROADS_TAG)
		or CollectionService:HasTag(instance, ROAD_TAG)
		or CollectionService:HasTag(instance, ROAD_TAG_LOWER)
	then
		return "road"
	end
	local current = instance
	while current do
		if current.Name == "Roads" then
			return "road"
		end
		if current.Name == "Buildings" then
			return "building"
		end
		current = current.Parent
	end
	return instance:GetFullName()
end

local function getWheelSupportDiagnostics(state)
	local wheels = getWheelParts(state)
	local lowestWheelBottomY = math.huge
	local lowestWheelToGround = nil
	local lowestWheelSupport = "none"
	local supportedWheelCount = 0

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { state.model }
	params.IgnoreWater = true

	for _, wheel in ipairs(wheels) do
		local bottomY = getPartBottomY(wheel)
		if bottomY < lowestWheelBottomY then
			lowestWheelBottomY = bottomY
		end

		local start = Vector3.new(wheel.Position.X, bottomY + 0.1, wheel.Position.Z)
		local result = workspace:Raycast(start, Vector3.new(0, -8, 0), params)
		if result and result.Instance and result.Instance.CanCollide then
			supportedWheelCount += 1
			local distance = start.Y - result.Position.Y
			if lowestWheelToGround == nil or distance < lowestWheelToGround then
				lowestWheelToGround = distance
				lowestWheelSupport = classifySurfaceInstance(result.Instance)
			end
		end
	end

	local lowestNonWheelBottomY = math.huge
	local lowestNonWheelPartName = "none"
	local wheelSet = {}
	for _, wheel in ipairs(wheels) do
		wheelSet[wheel] = true
	end
	for _, descendant in ipairs(state.model:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant.CanCollide and not wheelSet[descendant] then
			local bottomY = getPartBottomY(descendant)
			if bottomY < lowestNonWheelBottomY then
				lowestNonWheelBottomY = bottomY
				lowestNonWheelPartName = descendant:GetFullName()
			end
		end
	end

	if lowestWheelBottomY == math.huge then
		lowestWheelBottomY = nil
	end
	if lowestNonWheelBottomY == math.huge then
		lowestNonWheelBottomY = nil
	end

	return {
		wheelCount = #wheels,
		supportedWheelCount = supportedWheelCount,
		lowestWheelBottomY = lowestWheelBottomY,
		lowestWheelToGround = lowestWheelToGround,
		lowestWheelSupport = lowestWheelSupport,
		lowestNonWheelBottomY = lowestNonWheelBottomY,
		lowestNonWheelPartName = lowestNonWheelPartName,
	}
end

local function resetModelVelocities(model)
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.AssemblyLinearVelocity = Vector3.zero
			descendant.AssemblyAngularVelocity = Vector3.zero
		end
	end
end

local function tryCorrectOwnedCarSpawn(state, reason, invalidReason)
	if not state or not state.model or not state.model.Parent then
		return false
	end
	if (state.spawnCorrectionAttempts or 0) >= MAX_SPAWN_CORRECTION_ATTEMPTS then
		return false
	end
	if state.driveSeat.Occupant then
		return false
	end

	local ownerUserId = state.model:GetAttribute(OWNED_OWNER_USER_ID_ATTR)
	if typeof(ownerUserId) ~= "number" then
		return false
	end

	local ownerPlayer = Players:GetPlayerByUserId(ownerUserId)
	if not ownerPlayer then
		return false
	end

	state.spawnCorrectionAttempts = (state.spawnCorrectionAttempts or 0) + 1
	local targetCFrame = computeSpawnCFrame(ownerPlayer, state.model, nil)
	zeroForces(state)
	state.model:PivotTo(targetCFrame)
	resetModelVelocities(state.model)

	if CAR_HEIGHT_DIAGNOSTICS then
		warn(string.format(
			"[CarService] %s correcting invalid settled spawn (%s) attempt=%d reason=%s",
			state.model:GetFullName(),
			invalidReason,
			state.spawnCorrectionAttempts,
			reason
		))
	end

	task.delay(1, function()
		if cars[state.model] == state then
			logCarHeightDiagnostics(state, "register+1s-corrected")
		end
	end)

	return true
end

local function tryAutoFlipCar(state, dt)
	if not state or not state.model or not state.model.Parent then
		return false
	end

	local nowClock = os.clock()
	if nowClock < (state.autoFlipCooldownUntil or 0) then
		state.upsideDownTime = 0
		return false
	end

	local upY = state.chassis.CFrame.UpVector.Y
	local planarSpeed = Vector3.new(
		state.chassis.AssemblyLinearVelocity.X,
		0,
		state.chassis.AssemblyLinearVelocity.Z
	).Magnitude
	local angularSpeed = state.chassis.AssemblyAngularVelocity.Magnitude
	local mostlyStopped = planarSpeed <= AUTO_FLIP_MAX_LINEAR_SPEED and angularSpeed <= AUTO_FLIP_MAX_ANGULAR_SPEED
	local upsideDown = upY < -0.45

	if not upsideDown or not mostlyStopped then
		state.upsideDownTime = 0
		return false
	end

	state.upsideDownTime = (state.upsideDownTime or 0) + math.max(0, tonumber(dt) or 0)
	if state.upsideDownTime < AUTO_FLIP_TRIGGER_SECONDS then
		return false
	end

	state.upsideDownTime = 0
	state.autoFlipCooldownUntil = nowClock + AUTO_FLIP_COOLDOWN_SECONDS

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { state.model }
	params.IgnoreWater = true

	local origin = state.chassis.Position + Vector3.new(0, 8, 0)
	local result = workspace:Raycast(origin, Vector3.new(0, -40, 0), params)
	local surfacePosition = state.chassis.Position
	if result and result.Instance and result.Instance.CanCollide then
		surfacePosition = result.Position
	end

	local uprightCFrame = makeUprightSpawnCFrame(surfacePosition, state.chassis.CFrame.LookVector)
	local alignedCFrame = alignSpawnCFrameToSurface(state.model, uprightCFrame, surfacePosition)
	zeroForces(state)
	state.model:PivotTo(alignedCFrame)
	resetModelVelocities(state.model)
	state.bodyGyro.CFrame = CFrame.fromEulerAnglesYXZ(0, select(2, alignedCFrame:ToEulerAnglesYXZ()), 0)

	if CAR_HEIGHT_DIAGNOSTICS then
		warn(string.format("[CarService] %s auto-flipped upright after %.2fs upside down", state.model:GetFullName(), AUTO_FLIP_TRIGGER_SECONDS))
	end

	return true
end

logCarHeightDiagnostics = function(state, reason)
	if not state or not state.model or not state.model.Parent then
		return
	end

	local bboxCFrame, bboxSize = state.model:GetBoundingBox()
	local configHeight = getNumberValue(state.configurations, "Height", DEFAULT_HEIGHT)
	local chassisToGround = raycastGroundDistance(state.chassis.Position, state.model)
	local bodyCenterToGround = raycastGroundDistance(bboxCFrame.Position, state.model)
	local wheelDiag = getWheelSupportDiagnostics(state)
	local bodyBottomToGround = nil
	if bodyCenterToGround ~= nil then
		bodyBottomToGround = math.max(0, bodyCenterToGround - (bboxSize.Y / 2))
	end
	local nonWheelBelowWheels = false
	if wheelDiag.lowestWheelBottomY ~= nil and wheelDiag.lowestNonWheelBottomY ~= nil then
		nonWheelBelowWheels = wheelDiag.lowestNonWheelBottomY < (wheelDiag.lowestWheelBottomY - 0.05)
	end
	local hasNonRoadSupport = wheelDiag.supportedWheelCount > 0 and wheelDiag.lowestWheelSupport ~= "road"
	local wheelsFloating = wheelDiag.wheelCount > 0 and (
		wheelDiag.supportedWheelCount == 0
		or wheelDiag.lowestWheelToGround == nil
		or wheelDiag.lowestWheelToGround > 0.35
	)
	local settledReason = string.find(reason, "register+1s", 1, true) == 1

	state.model:SetAttribute("CarDiag_ConfigHeight", round2(configHeight))
	state.model:SetAttribute("CarDiag_ChassisToGround", round2(chassisToGround))
	state.model:SetAttribute("CarDiag_BodyBottomToGround", round2(bodyBottomToGround))
	state.model:SetAttribute("CarDiag_LowestWheelToGround", round2(wheelDiag.lowestWheelToGround))
	state.model:SetAttribute("CarDiag_LowestWheelSupport", wheelDiag.lowestWheelSupport)
	state.model:SetAttribute("CarDiag_SupportedWheelCount", wheelDiag.supportedWheelCount)
	state.model:SetAttribute("CarDiag_LowestNonWheelPart", wheelDiag.lowestNonWheelPartName)
	state.model:SetAttribute("CarDiag_NonWheelBelowWheels", nonWheelBelowWheels)
	state.model:SetAttribute("CarDiag_WheelsFloating", wheelsFloating)

	if CAR_HEIGHT_DIAGNOSTICS then
		warn(string.format(
			"[CarServiceDiag] reason=%s model=%s configHeight=%s chassisToGround=%s bodyBottomToGround=%s wheelToGround=%s wheelSupport=%s supportedWheels=%d/%d nonWheelBelowWheels=%s lowestNonWheel=%s floating=%s",
			reason,
			state.model:GetFullName(),
			formatDiag(configHeight),
			formatDiag(chassisToGround),
			formatDiag(bodyBottomToGround),
			formatDiag(wheelDiag.lowestWheelToGround),
			wheelDiag.lowestWheelSupport,
			wheelDiag.supportedWheelCount,
			wheelDiag.wheelCount,
			tostring(nonWheelBelowWheels),
			wheelDiag.lowestNonWheelPartName,
			tostring(wheelsFloating)
		))
	end

	if settledReason and bodyBottomToGround ~= nil and bodyBottomToGround > CAR_HEIGHT_ALERT_THRESHOLD then
		warn(string.format(
			"[CarService] %s has high body clearance at spawn (%.2f > %.2f). Check Chassis placement or Configurations.Height.",
			state.model:GetFullName(),
			bodyBottomToGround,
			CAR_HEIGHT_ALERT_THRESHOLD
		))
	end

	if settledReason and (wheelsFloating or nonWheelBelowWheels or hasNonRoadSupport) then
		warn(string.format(
			"[CarService] %s wheel support invalid after settle: floating=%s supportedWheels=%d/%d wheelToGround=%s wheelSupport=%s nonWheelBelowWheels=%s lowestNonWheel=%s",
			state.model:GetFullName(),
			tostring(wheelsFloating),
			wheelDiag.supportedWheelCount,
			wheelDiag.wheelCount,
			formatDiag(wheelDiag.lowestWheelToGround),
			wheelDiag.lowestWheelSupport,
			tostring(nonWheelBelowWheels),
			wheelDiag.lowestNonWheelPartName
		))

		local invalidReason = hasNonRoadSupport and ("support=" .. tostring(wheelDiag.lowestWheelSupport)) or "floating"
		if nonWheelBelowWheels then
			invalidReason = invalidReason .. ",nonWheelBelow"
		end
		tryCorrectOwnedCarSpawn(state, reason, invalidReason)
	end
end

local function ensureBodyPosition(chassis)
	local mover = chassis:FindFirstChild("BodyPosition")
	if mover and mover:IsA("BodyPosition") then
		return mover
	end
	mover = Instance.new("BodyPosition")
	mover.Name = "BodyPosition"
	mover.MaxForce = Vector3.zero
	mover.P = DEFAULT_SUSPENSION_P
	mover.D = DEFAULT_SUSPENSION_D
	mover.Parent = chassis
	return mover
end

local function ensureBodyGyro(chassis)
	local mover = chassis:FindFirstChild("BodyGyro")
	if mover and mover:IsA("BodyGyro") then
		return mover
	end
	mover = Instance.new("BodyGyro")
	mover.Name = "BodyGyro"
	mover.MaxTorque = Vector3.zero
	mover.P = DEFAULT_GYRO_P
	mover.D = DEFAULT_GYRO_D
	mover.Parent = chassis
	return mover
end

local function configureMoverTuning(state)
	state.bodyPosition.P = math.max(0, getNumberValue(state.configurations, "SuspensionP", DEFAULT_SUSPENSION_P))
	state.bodyPosition.D = math.max(0, getNumberValue(state.configurations, "SuspensionD", DEFAULT_SUSPENSION_D))
	state.bodyGyro.P = math.max(0, getNumberValue(state.configurations, "GyroP", DEFAULT_GYRO_P))
	state.bodyGyro.D = math.max(0, getNumberValue(state.configurations, "GyroD", DEFAULT_GYRO_D))
end

local function findLocalControllerSource(model)
	local scriptObject = model:FindFirstChild("LocalCarScript", true)
	if scriptObject and scriptObject:IsA("LocalScript") then
		return scriptObject
	end
	if ENABLE_LEGACY_LOCAL_CAR_SCRIPT and sharedLocalCarController:IsA("LocalScript") then
		return sharedLocalCarController
	end
	return nil
end

local function raycast(state, startPosition, startDirection)
	local maxDistance = startDirection.Magnitude
	if maxDistance <= 0 then
		return nil, startPosition, Vector3.new(0, 1, 0)
	end

	local direction = startDirection.Unit
	local distance = 0
	local lastPosition = startPosition
	local ignored = { state.model }
	local hitInstance = nil
	local hitPosition = startPosition + startDirection
	local hitNormal = Vector3.new(0, 1, 0)

	repeat
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = ignored
		params.IgnoreWater = true

		local result = workspace:Raycast(lastPosition, direction * (maxDistance - distance), params)
		if not result then
			hitInstance = nil
			hitPosition = startPosition + startDirection
			hitNormal = Vector3.new(0, 1, 0)
			break
		end

		hitInstance = result.Instance
		hitPosition = result.Position
		hitNormal = result.Normal
		distance = (startPosition - hitPosition).Magnitude
		lastPosition = hitPosition

		if hitInstance and not hitInstance.CanCollide then
			table.insert(ignored, hitInstance)
		end
	until distance >= maxDistance - 0.1 or (hitInstance and hitInstance.CanCollide)

	return hitInstance, hitPosition, hitNormal
end

local function destroyControllerClone(state)
	if state.controllerClone then
		state.controllerClone:Destroy()
		state.controllerClone = nil
	end
	state.controllerPlayer = nil
end

local function getThrusters(model)
	local thrusters = {}
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant.Name == "Thruster" then
			table.insert(thrusters, descendant)
		end
	end
	return thrusters
end

isWheelWeld = function(instance)
	return instance and (instance:IsA("Weld") or instance:IsA("Motor6D"))
end

local function hasFrontSteeringVisualThrusters(chassis, thrusters)
	for _, thruster in ipairs(thrusters) do
		if thruster and thruster.Parent then
			local wheelWeld = thruster:FindFirstChild("WheelWeld")
			if isWheelWeld(wheelWeld) and wheelWeld.Part1 then
				local offset = chassis.CFrame:Inverse() * thruster.CFrame
				if offset.Z < 0 then
					return true
				end
			end
		end
	end
	return false
end

local function updateThruster(state, thruster)
	if not thruster.Parent then
		return
	end

	local height = math.max(MIN_EFFECTIVE_HEIGHT, getNumberValue(state.configurations, "Height", DEFAULT_HEIGHT))
	local hit, position = raycast(
		state,
		thruster.Position,
		thruster.CFrame:VectorToWorldSpace(Vector3.new(0, -1, 0)) * height
	)
	local thrusterHeight = (position - thruster.Position).Magnitude
	local wheelWeld = thruster:FindFirstChild("WheelWeld")
	if not isWheelWeld(wheelWeld) or not wheelWeld.Part1 then
		return
	end

	wheelWeld.C0 = CFrame.new(
		0,
		-math.min(thrusterHeight, height * 0.8) + (wheelWeld.Part1.Size.Y / 2),
		0
	)

	local offset = state.chassis.CFrame:Inverse() * thruster.CFrame
	local speed = state.chassis.CFrame:VectorToObjectSpace(state.chassis.AssemblyLinearVelocity)
	if offset.Z < 0 then
		local steerInput = math.clamp(tonumber(state.steerInput) or 0, -1, 1)
		wheelWeld.C0 *= CFrame.Angles(0, steerInput * DEFAULT_STEERING_WHEEL_ANGLE, 0)
	end

	local emitter = wheelWeld.Part1:FindFirstChildOfClass("ParticleEmitter")
	if emitter then
		emitter.Enabled = hit ~= nil and thruster.AssemblyLinearVelocity.Magnitude >= STEERING_PARTICLE_MIN_SPEED
	end
end

local function updateSuspension(state, occupied)
	local height = math.max(MIN_EFFECTIVE_HEIGHT, getNumberValue(state.configurations, "Height", DEFAULT_HEIGHT))
	local _, yaw, _ = state.chassis.CFrame:ToEulerAnglesYXZ()
	local uprightTorque = math.max(state.mass * 1.1, 8000)
	local hit, position, normal = raycast(
		state,
		state.chassis.Position,
		Vector3.new(0, -height, 0)
	)
	if hit and hit.CanCollide then
		local targetY = position.Y + math.max(0.5, height - 0.5)
		local occupiedLiftForce = math.max(state.mass * 1.35, 4000)
		local idleLiftForce = math.max(state.mass * 2.2, 6000)
		if occupied then
			state.bodyPosition.MaxForce = Vector3.new(0, occupiedLiftForce, 0)
			state.bodyPosition.Position = Vector3.new(
				state.chassis.Position.X,
				targetY,
				state.chassis.Position.Z
			)
			-- Keep X/Z torque so the car self-rights roll/pitch; Y stays zero so steering is free
			state.bodyGyro.MaxTorque = Vector3.new(uprightTorque, 0, uprightTorque)
			-- Target: preserve current yaw but zero out roll and pitch
			state.bodyGyro.CFrame = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
		else
			local lateralForce = math.max(state.mass / 12, 2000)
			state.bodyPosition.MaxForce = Vector3.new(lateralForce, idleLiftForce, lateralForce)
			state.bodyPosition.Position = Vector3.new(
				state.chassis.Position.X,
				targetY,
				state.chassis.Position.Z
			)
			state.bodyGyro.MaxTorque = Vector3.new(uprightTorque, 0, uprightTorque)
			state.bodyGyro.CFrame = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
		end
	else
		state.bodyPosition.MaxForce = Vector3.zero
		state.bodyGyro.MaxTorque = Vector3.new(uprightTorque * 0.75, 0, uprightTorque * 0.75)
		state.bodyGyro.CFrame = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
	end
end

local getSeatInput

local function updateEngineSound(state)
	local sounds = state.engineSounds
	if not sounds then
		return
	end
	local idleSound = sounds.idle or state.engineSound
	local accelSound = sounds.accelerate
	local decelSound = sounds.decelerate
	if not idleSound and not accelSound then
		return
	end

	local throttle = select(1, getSeatInput(state.driveSeat))
	local speed = math.max(1, getNumberValue(state.configurations, "Speed", DEFAULT_SPEED))
	local ratio = state.driveSeat.AssemblyLinearVelocity.Magnitude / speed
	local throttleMagnitude = math.abs(throttle)
	local accelerateActive = throttleMagnitude > 0.08 or ratio > 0.35

	if idleSound then
		idleSound.PlaybackSpeed = 0.92 + math.clamp(ratio, 0, 1.4) * 0.18
		idleSound.Volume = 0.3 + math.clamp(ratio, 0, 1) * 0.15
	end
	if accelSound then
		accelSound.PlaybackSpeed = 0.95 + math.clamp(ratio, 0, 1.5) * 0.45
		accelSound.Volume = 0.15 + math.clamp(ratio, 0, 1) * 0.55
	end

	if accelerateActive then
		if idleSound and idleSound.IsPlaying then
			idleSound:Stop()
		end
		if accelSound and not accelSound.IsPlaying then
			accelSound.TimePosition = 0
			accelSound:Play()
		end
		state.engineSoundState = "accelerate"
	elseif idleSound then
		if accelSound and accelSound.IsPlaying then
			accelSound:Stop()
		end
		if decelSound and state.engineSoundState == "accelerate" and ratio > 0.05 then
			decelSound.TimePosition = 0
			decelSound:Play()
		end
		if not idleSound.IsPlaying then
			idleSound:Play()
		end
		state.engineSoundState = "idle"
	end

	state.lastThrottleMagnitude = throttleMagnitude
	state.lastSpeedRatio = ratio
end

local function createRuntimeEngineSound(actionPath, parent, name, overrides)
	local sound = SoundManager.cloneSound(actionPath, parent, overrides)
	if sound then
		sound.Name = name
	end
	return sound
end

local function stopEngineSounds(state)
	local sounds = state.engineSounds
	if not sounds then
		return
	end
	for _, sound in pairs(sounds) do
		if sound and sound.IsPlaying then
			sound:Stop()
		end
	end
	state.engineSoundState = "stopped"
	state.lastThrottleMagnitude = 0
	state.lastSpeedRatio = 0
end

getSeatInput = function(seat)
	local throttle = 0
	local steer = 0
	if seat:IsA("VehicleSeat") then
		throttle = seat.ThrottleFloat
		steer = -seat.SteerFloat
	else
		throttle = seat.Throttle
		steer = -seat.Steer
	end
	return math.clamp(throttle, -1, 1), math.clamp(steer, -1, 1)
end

local function applyFallbackDrive(state, dt)

	if state.localControllerSource then
		return
	end

	local throttle, steer = getSeatInput(state.driveSeat)
	local topSpeed = math.max(1, getNumberValue(state.configurations, "Speed", DEFAULT_SPEED))
	local turnSpeed = math.max(0, getNumberValue(state.configurations, "TurnSpeed", DEFAULT_TURN_SPEED))
	local accelRate = math.max(0, getNumberValue(state.configurations, "Acceleration", DEFAULT_ACCEL))
	local brakeRate = math.max(0, getNumberValue(state.configurations, "Braking", DEFAULT_BRAKE))
	local steerResponse = math.max(0, getNumberValue(state.configurations, "SteerResponse", DEFAULT_STEER_RESPONSE))
	local slipDamping = math.max(0, getNumberValue(state.configurations, "SlipDamping", DEFAULT_SLIP_DAMPING))
	local step = math.max(1 / 240, tonumber(dt) or (1 / 60))
	local driveDirection = throttle < -0.05 and -1 or 1
	state.steerInput = math.clamp(steer, -1, 1)

	-- Calculate forward direction and right direction
	local cf = state.chassis.CFrame
	local forward = cf.LookVector
	local right = cf.RightVector

	-- Compute steering angle (A/D turns wheels, not rotate in place)
	local steerAngle = steer * 0.45 * driveDirection -- invert while reversing
	local steerDir = (forward * math.cos(steerAngle) + right * math.sin(steerAngle)).Unit

	-- Throttle moves car forward/back, steering curves the direction
	local targetPlanar = steerDir * (throttle * topSpeed)
	local currentLinear = state.chassis.AssemblyLinearVelocity
	local planarVel = Vector3.new(currentLinear.X, 0, currentLinear.Z)
	local response = throttle == 0 and brakeRate or accelRate
	local alpha = math.clamp(response * step, 0, 1)
	local slipFactor = math.clamp(1 - (slipDamping * step), 0.15, 1)
	local newPlanar = planarVel:Lerp(targetPlanar, alpha) * slipFactor
	state.chassis.AssemblyLinearVelocity = Vector3.new(newPlanar.X, currentLinear.Y, newPlanar.Z)

	-- Yaw is only affected by steering while moving
	local currentAngular = state.chassis.AssemblyAngularVelocity
	local angDamp = math.clamp(1 - (6 * step), 0.2, 1)
	local maxRollRate = math.max(1, getNumberValue(state.configurations, "MaxRollRate", 8))
	local maxPitchRate = math.max(1, getNumberValue(state.configurations, "MaxPitchRate", 8))
	local dampedX = math.clamp(currentAngular.X * angDamp, -maxPitchRate, maxPitchRate)
	local dampedZ = math.clamp(currentAngular.Z * angDamp, -maxRollRate, maxRollRate)
	local yawRate = currentAngular.Y * angDamp
	if not state.hasFrontSteeringVisuals and math.abs(throttle) > 0.05 then
		local targetYawRate = steer * turnSpeed * math.abs(throttle) * driveDirection
		local yawAlpha = math.clamp(steerResponse * step, 0, 1)
		yawRate = yawRate + ((targetYawRate - yawRate) * yawAlpha)
	end
	state.chassis.AssemblyAngularVelocity = Vector3.new(dampedX, yawRate, dampedZ)
end

local function handleOccupantChanged(state)
	destroyControllerClone(state)

	local occupant = state.driveSeat.Occupant
	if occupant then
		local ownerUserId = state.model:GetAttribute(OWNED_OWNER_USER_ID_ATTR)
		local ownedVehicleId = state.model:GetAttribute(OWNED_VEHICLE_ID_ATTR)
		local enforceOwnerLock = typeof(ownedVehicleId) == "string" and ownedVehicleId ~= ""
		if enforceOwnerLock and typeof(ownerUserId) == "number" and ownerUserId > 0 then
			local ownerPlayer = Players:GetPlayerFromCharacter(occupant.Parent)
			if ownerPlayer and ownerPlayer.UserId ~= ownerUserId then
				task.defer(function()
					if occupant.Parent then
						occupant.Sit = false
					end
				end)
				sendNotice(ownerPlayer, "You are not the owner of this vehicle")
				return
			end
		end

		if state.engineSound then
			state.engineSound.PlaybackSpeed = 1
		end
		if state.engineSounds then
			stopEngineSounds(state)
			if state.engineSounds.start then
				state.engineSounds.start.TimePosition = 0
				state.engineSounds.start:Play()
			end
			if state.engineSounds.idle then
				state.engineSounds.idle:Play()
				state.engineSoundState = "idle"
			end
		elseif state.engineSound then
			state.engineSound:Play()
		end

		local player = Players:GetPlayerFromCharacter(occupant.Parent)
		if player then
			local source = state.localControllerSource or findLocalControllerSource(state.model)
			state.localControllerSource = source

			pcall(function()
				state.chassis:SetNetworkOwner(player)
			end)

			if source and player:FindFirstChildOfClass("PlayerGui") then
				local controllerClone = source:Clone()
				controllerClone.Parent = player.PlayerGui
				local carValue = controllerClone:FindFirstChild("Car")
				if not (carValue and carValue:IsA("ObjectValue")) then
					if carValue then
						carValue:Destroy()
					end
					carValue = Instance.new("ObjectValue")
					carValue.Name = "Car"
					carValue.Parent = controllerClone
				end
				carValue.Value = state.model
				controllerClone.Disabled = false
				state.controllerClone = controllerClone
				state.controllerPlayer = player
			elseif not state.warnedMissingLocalScript then
				state.warnedMissingLocalScript = true
			end
		end
	else
		pcall(function()
			state.chassis:SetNetworkOwner(nil)
		end)
		stopEngineSounds(state)
		if state.engineSound then
			state.engineSound:Stop()
		end
	end
end

local function updateCar(state, dt)
	if not state.model.Parent then
		return false
	end

	if state.driveSeat.Occupant then
		local _, steer = getSeatInput(state.driveSeat)
		state.steerInput = math.clamp(steer, -1, 1)
	else
		state.steerInput = 0
	end

	tryAutoFlipCar(state, dt)

	for _, thruster in ipairs(state.thrusters) do
		updateThruster(state, thruster)
	end

	if state.driveSeat.Occupant then
		updateEngineSound(state)
		updateSuspension(state, true)
		applyFallbackDrive(state, dt)
	else
		updateSuspension(state, false)
	end

	return true
end

local function teardownCar(model)
	local state = cars[model]
	if not state then
		return
	end
	if state.occupantConnection then
		state.occupantConnection:Disconnect()
		state.occupantConnection = nil
	end
	destroyControllerClone(state)
	stopEngineSounds(state)
	if state.engineSound then
		state.engineSound:Stop()
	end
	zeroForces(state)
	cars[model] = nil
end

registerCar = function(instance)
	if not instance:IsA("Model") or cars[instance] then
		return
	end
	if not instance:IsDescendantOf(workspace) then
		return
	end

	ensureCarRuntimeSetup(instance)

	local configurations = instance:FindFirstChild("Configurations", true)
	local chassis = instance:FindFirstChild("Chassis", true)
	local driveSeat = instance:FindFirstChild("DriveSeat", true)
	if not configurations or not chassis or not driveSeat then
		warn(string.format("[CarService] %s is tagged as a car but is missing Configurations, Chassis, or DriveSeat", instance:GetFullName()))
		return
	end
	if not chassis:IsA("BasePart") then
		warn(string.format("[CarService] %s chassis is not a BasePart", instance:GetFullName()))
		return
	end
	if not (driveSeat:IsA("VehicleSeat") or driveSeat:IsA("Seat")) then
		warn(string.format("[CarService] %s DriveSeat is not a seat", instance:GetFullName()))
		return
	end

	local engineBlock = instance:FindFirstChild("EngineBlock", true)
	local engineSoundParent = engineBlock and engineBlock:IsA("BasePart") and engineBlock or chassis
	local runningSound = engineBlock and engineBlock:FindFirstChild("Running")
	if runningSound and not runningSound:IsA("Sound") then
		runningSound = nil
	end
	local engineSounds = {
		start = createRuntimeEngineSound("vehicles.engineStart", engineSoundParent, "RuntimeEngineStart", {
			Looped = false,
			Volume = runningSound and runningSound.Volume or 0.75,
		}),
		idle = createRuntimeEngineSound("vehicles.engineIdle", engineSoundParent, "RuntimeEngineIdle", {
			Looped = true,
			Volume = runningSound and runningSound.Volume or 0.45,
		}),
		accelerate = createRuntimeEngineSound("vehicles.engineAccelerate", engineSoundParent, "RuntimeEngineAccelerate", {
			Looped = true,
			Volume = runningSound and math.max(0.2, runningSound.Volume) or 0.55,
		}),
		decelerate = createRuntimeEngineSound("vehicles.engineDecelerate", engineSoundParent, "RuntimeEngineDecelerate", {
			Looped = false,
			Volume = runningSound and runningSound.Volume or 0.45,
		}),
	}

	local state = {
		model = instance,
		configurations = configurations,
		chassis = chassis,
		driveSeat = driveSeat,
		bodyPosition = ensureBodyPosition(chassis),
		bodyGyro = ensureBodyGyro(chassis),
		engineSound = engineSounds.idle or runningSound,
		engineSounds = engineSounds,
		thrusters = getThrusters(instance),
		wheelParts = getExplicitWheelParts(instance),
		mass = computeCarMass(instance),
		localControllerSource = findLocalControllerSource(instance),
		spawnCorrectionAttempts = 0,
		upsideDownTime = 0,
		autoFlipCooldownUntil = 0,
		warnedMissingLocalScript = false,
	}
	state.hasFrontSteeringVisuals = hasFrontSteeringVisualThrusters(chassis, state.thrusters)
	configureMoverTuning(state)
	state.occupantConnection = driveSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
		handleOccupantChanged(state)
	end)

	cars[instance] = state
	handleOccupantChanged(state)
	logCarHeightDiagnostics(state, "register")
	task.delay(1, function()
		if cars[instance] == state then
			logCarHeightDiagnostics(state, "register+1s")
		end
	end)
end

local function ensureSteppedConnection()
	if steppedConnection then
		return
	end
	steppedConnection = RunService.Stepped:Connect(function(_, dt)
		local stale = {}
		for model, state in pairs(cars) do
			if not updateCar(state, dt) then
				table.insert(stale, model)
			end
		end
		for _, model in ipairs(stale) do
			teardownCar(model)
		end
	end)
end

function CarService.Init()
	createDealershipRemotes()

	task.spawn(function()
		while true do
			task.wait(OWNED_AUTOSAVE_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				if ownedDirtyByUserId[player.UserId] then
					saveOwnedData(player)
				end
			end
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		loadOwnedData(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		saveOwnedData(player)
		destroyActiveOwnedVehicle(player)
		revokeDealershipAccess(player)
		ownedByUserId[player.UserId] = nil
		ownedDirtyByUserId[player.UserId] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		loadOwnedData(player)
	end

	game:BindToClose(function()
		for _, player in ipairs(Players:GetPlayers()) do
			saveOwnedData(player)
		end
	end)

	for _, instance in ipairs(CollectionService:GetTagged(CAR_TAG)) do
		registerCar(instance)
	end

	CollectionService:GetInstanceAddedSignal(CAR_TAG):Connect(registerCar)
	CollectionService:GetInstanceRemovedSignal(CAR_TAG):Connect(function(instance)
		if instance:IsA("Model") then
			teardownCar(instance)
		end
	end)

	ensureDealershipPrompts()
	ensureSteppedConnection()
end

function CarService.GetOwnedVehiclesSnapshot(player)
	if not player then
		return {}
	end
	local data = getOwnedData(player)
	local snapshot = {}
	for _, vehicleId in ipairs(data.order) do
		local record = data.vehicles[vehicleId]
		if record then
			table.insert(snapshot, {
				vehicleId = record.vehicleId,
				displayName = record.displayName,
				templateName = record.templateName,
				tier = record.tier,
				price = record.price,
				purchasedAt = record.purchasedAt,
			})
		end
	end
	return snapshot
end

function CarService.CallOwnedVehicle(player, vehicleKey)
	if not player then
		return false, "Invalid player"
	end

	local data = getOwnedData(player)
	local record = nil
	if typeof(vehicleKey) == "string" and vehicleKey ~= "" then
		record = data.vehicles[vehicleKey]
		if not record then
			for _, orderedId in ipairs(data.order) do
				local candidate = data.vehicles[orderedId]
				if candidate and (candidate.templateName == vehicleKey or candidate.displayName == vehicleKey) then
					record = candidate
					break
				end
			end
		end
	end
	if not record then
		for _, orderedId in ipairs(data.order) do
			record = data.vehicles[orderedId]
			if record then
				break
			end
		end
	end

	if not record then
		return false, "No owned vehicles"
	end

	local ok, message = spawnOwnedVehicleFromRecord(player, record, nil)
	if ok then
		sendNotice(player, message)
	else
		sendNotice(player, message)
	end
	return ok, message
end

function CarService.SetInventoryChangedCallback(callback)
	if typeof(callback) == "function" then
		inventoryChangedCallback = callback
	else
		inventoryChangedCallback = nil
	end
end

function CarService.SetNoticeCallback(callback)
	if typeof(callback) == "function" then
		noticeCallback = callback
	else
		noticeCallback = nil
	end
end

return CarService