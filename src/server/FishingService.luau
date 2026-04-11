local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)
local FishingRemotes = require(ReplicatedStorage.Shared.FishingRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryService = require(script.Parent.InventoryService)
local JobService = require(script.Parent.JobService)

local FishingService = {}

local sessionsByUserId = {}
local remotes = {}
local sendUpdate -- forward declaration
local ROD_DURABILITY_ATTR = "Durability"
local ROD_MAX_DURABILITY_ATTR = "MaxDurability"
local ROD_BROKEN_ATTR = "Broken"

local function now()
	return os.clock()
end

local function clampRodDurability(itemId, durability)
	local maxDurability = FishingConfig.getRodMaxDurability(itemId)
	if typeof(durability) ~= "number" then
		return maxDurability
	end
	return math.clamp(math.floor(durability), 0, maxDurability)
end

local function ensureRodDurability(rodTool, rodItemId)
	local maxDurability = FishingConfig.getRodMaxDurability(rodItemId)
	local current = clampRodDurability(rodItemId, rodTool:GetAttribute(ROD_DURABILITY_ATTR))
	rodTool:SetAttribute(ROD_MAX_DURABILITY_ATTR, maxDurability)
	rodTool:SetAttribute(ROD_DURABILITY_ATTR, current)
	rodTool:SetAttribute(ROD_BROKEN_ATTR, current <= 0)
	return current, maxDurability
end

local function applyRodWear(player, rodTool, rodItemId, amount)
	if not rodTool or typeof(amount) ~= "number" or amount <= 0 then
		return true, nil
	end

	local current, maxDurability = ensureRodDurability(rodTool, rodItemId)
	local wear = math.max(1, math.floor(amount + 0.5))
	local nextDurability = math.max(0, current - wear)
	rodTool:SetAttribute(ROD_DURABILITY_ATTR, nextDurability)
	rodTool:SetAttribute(ROD_MAX_DURABILITY_ATTR, maxDurability)
	rodTool:SetAttribute(ROD_BROKEN_ATTR, nextDurability <= 0)

	sendUpdate(player, {
		action = "RodDurability",
		itemId = rodItemId,
		durability = nextDurability,
		maxDurability = maxDurability,
	})

	if nextDurability <= 0 then
		return false, "Your rod snapped from the stress"
	end

	return true, nil
end

local function inferItemIdFromTool(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	local fromInventory = tool:GetAttribute("InventoryItemId")
	if typeof(fromInventory) == "string" and FishingConfig.isRodItemId(fromInventory) then
		return fromInventory
	end

	local fromItem = tool:GetAttribute("ItemId")
	if typeof(fromItem) == "string" and FishingConfig.isRodItemId(fromItem) then
		return fromItem
	end

	local foldedName = string.lower(string.gsub(tool.Name, "%s+", ""))
	if FishingConfig.isRodItemId(foldedName) then
		return foldedName
	end

	return nil
end

local function getRoot(player)
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
end

local function getEquippedRod(player)
	local character = player.Character
	if not character then
		return nil, nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local itemId = inferItemIdFromTool(child)
			if itemId then
				CollectionService:AddTag(child, FishingConfig.Tags.Rod)
				return child, itemId
			end
		end
	end

	return nil, nil
end

local function ensureTaggedRodTools(player)
	local function checkContainer(container)
		if not container then
			return
		end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and inferItemIdFromTool(child) then
				CollectionService:AddTag(child, FishingConfig.Tags.Rod)
			end
		end
	end

	checkContainer(player:FindFirstChildOfClass("Backpack"))
	checkContainer(player.Character)
end

local function inferAreaType(instance)
	local explicitType = instance:GetAttribute("FishingAreaType")
	if typeof(explicitType) == "string" then
		return FishingConfig.normalizeAreaType(explicitType)
	end

	local foldedName = string.lower(instance.Name)
	if string.find(foldedName, "high", 1, true) or string.find(foldedName, "vip", 1, true) then
		return "high"
	end
	if string.find(foldedName, "middle", 1, true) or string.find(foldedName, "mid", 1, true) then
		return "middle"
	end
	return "low"
end

local function ensureAreaTags()
	for _, instance in ipairs(workspace:GetDescendants()) do
		if instance:IsA("BasePart") then
			local attr = instance:GetAttribute("IsFishingArea")
			local lowerName = string.lower(instance.Name)
			if attr == true or lowerName == "fishingarea" or string.find(lowerName, "fishing_area", 1, true) then
				CollectionService:AddTag(instance, FishingConfig.Tags.Area)
				instance:SetAttribute("FishingAreaType", inferAreaType(instance))
			end
		end
	end
end

local function getAreaType(areaPart)
	local attr = areaPart:GetAttribute("FishingAreaType")
	return FishingConfig.normalizeAreaType(attr)
end

local function isWithinAreaHorizontal(areaPart, position)
	local localPoint = areaPart.CFrame:PointToObjectSpace(position)
	local halfSize = areaPart.Size * 0.5
	return math.abs(localPoint.X) <= halfSize.X and math.abs(localPoint.Z) <= halfSize.Z
end

local function findNearestFishingArea(rootPosition)
	local best = nil
	local bestDistance = math.huge
	for _, instance in ipairs(CollectionService:GetTagged(FishingConfig.Tags.Area)) do
		if instance:IsA("BasePart") then
			local distance = (instance.Position - rootPosition).Magnitude
			if distance <= FishingConfig.START_DISTANCE and distance < bestDistance then
				best = instance
				bestDistance = distance
			end
		end
	end
	return best, bestDistance
end

local function buildSession(player, rodItemId, areaType)
	local randomSource = Random.new(math.floor(now() * 1000) + player.UserId)
	local biteWindow = randomSource:NextNumber(FishingConfig.MIN_BITE_SECONDS, FishingConfig.MAX_BITE_SECONDS)
	biteWindow += math.abs(math.noise(now() * 0.45, player.UserId * 0.001)) * 1.8
	return {
		phase = "waiting_bite",
		rodItemId = rodItemId,
		areaType = areaType,
		biteAt = now() + biteWindow,
		biteWindow = biteWindow,
		reelTimeLeft = 0,
		castCooldownUntil = now() + FishingConfig.CAST_COOLDOWN_SECONDS,
		fishItemId = nil,
		randomSource = randomSource,
		hookDistance = 0,
		maxHookDistance = 0,
		fishStamina = 0,
		fishMaxStamina = 0,
		tension = 0,
		tensionMax = FishingConfig.getRodTensionCapacity(rodItemId),
		reelPower = 0,
		lastUpdateSentAt = 0,
	}
end

local function getSession(player)
	return sessionsByUserId[player.UserId]
end

local function setSession(player, session)
	sessionsByUserId[player.UserId] = session
end

local function clearSession(player)
	sessionsByUserId[player.UserId] = nil
end

sendUpdate = function(player, payload)
	remotes.updated:FireClient(player, payload)
end

local function failSession(player, reason)
	local previous = getSession(player)
	if previous then
		if previous.phase == "hooked" then
			local rodTool, rodItemId = getEquippedRod(player)
			if rodTool and rodItemId == previous.rodItemId then
				local failWear = FishingConfig.getRodWearOnCatch(previous.rodItemId) * FishingConfig.getRodFailWearMultiplier(previous.rodItemId)
				applyRodWear(player, rodTool, previous.rodItemId, failWear)
			end
		end
		clearSession(player)
		sendUpdate(player, {
			action = "Escaped",
			reason = reason,
		})
	end
end

local function ensureStarterRod(player)
	local hasAnyRod = false
	for itemId in pairs(FishingConfig.RodByItemId) do
		if InventoryService.GetCarriedCount(player, itemId) > 0 then
			hasAnyRod = true
			break
		end
	end

	if not hasAnyRod then
		InventoryService.GrantCarriedItem(player, FishingConfig.getStarterRodItemId(), 1)
	end
end

local function validateCast(player, payload)
	local root = getRoot(player)
	if not root then
		return false, "No character"
	end

	local existing = getSession(player)
	if existing and now() < (existing.castCooldownUntil or 0) then
		return false, "Casting too fast"
	end

	local rodTool, rodItemId = getEquippedRod(player)
	if not rodTool or not rodItemId then
		return false, "Equip a fishing rod"
	end

	local rodDurability = clampRodDurability(rodItemId, rodTool:GetAttribute(ROD_DURABILITY_ATTR))
	if rodDurability <= 0 then
		rodTool:SetAttribute(ROD_BROKEN_ATTR, true)
		return false, "This rod is broken"
	end

	local fishingLevel = JobService.GetJobLevel(player, "fishing")
	if fishingLevel < FishingConfig.getRodRequiredLevel(rodItemId) then
		return false, "Rod level locked"
	end

	local areaPart = findNearestFishingArea(root.Position)
	if not areaPart then
		return false, "Move closer to a fishing area"
	end

	local areaType = getAreaType(areaPart)
	if fishingLevel < FishingConfig.getAreaUnlockLevel(areaType) then
		return false, "Area is level locked"
	end

	local targetPosition = payload.targetPosition
	if typeof(targetPosition) ~= "Vector3" then
		return false, "Bad cast target"
	end

	if (targetPosition - root.Position).Magnitude > FishingConfig.MAX_CAST_DISTANCE then
		return false, "Cast too far"
	end

	if not isWithinAreaHorizontal(areaPart, targetPosition) then
		return false, "Cast inside the fishing area"
	end

	return true, nil, rodTool, rodItemId, areaType, targetPosition, root.Position
end

local function onCast(player, payload)
	local ok, reason, rodTool, rodItemId, areaType, targetPosition, rootPosition = validateCast(player, payload)
	if not ok then
		sendUpdate(player, { action = "CastDenied", reason = reason })
		return
	end

	local castWearOk, castWearReason = applyRodWear(player, rodTool, rodItemId, FishingConfig.getRodWearPerCast(rodItemId))
	if not castWearOk then
		sendUpdate(player, { action = "CastDenied", reason = castWearReason or "Rod is broken" })
		return
	end

	local session = buildSession(player, rodItemId, areaType)
	session.maxHookDistance = math.clamp((targetPosition - rootPosition).Magnitude, FishingConfig.MIN_HOOK_DISTANCE, FishingConfig.MAX_HOOK_DISTANCE)
	session.hookDistance = session.maxHookDistance
	setSession(player, session)
	sendUpdate(player, {
		action = "CastAccepted",
		areaType = areaType,
		biteWindow = session.biteWindow,
		maxHookDistance = session.maxHookDistance,
	})
end

local function onReelInput(player)
	local session = getSession(player)
	if not session or session.phase ~= "hooked" then
		return
	end

	session.reelPower = math.min(100, session.reelPower + FishingConfig.REEL_CLICK_POWER)
end

local function sendFightUpdate(player, session, fishStats)
	local staminaRatio = 0
	if session.fishMaxStamina > 0 then
		staminaRatio = math.clamp(session.fishStamina / session.fishMaxStamina, 0, 1)
	end

	sendUpdate(player, {
		action = "FightUpdate",
		distance = session.hookDistance,
		maxDistance = session.maxHookDistance,
		timeLeft = session.reelTimeLeft,
		tension = session.tension,
		tensionMax = session.tensionMax,
		stamina = session.fishStamina,
		staminaMax = session.fishMaxStamina,
		noiseStrength = staminaRatio,
		resistanceMin = fishStats.minResistance,
		resistanceMax = fishStats.maxResistance,
	})
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "Cast" then
		onCast(player, payload)
	elseif action == "ReelInput" then
		onReelInput(player)
	elseif action == "Cancel" then
		failSession(player, "Cancelled")
	end
end

local function heartbeatUpdate(dt)
	local timeNow = now()
	for _, player in ipairs(Players:GetPlayers()) do
		local session = getSession(player)
		if session then
			if session.phase == "waiting_bite" then
				if timeNow >= session.biteAt then
					session.phase = "hooked"
					session.fishItemId = FishingConfig.rollFish(session.areaType, session.rodItemId, session.randomSource)
					local fishStats = FishingConfig.getFishFightStats(session.fishItemId)
					session.fishMaxStamina = fishStats.stamina
					session.fishStamina = fishStats.stamina
					session.reelPower = 0
					session.tension = 0
					session.tensionMax = FishingConfig.getRodTensionCapacity(session.rodItemId)
					session.reelTimeLeft = FishingConfig.getFightSecondsForDistance(session.maxHookDistance)
					session.lastUpdateSentAt = 0
					sendUpdate(player, {
						action = "FishHooked",
						timeLeft = session.reelTimeLeft,
						fishItemId = session.fishItemId,
						fishName = InventoryConfig.getDisplayName(session.fishItemId),
						maxDistance = session.maxHookDistance,
						tensionMax = session.tensionMax,
					})
				end
			elseif session.phase == "hooked" then
				local fishStats = FishingConfig.getFishFightStats(session.fishItemId)
				local staminaRatio = 0
				if session.fishMaxStamina > 0 then
					staminaRatio = math.clamp(session.fishStamina / session.fishMaxStamina, 0, 1)
				end

				local noiseValue = math.abs(math.noise(timeNow * 1.7, player.UserId * 0.007, staminaRatio * 7.2))
				local fishPull = fishStats.minResistance + ((fishStats.maxResistance - fishStats.minResistance) * staminaRatio)
				fishPull *= 0.85 + (noiseValue * 0.4)

				session.reelPower = math.max(0, session.reelPower - (FishingConfig.REEL_POWER_DECAY * dt))
				local netPull = session.reelPower - fishPull

				if netPull > 0 then
					session.hookDistance = math.max(FishingConfig.CATCH_DISTANCE, session.hookDistance - (netPull * dt))
					session.fishStamina = math.max(0, session.fishStamina - (netPull * FishingConfig.FISH_STAMINA_FATIGUE_RATE * fishStats.fatigueMultiplier * dt))
				else
					session.hookDistance = math.min(FishingConfig.MAX_LINE_DISTANCE, session.hookDistance + (math.abs(netPull) * 0.36 * dt))
					session.fishStamina = math.min(session.fishMaxStamina, session.fishStamina + (FishingConfig.FISH_STAMINA_RECOVER_RATE * dt))
				end

				local overPull = math.max(0, netPull - fishPull)
				session.tension += (session.reelPower * FishingConfig.TENSION_FROM_REEL * dt)
				session.tension += (fishPull * FishingConfig.TENSION_FROM_FISH * dt)
				session.tension += (overPull * FishingConfig.TENSION_FROM_OVERPULL * dt)
				session.tension = math.max(0, session.tension - (FishingConfig.BASE_TENSION_RECOVERY * dt))

				session.reelTimeLeft -= dt

				if session.tension >= session.tensionMax then
					local rodTool, rodItemId = getEquippedRod(player)
					if rodTool and rodItemId == session.rodItemId then
						local severeWear = FishingConfig.getRodWearOnCatch(session.rodItemId) * FishingConfig.getRodFailWearMultiplier(session.rodItemId)
						applyRodWear(player, rodTool, session.rodItemId, severeWear)
					end
					clearSession(player)
					sendUpdate(player, { action = "LineSnapped", reason = "Line snapped from high tension" })
					continue
				end

				if session.hookDistance <= FishingConfig.CATCH_DISTANCE then
					local fishItemId = session.fishItemId
					local granted = InventoryService.GrantCarriedItem(player, fishItemId, 1)
					if granted > 0 then
						local rodTool, rodItemId = getEquippedRod(player)
						if rodTool and rodItemId == session.rodItemId then
							applyRodWear(player, rodTool, session.rodItemId, FishingConfig.getRodWearOnCatch(session.rodItemId))
						end
						JobService.AddXp(player, "fishing", FishingConfig.CATCH_XP)
						sendUpdate(player, {
							action = "Caught",
							fishItemId = fishItemId,
							fishName = InventoryConfig.getDisplayName(fishItemId),
							xp = FishingConfig.CATCH_XP,
						})
					else
						sendUpdate(player, {
							action = "InventoryFull",
						})
					end
					clearSession(player)
					continue
				end

				if session.reelTimeLeft <= 0 then
					failSession(player, "The fish escaped")
					continue
				end

				if session.hookDistance >= FishingConfig.MAX_LINE_DISTANCE then
					failSession(player, "The fish ran too far")
					continue
				end

				if (timeNow - session.lastUpdateSentAt) >= FishingConfig.HOOKED_UPDATE_RATE then
					session.lastUpdateSentAt = timeNow
					sendFightUpdate(player, session, fishStats)
				end
			end
		end
	end
end

function FishingService.Init()
	ensureAreaTags()

	local folder = ReplicatedStorage:FindFirstChild(FishingRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FishingRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local actionRemote = folder:FindFirstChild(FishingRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = FishingRemotes.Action
		actionRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(FishingRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = FishingRemotes.Updated
		updatedRemote.Parent = folder
	end

	remotes.action = actionRemote
	remotes.updated = updatedRemote

	actionRemote.OnServerEvent:Connect(handleAction)
	RunService.Heartbeat:Connect(heartbeatUpdate)

	Players.PlayerAdded:Connect(function(player)
		task.delay(2, function()
			if player.Parent then
				ensureStarterRod(player)
				ensureTaggedRodTools(player)
			end
		end)
		player.CharacterAdded:Connect(function()
			task.wait(0.5)
			ensureTaggedRodTools(player)
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		clearSession(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.delay(1, function()
			if player.Parent then
				ensureStarterRod(player)
				ensureTaggedRodTools(player)
			end
		end)
	end
end

return FishingService
