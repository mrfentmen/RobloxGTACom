local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)
local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)
local SoundManager = require(ReplicatedStorage.Shared.SoundManager)

local localPlayer = Players.LocalPlayer

local UPDATE_INTERVAL = 0.4
local WATER_CHECK_DEPTH = 18
local WATER_MARGIN = 12
local TAG_ZONE_MARGIN = 10
local STORE_FALLBACK_MARGIN = 24
local HOME_DOOR_MARGIN = 18
local INTERACTION_SILENCE_MARGIN = 14
local LOOP_FADE_SPEED = 3.5
local DEFAULT_AMBIENT_VOLUME = 0.7
local STORE_AMBIENT_VOLUME = 0.1

local AMBIENT_ZONE_DEFS = {
	{ tag = "AmbientZoneStoreInterior", action = "stores.ambient", margin = TAG_ZONE_MARGIN },
	{ tag = "AmbientZoneStorefront", action = "ambience.storefront", margin = TAG_ZONE_MARGIN },
	{ tag = "AmbientZoneHarbor", action = "ambience.harbor", margin = TAG_ZONE_MARGIN },
	{ tag = "AmbientZoneBeach", action = "ambience.beach", margin = TAG_ZONE_MARGIN },
	{ tag = "AmbientZoneLake", action = "ambience.lake", margin = TAG_ZONE_MARGIN },
	{ tag = "AmbientZoneCity", action = "ambience.city", margin = TAG_ZONE_MARGIN },
}

local STORE_FALLBACK_TAGS = {
	"Store",
	"WeaponVendor",
	"PawnShop",
	"shop",
}

local SILENT_INTERACTION_TAGS = {
	BurglaryConfig.Tags.Safe,
	BurglaryConfig.Tags.TestSafe,
	"RepairTable",
}

local MARKET_HOME_TAG = BurglaryConfig.Tags.MarketHome

local activeZone = nil
local activeSound = nil
local targetVolume = 0
local elapsedSinceUpdate = 0
local activeTrackName = nil
local activeSoundToken = 0
local fadingSounds = {}
local homeDoorCandidates = {}

local function isStoreZone(zonePath)
	return zonePath == "stores.ambient" or zonePath == "ambience.storefront"
end

local function getTargetVolumeForZone(zonePath)
	if isStoreZone(zonePath) then
		return STORE_AMBIENT_VOLUME
	end
	return DEFAULT_AMBIENT_VOLUME
end

local function queueSoundFadeOut(sound)
	if not (sound and sound.Parent) then
		return
	end
	for _, entry in ipairs(fadingSounds) do
		if entry.sound == sound then
			return
		end
	end
	table.insert(fadingSounds, {
		sound = sound,
	})
end

local function clearFadingSounds()
	for _, entry in ipairs(fadingSounds) do
		local sound = entry.sound
		if sound then
			sound:Stop()
			sound:Destroy()
		end
	end
	table.clear(fadingSounds)
end

local function getCharacterRoot()
	local character = localPlayer.Character
	if not character then
		return nil
	end
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		return rootPart
	end
	return nil
end

local function getCharacterHumanoid()
	local character = localPlayer.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		return humanoid
	end
	return nil
end

local function pointBoxDistance(position, part)
	local localPosition = part.CFrame:PointToObjectSpace(position)
	local halfSize = part.Size * 0.5
	local dx = math.max(math.abs(localPosition.X) - halfSize.X, 0)
	local dy = math.max(math.abs(localPosition.Y) - halfSize.Y, 0)
	local dz = math.max(math.abs(localPosition.Z) - halfSize.Z, 0)
	return Vector3.new(dx, dy, dz).Magnitude
end

local function isNearFishingWater(position)
	for _, instance in ipairs(CollectionService:GetTagged(FishingConfig.Tags.Area)) do
		if instance:IsA("BasePart") then
			if pointBoxDistance(position, instance) <= WATER_MARGIN then
				return true
			end
		elseif instance:IsA("Model") then
			local pivot = instance:GetPivot().Position
			if (pivot - position).Magnitude <= WATER_MARGIN then
				return true
			end
		end
	end
	return false
end

local function getFishingAmbienceAction(instance)
	local areaType = FishingConfig.normalizeAreaType(instance:GetAttribute("FishingAreaType"))
	if areaType == "high" then
		return "ambience.ocean"
	end
	return "ambience.lake"
end

local function distanceToInstance(position, instance)
	if instance:IsA("BasePart") then
		return pointBoxDistance(position, instance)
	end
	if instance:IsA("Model") then
		local pivot = instance:GetPivot().Position
		return (pivot - position).Magnitude
	end
	return math.huge
end

local function resolveFishingZone(position)
	for _, instance in ipairs(CollectionService:GetTagged(FishingConfig.Tags.Area)) do
		if distanceToInstance(position, instance) <= WATER_MARGIN then
			return getFishingAmbienceAction(instance)
		end
	end
	return nil
end

local function hasTaggedZone(tagName, position, margin)
	for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
		if distanceToInstance(position, instance) <= margin then
			return true
		end
	end
	return false
end

local function isInsideTaggedAncestor(instance, tagName)
	local current = instance
	while current do
		if CollectionService:HasTag(current, tagName) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function isInsideHomeDoorMarker(instance)
	local current = instance
	while current do
		if current:GetAttribute("IsHomeDoorModel") == true
			or current:GetAttribute("IsHomeDoor") == true
			or current:GetAttribute("IsBurglaryDoor") == true
			or CollectionService:HasTag(current, BurglaryConfig.Tags.Door)
			or CollectionService:HasTag(current, BurglaryConfig.Tags.TestDoor) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function isHomeDoorCandidateInstance(instance)
	return instance:GetAttribute("IsHomeDoorModel") == true
		or instance:GetAttribute("IsHomeDoor") == true
		or instance:GetAttribute("IsBurglaryDoor") == true
		or CollectionService:HasTag(instance, BurglaryConfig.Tags.Door)
		or CollectionService:HasTag(instance, BurglaryConfig.Tags.TestDoor)
end

local function trackHomeDoorCandidate(instance)
	if isHomeDoorCandidateInstance(instance) then
		homeDoorCandidates[instance] = true
	end
end

local function modelDoorDistance(position, model)
	local bestDistance = math.huge
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			bestDistance = math.min(bestDistance, pointBoxDistance(position, descendant))
		end
	end
	if bestDistance < math.huge then
		return bestDistance
	end
	return (model:GetPivot().Position - position).Magnitude
end

local function isNearHomeDoor(position)
	for _, instance in ipairs(CollectionService:GetTagged(BurglaryConfig.Tags.Door)) do
		if distanceToInstance(position, instance) <= HOME_DOOR_MARGIN then
			return true
		end
	end

	for instance in pairs(homeDoorCandidates) do
		if not instance.Parent then
			homeDoorCandidates[instance] = nil
		elseif instance:IsA("BasePart") then
			if pointBoxDistance(position, instance) <= HOME_DOOR_MARGIN then
				return true
			end
		elseif instance:IsA("Model") then
			if modelDoorDistance(position, instance) <= HOME_DOOR_MARGIN then
				return true
			end
		end
	end

	return false
end

local function isNearSilentInteraction(position)
	for _, tagName in ipairs(SILENT_INTERACTION_TAGS) do
		for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
			if distanceToInstance(position, instance) <= INTERACTION_SILENCE_MARGIN then
				return true
			end
		end
	end

	return false
end

local function resolveTaggedZone(position)
	local nearHomeDoor = isNearHomeDoor(position)
	local nearSilentInteraction = isNearSilentInteraction(position)

	for _, zoneDef in ipairs(AMBIENT_ZONE_DEFS) do
		if (nearHomeDoor or nearSilentInteraction) and isStoreZone(zoneDef.action) then
			continue
		end
		if hasTaggedZone(zoneDef.tag, position, zoneDef.margin) then
			return zoneDef.action
		end
	end

	if nearHomeDoor or nearSilentInteraction then
		return nil
	end

	for _, tagName in ipairs(STORE_FALLBACK_TAGS) do
		for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
			if not isInsideTaggedAncestor(instance, MARKET_HOME_TAG)
				and not isInsideHomeDoorMarker(instance)
				and distanceToInstance(position, instance) <= STORE_FALLBACK_MARGIN then
				return "stores.ambient"
			end
		end
	end

	return nil
end

local function isOverTerrainWater(position)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Blacklist
	local character = localPlayer.Character
	params.FilterDescendantsInstances = character and { character } or {}
	params.IgnoreWater = false

	local raycastResult = Workspace:Raycast(position + Vector3.new(0, 4, 0), Vector3.new(0, -WATER_CHECK_DEPTH, 0), params)
	if raycastResult and raycastResult.Material == Enum.Material.Water then
		return true
	end

	local humanoid = getCharacterHumanoid()
	if humanoid and humanoid.FloorMaterial == Enum.Material.Water then
		return true
	end

	return false
end

local function resolveZone(position)
	local taggedZone = resolveTaggedZone(position)
	if taggedZone then
		return taggedZone
	end
	local fishingZone = resolveFishingZone(position)
	if fishingZone then
		return fishingZone
	end
	if isOverTerrainWater(position) then
		return "ambience.lake"
	end
	return "ambience.city"
end

local function stopActiveSound()
	activeSoundToken += 1
	if activeSound then
		queueSoundFadeOut(activeSound)
		activeSound = nil
	end
	activeZone = nil
	activeTrackName = nil
	targetVolume = 0
end

local function chooseNextTrackName(zonePath)
	local soundNames = SoundManager.getSoundNames(zonePath)
	if not soundNames or #soundNames == 0 then
		return nil
	end
	if #soundNames == 1 then
		return soundNames[1]
	end

	local candidates = {}
	for _, soundName in ipairs(soundNames) do
		if soundName ~= activeTrackName then
			table.insert(candidates, soundName)
		end
	end
	if #candidates == 0 then
		candidates = soundNames
	end
	return candidates[math.random(1, #candidates)]
end

local function createAmbientSoundFromName(soundName)
	if typeof(soundName) ~= "string" or soundName == "" then
		return nil
	end
	local template = SoundService:FindFirstChild(soundName)
	if not (template and template:IsA("Sound")) then
		return nil
	end
	local sound = template:Clone()
	sound.Parent = SoundService
	return sound
	end

local function startNextStoreTrack(zonePath, token)
	if activeZone ~= zonePath or token ~= activeSoundToken then
		return
	end

	if activeSound then
		queueSoundFadeOut(activeSound)
		activeSound = nil
	end

	local nextTrackName = chooseNextTrackName(zonePath)
	if not nextTrackName then
		activeZone = nil
		activeTrackName = nil
		targetVolume = 0
		return
	end

	activeTrackName = nextTrackName
	activeSound = createAmbientSoundFromName(nextTrackName)
	if not activeSound then
		targetVolume = 0
		return
	end

	activeSound.Name = "RuntimeAmbientLoop"
	activeSound.Looped = false
	activeSound.Volume = 0
	targetVolume = getTargetVolumeForZone(zonePath)
	activeSound.Ended:Connect(function()
		startNextStoreTrack(zonePath, token)
	end)
	activeSound:Play()
end

local function ensureZoneLoop(zonePath)
	if activeZone == zonePath and activeSound and activeSound.Parent then
		return
	end

	if activeSound then
		queueSoundFadeOut(activeSound)
		activeSound = nil
	end

	activeZone = zonePath
	if not zonePath then
		activeTrackName = nil
		targetVolume = 0
		return
	end
	activeSoundToken += 1
	local token = activeSoundToken
	if isStoreZone(zonePath) then
		startNextStoreTrack(zonePath, token)
		return
	end

	activeTrackName = nil
	activeSound = SoundManager.cloneSound(zonePath, SoundService, {
		Looped = true,
		Playing = false,
		Volume = 0,
	})
	if not activeSound then
		activeZone = nil
		return
	end
	activeSound.Name = "RuntimeAmbientLoop"
	activeSound:Play()
	targetVolume = getTargetVolumeForZone(zonePath)
	activeSound.Volume = 0
end

local function updateAmbientZone()
	local rootPart = getCharacterRoot()
	if not rootPart then
		stopActiveSound()
		return
	end

	local zonePath = resolveZone(rootPart.Position)
	if not zonePath then
		stopActiveSound()
		return
	end

	ensureZoneLoop(zonePath)
end

local function stepSoundFade(dt)
	if activeSound then
		local newVolume = activeSound.Volume + ((targetVolume - activeSound.Volume) * math.clamp(dt * LOOP_FADE_SPEED, 0, 1))
		activeSound.Volume = newVolume
	end

	for index = #fadingSounds, 1, -1 do
		local entry = fadingSounds[index]
		local sound = entry.sound
		if not (sound and sound.Parent) then
			table.remove(fadingSounds, index)
		else
			local newVolume = sound.Volume + ((0 - sound.Volume) * math.clamp(dt * LOOP_FADE_SPEED, 0, 1))
			sound.Volume = newVolume
			if newVolume <= 0.01 then
				sound:Stop()
				sound:Destroy()
				table.remove(fadingSounds, index)
			end
		end
	end
end

local function bindCharacter(character)
	if not character then
		return
	end
	updateAmbientZone()
end

localPlayer.CharacterAdded:Connect(bindCharacter)
if localPlayer.Character then
	bindCharacter(localPlayer.Character)
end

for _, instance in ipairs(Workspace:GetDescendants()) do
	trackHomeDoorCandidate(instance)
end

Workspace.DescendantAdded:Connect(trackHomeDoorCandidate)

RunService.RenderStepped:Connect(function(dt)
	elapsedSinceUpdate += dt
	stepSoundFade(dt)
	if elapsedSinceUpdate < UPDATE_INTERVAL then
		return
	end
	elapsedSinceUpdate = 0
	updateAmbientZone()
end)