local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)
local FishingRemotes = require(ReplicatedStorage.Shared.FishingRemotes)
local JobRemotes = require(ReplicatedStorage.Shared.JobRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local playerGui = localPlayer:WaitForChild("PlayerGui")

local fishingRemoteFolder = ReplicatedStorage:WaitForChild(FishingRemotes.FolderName)
local fishingActionRemote = fishingRemoteFolder:WaitForChild(FishingRemotes.Action)
local fishingUpdatedRemote = fishingRemoteFolder:WaitForChild(FishingRemotes.Updated)

local jobRemoteFolder = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local getJobSnapshotRemote = jobRemoteFolder:WaitForChild(JobRemotes.GetSnapshot)
local jobUpdatedRemote = jobRemoteFolder:WaitForChild(JobRemotes.Updated)

local fishingLevel = 1
local armedUntil = 0
local chargeBeganAt = nil
local isCharging = false
local isReeling = false
local activeLure = nil
local activeHookAttachment = nil
local activeRodAttachment = nil
local activeLine = nil
local castLandedBasePosition = nil
local hookedAggressive = false
local bobbleSeed = math.random(1000, 9000)
local renderConnection = nil

local function now()
	return os.clock()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "FishingHud"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(360, 88)
panel.Position = UDim2.new(0.5, -180, 1, -128)
panel.BackgroundColor3 = Color3.fromRGB(18, 28, 44)
panel.BackgroundTransparency = 0.15
panel.BorderSizePixel = 0
panel.Parent = screenGui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -16, 0, 28)
statusLabel.Position = UDim2.fromOffset(8, 8)
statusLabel.BackgroundTransparency = 1
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextColor3 = Color3.fromRGB(224, 236, 255)
statusLabel.Font = Enum.Font.GothamSemibold
statusLabel.TextSize = 14
statusLabel.Text = "Find a fishing area and equip a rod"
statusLabel.Parent = panel

local subLabel = Instance.new("TextLabel")
subLabel.Size = UDim2.new(1, -16, 0, 20)
subLabel.Position = UDim2.fromOffset(8, 34)
subLabel.BackgroundTransparency = 1
subLabel.TextXAlignment = Enum.TextXAlignment.Left
subLabel.TextColor3 = Color3.fromRGB(160, 180, 210)
subLabel.Font = Enum.Font.Gotham
subLabel.TextSize = 12
subLabel.Text = "Tap LMB to arm, hold LMB to charge, release to cast"
subLabel.Parent = panel

local reelBarBack = Instance.new("Frame")
reelBarBack.Size = UDim2.new(1, -16, 0, 12)
reelBarBack.Position = UDim2.fromOffset(8, 62)
reelBarBack.BackgroundColor3 = Color3.fromRGB(36, 52, 84)
reelBarBack.BorderSizePixel = 0
reelBarBack.Parent = panel
Instance.new("UICorner", reelBarBack).CornerRadius = UDim.new(0, 6)

local reelBarFill = Instance.new("Frame")
reelBarFill.Size = UDim2.new(0, 0, 1, 0)
reelBarFill.BackgroundColor3 = Color3.fromRGB(70, 170, 255)
reelBarFill.BorderSizePixel = 0
reelBarFill.Parent = reelBarBack
Instance.new("UICorner", reelBarFill).CornerRadius = UDim.new(0, 6)

local function setStatus(text)
	statusLabel.Text = text
end

local function inferItemIdFromTool(tool)
	if not tool then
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

local function getCharacter()
	return localPlayer.Character
end

local function getRoot()
	local character = getCharacter()
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
end

local function getEquippedRod()
	local character = getCharacter()
	if not character then
		return nil, nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local rodItemId = inferItemIdFromTool(child)
			if rodItemId then
				CollectionService:AddTag(child, FishingConfig.Tags.Rod)
				return child, rodItemId
			end
		end
	end

	return nil, nil
end

local function getAreaType(areaPart)
	return FishingConfig.normalizeAreaType(areaPart:GetAttribute("FishingAreaType"))
end

local function nearestValidArea()
	local root = getRoot()
	if not root then
		return nil
	end
	local best = nil
	local bestDistance = math.huge
	for _, item in ipairs(CollectionService:GetTagged(FishingConfig.Tags.Area)) do
		if item:IsA("BasePart") then
			local distance = (item.Position - root.Position).Magnitude
			if distance <= FishingConfig.START_DISTANCE and distance < bestDistance then
				local areaType = getAreaType(item)
				if fishingLevel >= FishingConfig.getAreaUnlockLevel(areaType) then
					best = item
					bestDistance = distance
				end
			end
		end
	end
	return best
end

local function withinArea(areaPart, point)
	local localPoint = areaPart.CFrame:PointToObjectSpace(point)
	local half = areaPart.Size * 0.5
	return math.abs(localPoint.X) <= half.X and math.abs(localPoint.Z) <= half.Z
end

local function clampToAreaSurface(areaPart, desiredPoint)
	local localPoint = areaPart.CFrame:PointToObjectSpace(desiredPoint)
	local half = areaPart.Size * 0.5
	local clamped = Vector3.new(
		math.clamp(localPoint.X, -half.X, half.X),
		half.Y + 0.7,
		math.clamp(localPoint.Z, -half.Z, half.Z)
	)
	return areaPart.CFrame:PointToWorldSpace(clamped)
end

local function clearLureVisuals()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	if activeLine then
		activeLine:Destroy()
		activeLine = nil
	end
	if activeLure then
		activeLure:Destroy()
		activeLure = nil
	end
	activeHookAttachment = nil
	activeRodAttachment = nil
	castLandedBasePosition = nil
	hookedAggressive = false
	reelBarFill.Size = UDim2.new(0, 0, 1, 0)
	isReeling = false
end

local function getOrCreateRodAttachment(rodTool)
	if not rodTool then
		return nil
	end
	local handle = rodTool:FindFirstChild("Handle")
	if not (handle and handle:IsA("BasePart")) then
		return nil
	end

	local attachment = handle:FindFirstChild("FishingLineStart")
	if not (attachment and attachment:IsA("Attachment")) then
		attachment = Instance.new("Attachment")
		attachment.Name = "FishingLineStart"
		attachment.Position = Vector3.new(0, 0.35, -0.6)
		attachment.Parent = handle
	end

	return attachment
end

local function createLureAndLine(rodTool)
	clearLureVisuals()

	activeRodAttachment = getOrCreateRodAttachment(rodTool)
	if not activeRodAttachment then
		return false
	end

	local lure = Instance.new("Part")
	lure.Name = "FishingHookLure"
	lure.Shape = Enum.PartType.Ball
	lure.Material = Enum.Material.Metal
	lure.Color = Color3.fromRGB(225, 225, 235)
	lure.Size = Vector3.new(0.35, 0.35, 0.35)
	lure.Anchored = true
	lure.CanCollide = false
	lure.Massless = true
	lure.Parent = workspace
	CollectionService:AddTag(lure, FishingConfig.Tags.Hook)

	local hookAttachment = Instance.new("Attachment")
	hookAttachment.Name = "FishingHookAttachment"
	hookAttachment.Parent = lure

	local beam = Instance.new("Beam")
	beam.Name = "FishingLine"
	beam.Width0 = 0.03
	beam.Width1 = 0.02
	beam.Color = ColorSequence.new(Color3.fromRGB(220, 235, 255))
	beam.FaceCamera = true
	beam.Attachment0 = activeRodAttachment
	beam.Attachment1 = hookAttachment
	beam.Parent = activeRodAttachment.Parent
	CollectionService:AddTag(beam, FishingConfig.Tags.Line)

	activeLure = lure
	activeHookAttachment = hookAttachment
	activeLine = beam
	return true
end

local function cubicBezier(p0, p1, p2, p3, t)
	local inv = 1 - t
	return (inv ^ 3) * p0 + 3 * (inv ^ 2) * t * p1 + 3 * inv * (t ^ 2) * p2 + (t ^ 3) * p3
end

local function animateCast(power, targetPosition)
	local rodTool = getEquippedRod()
	if not rodTool then
		return
	end

	if not createLureAndLine(rodTool) then
		return
	end

	local startPos = activeRodAttachment.WorldPosition
	local endPos = targetPosition
	local rise = 8 + (power * 14)
	local p1 = startPos + Vector3.new(0, rise, 0)
	local p2 = endPos + Vector3.new(0, rise * 0.55, 0)
	local duration = 0.35 + (power * 0.45)
	local began = now()

	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end

	renderConnection = RunService.RenderStepped:Connect(function()
		if not activeLure then
			return
		end
		local alpha = math.clamp((now() - began) / duration, 0, 1)
		local curvePos = cubicBezier(startPos, p1, p2, endPos, alpha)
		activeLure.Position = curvePos
		if alpha >= 1 then
			castLandedBasePosition = endPos
			if renderConnection then
				renderConnection:Disconnect()
				renderConnection = nil
			end

			renderConnection = RunService.RenderStepped:Connect(function()
				if not activeLure or not castLandedBasePosition then
					return
				end
				local t = now()
				local amp = hookedAggressive and 0.8 or 0.22
				local x = math.noise(t * 1.4, bobbleSeed, 0) * amp
				local y = math.noise(bobbleSeed, 0, t * 1.7) * amp * 0.25
				local z = math.noise(bobbleSeed * 0.5, t * 1.2, 0) * amp
				activeLure.Position = castLandedBasePosition + Vector3.new(x, y, z)
			end)
		end
	end)
end

local function sendReelInput()
	fishingActionRemote:FireServer({ action = "ReelInput" })
end

local function onJobSnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.jobs) == "table" and typeof(snapshot.jobs.fishing) == "table" then
		local level = snapshot.jobs.fishing.level
		if typeof(level) == "number" then
			fishingLevel = math.max(1, math.floor(level))
		end
	end
end

local function refreshJobSnapshot()
	local ok, result = pcall(function()
		return getJobSnapshotRemote:InvokeServer()
	end)
	if ok then
		onJobSnapshot(result)
	end
end

refreshJobSnapshot()
jobUpdatedRemote.OnClientEvent:Connect(onJobSnapshot)

fishingUpdatedRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "CastDenied" then
		setStatus(payload.reason or "Cast denied")
		clearLureVisuals()
		return
	end

	if action == "CastAccepted" then
		setStatus("Waiting for a bite...")
		subLabel.Text = "Bait is in the water. Stay ready."
		return
	end

	if action == "FishHooked" then
		isReeling = true
		hookedAggressive = true
		setStatus("Fish hooked! Click LMB repeatedly to reel it in")
		subLabel.Text = "Mash LMB fast before time runs out"
		reelBarFill.Size = UDim2.new(0, 0, 1, 0)
		return
	end

	if action == "ReelProgress" then
		local required = math.max(1, payload.required or 1)
		local progress = math.clamp(payload.progress or 0, 0, required)
		reelBarFill.Size = UDim2.new(progress / required, 0, 1, 0)
		return
	end

	if action == "Caught" then
		isReeling = false
		hookedAggressive = false
		setStatus(string.format("Caught %s (+%d XP)", payload.fishName or "a fish", payload.xp or 0))
		subLabel.Text = "Tap LMB to arm another cast"
		task.delay(1.2, clearLureVisuals)
		return
	end

	if action == "InventoryFull" then
		setStatus("Inventory full. Free a slot before fishing more")
		isReeling = false
		hookedAggressive = false
		clearLureVisuals()
		return
	end

	if action == "Escaped" then
		setStatus(payload.reason or "The fish escaped")
		subLabel.Text = "Tap LMB to arm another cast"
		clearLureVisuals()
		return
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end

	local rodTool, rodItemId = getEquippedRod()
	if not rodTool or not rodItemId then
		setStatus("Equip a fishing rod to fish")
		return
	end

	if isReeling then
		sendReelInput()
		return
	end

	local area = nearestValidArea()
	if not area then
		setStatus("Move closer to a valid fishing area")
		return
	end

	if now() > armedUntil then
		armedUntil = now() + 4
		setStatus("Fishing armed. Hold LMB, then release to cast")
		return
	end

	isCharging = true
	chargeBeganAt = now()
	setStatus("Charging cast power...")
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end

	if not isCharging then
		return
	end

	isCharging = false
	local held = now() - (chargeBeganAt or now())
	chargeBeganAt = nil

	if held < FishingConfig.MIN_CHARGE_TIME then
		setStatus("Hold a bit longer to cast")
		return
	end

	local rodTool = getEquippedRod()
	if not rodTool then
		setStatus("Equip a fishing rod")
		return
	end

	local area = nearestValidArea()
	if not area then
		setStatus("No valid fishing area nearby")
		return
	end

	local power = math.clamp(held / FishingConfig.MAX_CHARGE_TIME, 0.1, 1)
	local root = getRoot()
	if not root then
		return
	end

	local desired = mouse.Hit and mouse.Hit.Position or (root.Position + root.CFrame.LookVector * 30)
	if not withinArea(area, desired) then
		desired = clampToAreaSurface(area, desired)
	end

	local targetPosition = clampToAreaSurface(area, desired)
	if (targetPosition - root.Position).Magnitude > FishingConfig.MAX_CAST_DISTANCE then
		targetPosition = root.Position + (targetPosition - root.Position).Unit * FishingConfig.MAX_CAST_DISTANCE
		targetPosition = clampToAreaSurface(area, targetPosition)
	end

	armedUntil = 0
	setStatus("Cast sent...")
	subLabel.Text = "Wait for a bite"

	animateCast(power, targetPosition)
	fishingActionRemote:FireServer({
		action = "Cast",
		power = power,
		targetPosition = targetPosition,
	})
end)

localPlayer.CharacterRemoving:Connect(function()
	clearLureVisuals()
end)
