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

local ROD_DURABILITY_ATTR = "Durability"
local ROD_MAX_DURABILITY_ATTR = "MaxDurability"
local ROD_BROKEN_ATTR = "Broken"

local function now()
	return os.clock()
end

local function normalizedSigmoid(position, steepness)
	local x = math.clamp(position, 0, 1)
	local s = math.max(0.1, steepness or 1)
	local y0 = 1 / (1 + math.exp(s * 0.5))
	local y1 = 1 / (1 + math.exp(-s * 0.5))
	local y = 1 / (1 + math.exp(-(x - 0.5) * s))
	local span = y1 - y0
	if span <= 0 then
		return x
	end
	return math.clamp((y - y0) / span, 0, 1)
end

local function sendUpdate(player, payload)
	remotes.updated:FireClient(player, payload)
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
		return false, "Your rod snapped"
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
	return best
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

local function buildSession(player, rodItemId, areaType)
	local randomSource = Random.new(math.floor(now() * 1000) + player.UserId)
	local biteWindow = randomSource:NextNumber(FishingConfig.MIN_BITE_SECONDS, FishingConfig.MAX_BITE_SECONDS)
	biteWindow += math.abs(math.noise(now() * 0.4, player.UserId * 0.001)) * 1.4

	return {
		phase = "waiting_bite",
		rodItemId = rodItemId,
		areaType = areaType,
		biteAt = now() + biteWindow,
		biteWindow = biteWindow,
		castCooldownUntil = now() + FishingConfig.CAST_COOLDOWN_SECONDS,
		randomSource = randomSource,
		holding = false,
		linePosition = 0,
		sweepPhase = 0,
		sweepDirection = 1,
		endpointHoldUntil = 0,
		hasStartedSweep = false,
		windowEndsAt = 0,
		greenCenter = 0.5,
		greenSize = 0.3,
		yellowCenter = 0.5,
		yellowSize = 0.1,
		lastUpdateSentAt = 0,
	}
end

local function failSession(player, reason)
	local session = getSession(player)
	if not session then
		return
	end

	if session.phase == "bite_window" then
		local rodTool, rodItemId = getEquippedRod(player)
		if rodTool and rodItemId == session.rodItemId then
			local failWear = FishingConfig.getRodWearOnCatch(session.rodItemId) * FishingConfig.getRodFailWearMultiplier(session.rodItemId)
			applyRodWear(player, rodTool, session.rodItemId, failWear)
		end
	end

	clearSession(player)
	sendUpdate(player, {
		action = "Escaped",
		reason = reason,
	})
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

	return true, nil, rodTool, rodItemId, areaType
end

local function resolveBiteWindow(player, session, releasePosition)
	local resolvedPosition = session.linePosition
	local resolvedMarkerSize = FishingConfig.DEFAULT_MARKER_NORMALIZED_SIZE
	local usedClientReleasePosition = false
	if typeof(releasePosition) == "number" then
		local clampedReleasePosition = math.clamp(releasePosition, 0, 1)
		if math.abs(clampedReleasePosition - session.linePosition) <= FishingConfig.RELEASE_SYNC_TOLERANCE then
			resolvedPosition = clampedReleasePosition
			usedClientReleasePosition = true
		end
	end
	if typeof(session.releaseMarkerSize) == "number" then
		resolvedMarkerSize = math.max(0.001, session.releaseMarkerSize)
	end

	local greenOverlap = FishingConfig.getZoneOverlapRatio(resolvedPosition, resolvedMarkerSize, session.greenCenter, session.greenSize)
	local yellowOverlap = FishingConfig.getZoneOverlapRatio(resolvedPosition, resolvedMarkerSize, session.yellowCenter, session.yellowSize)
	local inGreen = greenOverlap > 0
	local inYellow = yellowOverlap >= FishingConfig.YELLOW_REQUIRED_OVERLAP
	print(string.format(
		"[FISHING DEBUG] player=%s serverPos=%.4f releasePos=%s resolvedPos=%.4f usedClient=%s markerSize=%.4f greenOverlap=%.4f yellowOverlap=%.4f inGreen=%s inYellow=%s",
		player.Name,
		session.linePosition,
		typeof(releasePosition) == "number" and string.format("%.4f", math.clamp(releasePosition, 0, 1)) or "nil",
		resolvedPosition,
		tostring(usedClientReleasePosition),
		resolvedMarkerSize,
		greenOverlap,
		yellowOverlap,
		tostring(inGreen),
		tostring(inYellow)
	))

	if not inYellow and not inGreen then
		print(string.format("[FISHING DEBUG] result=escaped player=%s", player.Name))
		failSession(player, "The fish slipped away")
		return
	end

	local zone = inYellow and "yellow" or "green"
	local luckBonus = inYellow and FishingConfig.YELLOW_LUCK_BONUS or FishingConfig.GREEN_LUCK_BONUS
	print(string.format("[FISHING DEBUG] result=catch player=%s zone=%s luckBonus=%.2f", player.Name, zone, luckBonus))

	local fishItemId = FishingConfig.rollFishWithLuck(session.areaType, session.rodItemId, luckBonus, session.randomSource)
	local sizeId, sizeLabel = FishingConfig.rollFishSizeLabel(session.areaType, session.rodItemId, luckBonus, session.randomSource)

	local granted = InventoryService.GrantCarriedItem(player, fishItemId, 1)
	if granted <= 0 then
		sendUpdate(player, { action = "InventoryFull" })
		clearSession(player)
		return
	end

	local rodTool, rodItemId = getEquippedRod(player)
	if rodTool and rodItemId == session.rodItemId then
		applyRodWear(player, rodTool, session.rodItemId, FishingConfig.getRodWearOnCatch(session.rodItemId))
	end

	JobService.AddXp(player, "fishing", FishingConfig.CATCH_XP)

	sendUpdate(player, {
		action = "CatchResolved",
		zone = zone,
		luckBonus = luckBonus,
		fishItemId = fishItemId,
		fishName = InventoryConfig.getDisplayName(fishItemId),
		sizeId = sizeId,
		sizeLabel = sizeLabel,
		xp = FishingConfig.CATCH_XP,
	})

	clearSession(player)
end

local function onCast(player, payload)
	local ok, reason, rodTool, rodItemId, areaType = validateCast(player, payload)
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
	setSession(player, session)

	sendUpdate(player, {
		action = "CastAccepted",
		areaType = areaType,
		biteWindow = session.biteWindow,
	})
end

local function onSetHolding(player, payload)
	local session = getSession(player)
	if not session or session.phase ~= "bite_window" then
		return
	end

	local isHolding = payload.isHolding == true
	if isHolding then
		session.holding = true
		session.hasStartedSweep = true
		return
	end

	local wasHolding = session.holding == true
	session.holding = false
	session.releaseMarkerSize = typeof(payload.markerSize) == "number" and payload.markerSize or FishingConfig.DEFAULT_MARKER_NORMALIZED_SIZE
	if wasHolding and session.hasStartedSweep then
		resolveBiteWindow(player, session, payload.releasePosition)
	end
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "Cast" then
		onCast(player, payload)
	elseif action == "SetHolding" then
		onSetHolding(player, payload)
	elseif action == "Cancel" then
		failSession(player, "Cancelled")
	end
end

local function heartbeatUpdate(dt)
	local timeNow = now()

	for _, player in ipairs(Players:GetPlayers()) do
		local session = getSession(player)
		if not session then
			continue
		end

		if session.phase == "waiting_bite" then
			if timeNow >= session.biteAt then
				local zones = FishingConfig.buildBiteZones(session.randomSource)
				session.phase = "bite_window"
				session.windowEndsAt = timeNow + FishingConfig.MINIGAME_WINDOW_SECONDS
				session.holding = false
				session.sweepPhase = 0
				session.linePosition = 0
				session.sweepDirection = 1
				session.endpointHoldUntil = 0
				session.hasStartedSweep = false
				session.greenCenter = zones.greenCenter
				session.greenSize = zones.greenSize
				session.yellowCenter = zones.yellowCenter
				session.yellowSize = zones.yellowSize
				session.lastUpdateSentAt = 0

				sendUpdate(player, {
					action = "BiteStarted",
					duration = FishingConfig.MINIGAME_WINDOW_SECONDS,
					linePosition = session.linePosition,
					greenCenter = session.greenCenter,
					greenSize = session.greenSize,
					yellowCenter = session.yellowCenter,
					yellowSize = session.yellowSize,
				})
			end
		elseif session.phase == "bite_window" then
			if session.holding then
				if timeNow >= (session.endpointHoldUntil or 0) then
					session.sweepPhase += session.sweepDirection * FishingConfig.LINE_HOLD_ACCEL * dt
					if session.sweepPhase >= 1 then
						session.sweepPhase = 1
						session.sweepDirection = -1
						session.endpointHoldUntil = timeNow + FishingConfig.LINE_ENDPOINT_DWELL_SECONDS
					elseif session.sweepPhase <= 0 then
						session.sweepPhase = 0
						session.sweepDirection = 1
						session.endpointHoldUntil = timeNow + FishingConfig.LINE_ENDPOINT_DWELL_SECONDS
					end
				end

				session.linePosition = normalizedSigmoid(session.sweepPhase, FishingConfig.LINE_SIGMOID_STEEPNESS)
			end

			local timeLeft = math.max(0, session.windowEndsAt - timeNow)
			if (timeNow - session.lastUpdateSentAt) >= FishingConfig.MINIGAME_UPDATE_RATE then
				session.lastUpdateSentAt = timeNow
				sendUpdate(player, {
					action = "MinigameUpdate",
					linePosition = session.linePosition,
					timeLeft = timeLeft,
					isHolding = session.holding,
				})
			end

			if timeNow >= session.windowEndsAt then
				resolveBiteWindow(player, session)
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
