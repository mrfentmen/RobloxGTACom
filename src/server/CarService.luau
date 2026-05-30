local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoneyService = require(script.Parent.MoneyService)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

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
local SPAWN_GROUND_CLEARANCE = 1
local MIN_EFFECTIVE_HEIGHT = 2.1
local AUTO_FIX_TAGGED_CARS = true
local AUTO_FIX_CLEAR_OWNERSHIP_ATTRS_IN_STUDIO = true
local ENABLE_LEGACY_LOCAL_CAR_SCRIPT = false
local DEFAULT_STEERING_WHEEL_ANGLE = math.rad(28)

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
			return preferredSpawnPart.CFrame + Vector3.new(0, math.max(1, (extents.Y * 0.5) + SPAWN_GROUND_CLEARANCE), 0)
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

	if preferredSpawnPart then
		local preferredPos = getGroundPosition(preferredSpawnPart.Position, ignore, extents.Y)
		local preferredCFrame = CFrame.lookAt(preferredPos, preferredPos + forward)
		if isSpawnClear(preferredCFrame, extents, ignore) then
			return preferredCFrame
		end
	end

	for _, distance in ipairs({ 16, 22, 30 }) do
		local testPos = root.Position + (forward * distance)
		local grounded = getGroundPosition(testPos, ignore, extents.Y)
		local testCFrame = CFrame.lookAt(grounded, grounded + forward)
		if isSpawnClear(testCFrame, extents, ignore) then
			return testCFrame
		end
	end

	local roads = getTaggedRoadParts()
	table.sort(roads, function(a, b)
		return (a.Position - root.Position).Magnitude < (b.Position - root.Position).Magnitude
	end)
	for i = 1, math.min(#roads, 25) do
		local road = roads[i]
		if road and road:IsDescendantOf(workspace) then
			local roadPos = getGroundPosition(road.Position, ignore, extents.Y)
			local roadForward = Vector3.new(road.CFrame.LookVector.X, 0, road.CFrame.LookVector.Z)
			if roadForward.Magnitude < 0.01 then
				roadForward = forward
			else
				roadForward = roadForward.Unit
			end
			local roadCFrame = CFrame.lookAt(roadPos, roadPos + roadForward)
			if isSpawnClear(roadCFrame, extents, ignore) then
				return roadCFrame
			end
		end
	end

	for _, radius in ipairs({ 18, 24, 32, 40, 52 }) do
		for _ = 1, 8 do
			local theta = math.random() * math.pi * 2
			local offset = Vector3.new(math.cos(theta) * radius, 0, math.sin(theta) * radius)
			local pos = getGroundPosition(root.Position + offset, ignore, extents.Y)
			local cframe = CFrame.lookAt(pos, pos + forward)
			if isSpawnClear(cframe, extents, ignore) then
				return cframe
			end
		end
	end

	local fallback = getGroundPosition(root.Position + (forward * 20), ignore, extents.Y)
	return CFrame.lookAt(fallback, fallback + forward)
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
	return true, string.format("Spawned %s", record.displayName)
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
	openDealershipForPlayer(player, dealership)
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
		revokeDealershipAccess(player)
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

local function logCarHeightDiagnostics(state, reason)
	if not state or not state.model or not state.model.Parent then
		return
	end

	local bboxCFrame, bboxSize = state.model:GetBoundingBox()
	local configHeight = getNumberValue(state.configurations, "Height", DEFAULT_HEIGHT)
	local chassisToGround = raycastGroundDistance(state.chassis.Position, state.model)
	local bodyCenterToGround = raycastGroundDistance(bboxCFrame.Position, state.model)
	local bodyBottomToGround = nil
	if bodyCenterToGround ~= nil then
		bodyBottomToGround = math.max(0, bodyCenterToGround - (bboxSize.Y / 2))
	end

	state.model:SetAttribute("CarDiag_ConfigHeight", round2(configHeight))
	state.model:SetAttribute("CarDiag_ChassisToGround", round2(chassisToGround))
	state.model:SetAttribute("CarDiag_BodyBottomToGround", round2(bodyBottomToGround))

	if CAR_HEIGHT_DIAGNOSTICS then
		warn(string.format(
			"[CarServiceDiag] reason=%s model=%s configHeight=%s chassisToGround=%s bodyBottomToGround=%s",
			reason,
			state.model:GetFullName(),
			formatDiag(configHeight),
			formatDiag(chassisToGround),
			formatDiag(bodyBottomToGround)
		))
	end

	if reason == "register+1s" and bodyBottomToGround ~= nil and bodyBottomToGround > CAR_HEIGHT_ALERT_THRESHOLD then
		warn(string.format(
			"[CarService] %s has high body clearance at spawn (%.2f > %.2f). Check Chassis placement or Configurations.Height.",
			state.model:GetFullName(),
			bodyBottomToGround,
			CAR_HEIGHT_ALERT_THRESHOLD
		))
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
	if not ENABLE_LEGACY_LOCAL_CAR_SCRIPT then
		return nil
	end
	local scriptObject = model:FindFirstChild("LocalCarScript", true)
	if scriptObject and scriptObject:IsA("LocalScript") then
		return scriptObject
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

local function isWheelWeld(instance)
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
	local hit, position, normal = raycast(
		state,
		state.chassis.Position,
		state.chassis.CFrame:VectorToWorldSpace(Vector3.new(0, -1, 0)) * height
	)
	if hit and hit.CanCollide then
		local targetPosition = (CFrame.new(position, position + normal) * CFrame.new(0, 0, -height + 0.5)).Position
		local occupiedLiftForce = math.max(state.mass * 1.35, 4000)
		local idleLiftForce = math.max(state.mass * 2.2, 6000)
		if occupied then
			state.bodyPosition.MaxForce = Vector3.new(0, occupiedLiftForce, 0)
			state.bodyPosition.Position = Vector3.new(
				state.chassis.Position.X,
				targetPosition.Y,
				state.chassis.Position.Z
			)
			-- Keep X/Z torque so the car self-rights roll/pitch; Y stays zero so steering is free
			local uprightTorque = math.max(state.mass * 1.1, 8000)
			state.bodyGyro.MaxTorque = Vector3.new(uprightTorque, 0, uprightTorque)
			-- Target: preserve current yaw but zero out roll and pitch
			local _, yaw, _ = state.chassis.CFrame:ToEulerAnglesYXZ()
			state.bodyGyro.CFrame = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
		else
			local lateralForce = math.max(state.mass / 12, 2000)
			state.bodyPosition.MaxForce = Vector3.new(lateralForce, idleLiftForce, lateralForce)
			state.bodyPosition.Position = targetPosition
			local stabilizerTorque = math.max(state.mass * 1.1, 8000)
			state.bodyGyro.MaxTorque = Vector3.new(stabilizerTorque, 0, stabilizerTorque)
			state.bodyGyro.CFrame = CFrame.new(position, position + normal) * CFrame.Angles(-math.pi / 2, 0, 0)
		end
	else
		zeroForces(state)
	end
end

local function updateEngineSound(state)
	if not state.engineSound then
		return
	end
	local speed = math.max(1, getNumberValue(state.configurations, "Speed", DEFAULT_SPEED))
	local ratio = state.driveSeat.AssemblyLinearVelocity.Magnitude / speed
	state.engineSound.Pitch = 1 + ratio / 4
end

local function getSeatInput(seat)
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
			state.engineSound.Pitch = 1
			state.engineSound:Play()
		end

		local player = Players:GetPlayerFromCharacter(occupant.Parent)
		if player then
			local source = state.localControllerSource or findLocalControllerSource(state.model)
			state.localControllerSource = source

			pcall(function()
				if source then
					state.chassis:SetNetworkOwner(player)
				else
					state.chassis:SetNetworkOwner(nil)
				end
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
		if state.engineSound then
			state.engineSound:Stop()
		end
	end
end

local function updateCar(state, dt)
	if not state.model.Parent then
		return false
	end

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
	local runningSound = engineBlock and engineBlock:FindFirstChild("Running")
	if runningSound and not runningSound:IsA("Sound") then
		runningSound = nil
	end

	local state = {
		model = instance,
		configurations = configurations,
		chassis = chassis,
		driveSeat = driveSeat,
		bodyPosition = ensureBodyPosition(chassis),
		bodyGyro = ensureBodyGyro(chassis),
		engineSound = runningSound,
		thrusters = getThrusters(instance),
		mass = computeCarMass(instance),
		localControllerSource = findLocalControllerSource(instance),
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