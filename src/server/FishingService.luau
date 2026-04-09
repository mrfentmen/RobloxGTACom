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

local function now()
	return os.clock()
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

local function ensureAreaTags()
	for _, instance in ipairs(workspace:GetDescendants()) do
		if instance:IsA("BasePart") then
			local attr = instance:GetAttribute("IsFishingArea")
			local lowerName = string.lower(instance.Name)
			if attr == true or lowerName == "fishingarea" or string.find(lowerName, "fishing_area", 1, true) then
				CollectionService:AddTag(instance, FishingConfig.Tags.Area)
				if instance:GetAttribute("FishingAreaType") == nil then
					instance:SetAttribute("FishingAreaType", "low")
				end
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
		reelRequired = 0,
		reelProgress = 0,
		reelTimeLeft = 0,
		castCooldownUntil = now() + FishingConfig.CAST_COOLDOWN_SECONDS,
		fishItemId = nil,
		randomSource = randomSource,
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

local function sendUpdate(player, payload)
	remotes.updated:FireClient(player, payload)
end

local function failSession(player, reason)
	local previous = getSession(player)
	if previous then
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

	return true, nil, rodItemId, areaType, targetPosition
end

local function onCast(player, payload)
	local ok, reason, rodItemId, areaType = validateCast(player, payload)
	if not ok then
		sendUpdate(player, { action = "CastDenied", reason = reason })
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

local function onReelInput(player)
	local session = getSession(player)
	if not session or session.phase ~= "hooked" then
		return
	end

	session.reelProgress += 1
	session.reelTimeLeft = math.min(FishingConfig.REEL_SECONDS, session.reelTimeLeft + 0.12)

	if session.reelProgress >= session.reelRequired then
		local fishItemId = session.fishItemId or FishingConfig.rollFish(session.areaType, session.rodItemId, session.randomSource)
		local granted = InventoryService.GrantCarriedItem(player, fishItemId, 1)
		if granted > 0 then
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
		return
	end

	sendUpdate(player, {
		action = "ReelProgress",
		progress = session.reelProgress,
		required = session.reelRequired,
		timeLeft = session.reelTimeLeft,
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
					session.reelProgress = 0
					session.reelRequired = session.randomSource:NextInteger(14, 24)
					session.reelTimeLeft = FishingConfig.REEL_SECONDS
					session.fishItemId = FishingConfig.rollFish(session.areaType, session.rodItemId, session.randomSource)
					sendUpdate(player, {
						action = "FishHooked",
						required = session.reelRequired,
						timeLeft = session.reelTimeLeft,
					})
				end
			elseif session.phase == "hooked" then
				session.reelTimeLeft -= dt
				if session.reelTimeLeft <= 0 then
					failSession(player, "Fish escaped")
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
