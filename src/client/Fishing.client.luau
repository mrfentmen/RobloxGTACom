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
local waitingForBite = false
local inBiteWindow = false
local isHoldingMinigame = false
local awaitingMinigameDismiss = false

local activeLure = nil
local activeHookAttachment = nil
local activeRodAttachment = nil
local activeLine = nil
local castLandedBasePosition = nil
local hookNoiseStrength = 0
local lastSplashAt = 0
local bobbleSeed = math.random(1000, 9000)
local renderConnection = nil
local minigameRenderConnection = nil

local linePosition = 0
local biteGreenCenter = 0.72
local biteGreenSize = 0.3
local displayLinePosition = 0
local targetLinePosition = 0
local estimatedLineVelocity = 0
local biteWindowStartedAt = 0
local lastServerUpdateAt = 0
local lastServerLineAt = 0
local biteCancelSent = false
local biteYellowCenter = 0.95
local biteYellowSize = 0.1
local biteWindowDuration = 0

local TIP_TAG = "tip"
local clearLureVisuals

local function now()
	return os.clock()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "FishingHud"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(410, 190)
panel.Position = UDim2.new(0.5, -205, 1, -230)
panel.BackgroundColor3 = Color3.fromRGB(16, 27, 42)
panel.BackgroundTransparency = 0.12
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
subLabel.TextColor3 = Color3.fromRGB(170, 194, 225)
subLabel.Font = Enum.Font.Gotham
subLabel.TextSize = 12
subLabel.Text = "Tap LMB to arm, hold LMB to charge, release to cast"
subLabel.Parent = panel

local minigameBack = Instance.new("Frame")
minigameBack.Size = UDim2.new(0, 78, 0.8, 0)
minigameBack.AnchorPoint = Vector2.new(0.5, 0.5)
minigameBack.Position = UDim2.new(0.88, 0, 0.5, 0)
minigameBack.BackgroundColor3 = Color3.fromRGB(22, 36, 58)
minigameBack.BorderSizePixel = 0
minigameBack.Parent = screenGui
Instance.new("UICorner", minigameBack).CornerRadius = UDim.new(0, 14)

local minigameTrackStroke = Instance.new("UIStroke")
minigameTrackStroke.Color = Color3.fromRGB(108, 160, 224)
minigameTrackStroke.Transparency = 0.35
minigameTrackStroke.Thickness = 2
minigameTrackStroke.Parent = minigameBack

local greenZone = Instance.new("Frame")
greenZone.Size = UDim2.new(1, -10, 0.3, 0)
greenZone.AnchorPoint = Vector2.new(0.5, 0)
greenZone.Position = UDim2.new(0.5, 0, 0.55, 0)
greenZone.BackgroundColor3 = Color3.fromRGB(82, 188, 96)
greenZone.BackgroundTransparency = 0.18
greenZone.BorderSizePixel = 0
greenZone.Parent = minigameBack
Instance.new("UICorner", greenZone).CornerRadius = UDim.new(0, 8)

local yellowZone = Instance.new("Frame")
yellowZone.Size = UDim2.new(1, -10, 0.1, 0)
yellowZone.AnchorPoint = Vector2.new(0.5, 0)
yellowZone.Position = UDim2.new(0.5, 0, 0, 0)
yellowZone.BackgroundColor3 = Color3.fromRGB(241, 205, 62)
yellowZone.BackgroundTransparency = 0.12
yellowZone.BorderSizePixel = 0
yellowZone.Parent = minigameBack
Instance.new("UICorner", yellowZone).CornerRadius = UDim.new(0, 8)

local lineMarker = Instance.new("Frame")
lineMarker.Size = UDim2.new(1, -12, 0, FishingConfig.MARKER_PIXEL_HEIGHT)
lineMarker.AnchorPoint = Vector2.new(0.5, 0.5)
lineMarker.Position = UDim2.new(0.5, 0, 1, 0)
lineMarker.BackgroundColor3 = Color3.fromRGB(235, 245, 255)
lineMarker.BorderSizePixel = 0
lineMarker.Parent = minigameBack
Instance.new("UICorner", lineMarker).CornerRadius = UDim.new(0, 5)

local lineMarkerStroke = Instance.new("UIStroke")
lineMarkerStroke.Color = Color3.fromRGB(120, 170, 230)
lineMarkerStroke.Transparency = 0.25
lineMarkerStroke.Thickness = 1
lineMarkerStroke.Parent = lineMarker

local minigameHintLabel = Instance.new("TextLabel")
minigameHintLabel.Size = UDim2.new(1, -16, 0, 16)
minigameHintLabel.Position = UDim2.fromOffset(8, 62)
minigameHintLabel.BackgroundTransparency = 1
minigameHintLabel.TextXAlignment = Enum.TextXAlignment.Left
minigameHintLabel.TextColor3 = Color3.fromRGB(186, 219, 255)
minigameHintLabel.Font = Enum.Font.Gotham
minigameHintLabel.TextSize = 11
minigameHintLabel.Text = "Hold LMB to sweep up/down. Release to lock your catch."
minigameHintLabel.Parent = panel

local progressBack = Instance.new("Frame")
progressBack.Size = UDim2.new(1, -16, 0, 10)
progressBack.Position = UDim2.fromOffset(8, 88)
progressBack.BackgroundColor3 = Color3.fromRGB(36, 43, 66)
progressBack.BorderSizePixel = 0
progressBack.Parent = panel
Instance.new("UICorner", progressBack).CornerRadius = UDim.new(0, 6)

local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.new(0, 0, 1, 0)
progressFill.BackgroundColor3 = Color3.fromRGB(94, 178, 255)
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBack
Instance.new("UICorner", progressFill).CornerRadius = UDim.new(0, 6)

local rodDurabilityBack = Instance.new("Frame")
rodDurabilityBack.Size = UDim2.new(1, -16, 0, 10)
rodDurabilityBack.Position = UDim2.fromOffset(8, 114)
rodDurabilityBack.BackgroundColor3 = Color3.fromRGB(44, 50, 40)
rodDurabilityBack.BorderSizePixel = 0
rodDurabilityBack.Parent = panel
Instance.new("UICorner", rodDurabilityBack).CornerRadius = UDim.new(0, 6)

local rodDurabilityFill = Instance.new("Frame")
rodDurabilityFill.Size = UDim2.new(1, 0, 1, 0)
rodDurabilityFill.BackgroundColor3 = Color3.fromRGB(142, 220, 103)
rodDurabilityFill.BorderSizePixel = 0
rodDurabilityFill.Parent = rodDurabilityBack
Instance.new("UICorner", rodDurabilityFill).CornerRadius = UDim.new(0, 6)

local rodDurabilityLabel = Instance.new("TextLabel")
rodDurabilityLabel.Size = UDim2.new(1, -16, 0, 16)
rodDurabilityLabel.Position = UDim2.fromOffset(8, 128)
rodDurabilityLabel.BackgroundTransparency = 1
rodDurabilityLabel.TextXAlignment = Enum.TextXAlignment.Left
rodDurabilityLabel.TextColor3 = Color3.fromRGB(188, 230, 168)
rodDurabilityLabel.Font = Enum.Font.Gotham
rodDurabilityLabel.TextSize = 11
rodDurabilityLabel.Text = "Rod durability: -"
rodDurabilityLabel.Parent = panel

local function setStatus(text)
	statusLabel.Text = text
end

local function updateMinigameMarkerVisual()
	lineMarker.Position = UDim2.new(0.5, 0, 1 - math.clamp(displayLinePosition, 0, 1), 0)
end

local function stopMinigameRender()
	if minigameRenderConnection then
		minigameRenderConnection:Disconnect()
		minigameRenderConnection = nil
	end
end

local function startMinigameRender()
	stopMinigameRender()
	minigameRenderConnection = RunService.RenderStepped:Connect(function(deltaTime)
		if not inBiteWindow then
			return
		end

		local nowTs = now()
		local predicted = targetLinePosition + (estimatedLineVelocity * (nowTs - lastServerLineAt))
		predicted = math.clamp(predicted, 0, 1)
		local smoothAlpha = math.clamp(deltaTime * 12, 0, 1)
		displayLinePosition += (predicted - displayLinePosition) * smoothAlpha
		updateMinigameMarkerVisual()

		if biteWindowDuration > 0 and biteWindowStartedAt > 0 then
			local elapsedRatio = math.clamp((nowTs - biteWindowStartedAt) / biteWindowDuration, 0, 1)
			progressFill.Size = UDim2.new(elapsedRatio, 0, 1, 0)
		end

		if (nowTs - lastServerUpdateAt) > 0.75 and not biteCancelSent then
			biteCancelSent = true
			fishingActionRemote:FireServer({ action = "Cancel" })
			setStatus("Bite interrupted, recast")
			subLabel.Text = "Server update stalled; try casting again"
			clearLureVisuals()
			return
		end

		if biteWindowStartedAt > 0 and (nowTs - biteWindowStartedAt) > (biteWindowDuration + 1.5) and not biteCancelSent then
			biteCancelSent = true
			fishingActionRemote:FireServer({ action = "Cancel" })
			setStatus("Bite ended, recast")
			subLabel.Text = "Try another cast"
			clearLureVisuals()
			return
		end
	end)
end

local function setMinigameVisible(visible)
	minigameBack.Visible = visible
	greenZone.Visible = visible
	yellowZone.Visible = visible
	lineMarker.Visible = visible
	minigameHintLabel.Visible = visible
	progressBack.Visible = visible
	progressFill.Visible = visible
end

setMinigameVisible(false)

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

local function findRodTipPart(rodTool)
	if not rodTool then
		return nil
	end

	for _, descendant in ipairs(rodTool:GetDescendants()) do
		if descendant:IsA("BasePart") and CollectionService:HasTag(descendant, TIP_TAG) then
			return descendant
		end
	end

	for _, descendant in ipairs(rodTool:GetDescendants()) do
		if descendant:IsA("BasePart") and string.lower(descendant.Name) == "tip" then
			return descendant
		end
	end

	local handle = rodTool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return handle
	end

	return nil
end

local function getOrCreateTipAttachment(rodTool)
	local tipPart = findRodTipPart(rodTool)
	if not tipPart then
		return nil
	end

	local attachment = tipPart:FindFirstChild("FishingLineStart")
	if attachment and attachment:IsA("Attachment") then
		return attachment
	end

	attachment = Instance.new("Attachment")
	attachment.Name = "FishingLineStart"
	attachment.Parent = tipPart
	return attachment
end

local function getRodCastOrigin(rodTool)
	local tipPart = findRodTipPart(rodTool)
	if tipPart then
		return tipPart.Position
	end
	local root = getRoot()
	if root then
		return root.Position
	end
	return nil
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

local function setRodDurabilityUi(current, maxDurability)
	if typeof(current) ~= "number" or typeof(maxDurability) ~= "number" or maxDurability <= 0 then
		rodDurabilityFill.Size = UDim2.new(1, 0, 1, 0)
		rodDurabilityFill.BackgroundColor3 = Color3.fromRGB(142, 220, 103)
		rodDurabilityLabel.Text = "Rod durability: -"
		return
	end

	local ratio = math.clamp(current / maxDurability, 0, 1)
	rodDurabilityFill.Size = UDim2.new(ratio, 0, 1, 0)
	rodDurabilityFill.BackgroundColor3 = Color3.fromRGB(
		math.floor(230 - (120 * ratio)),
		math.floor(90 + (130 * ratio)),
		math.floor(80 + (23 * ratio))
	)
	rodDurabilityLabel.Text = string.format("Rod durability: %d/%d", math.max(0, math.floor(current + 0.5)), math.max(1, math.floor(maxDurability + 0.5)))
end

local function refreshRodDurabilityFromEquipped()
	local rodTool = getEquippedRod()
	if not rodTool then
		setRodDurabilityUi(nil, nil)
		return
	end
	setRodDurabilityUi(rodTool:GetAttribute("Durability"), rodTool:GetAttribute("MaxDurability"))
end

local function emitSplash(strength)
	if not activeLure then
		return
	end

	local splash = Instance.new("ParticleEmitter")
	splash.Texture = "rbxasset://textures/particles/smoke_main.dds"
	splash.Lifetime = NumberRange.new(0.25, 0.45)
	splash.Speed = NumberRange.new(3, 6 + (strength * 4))
	splash.Rate = 0
	splash.SpreadAngle = Vector2.new(360, 40)
	splash.Rotation = NumberRange.new(0, 360)
	splash.RotSpeed = NumberRange.new(-140, 140)
	splash.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15 + (strength * 0.12)),
		NumberSequenceKeypoint.new(1, 0),
	})
	splash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	splash.Color = ColorSequence.new(Color3.fromRGB(180, 220, 255), Color3.fromRGB(220, 240, 255))
	splash.Parent = activeLure
	splash:Emit(9 + math.floor(strength * 10))
	task.delay(0.5, function()
		if splash.Parent then
			splash:Destroy()
		end
	end)
end

clearLureVisuals = function()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	stopMinigameRender()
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
	hookNoiseStrength = 0
	lastSplashAt = 0
	waitingForBite = false
	inBiteWindow = false
	isHoldingMinigame = false
	setMinigameVisible(false)
	progressFill.Size = UDim2.new(0, 0, 1, 0)
	linePosition = 0
	displayLinePosition = 0
	targetLinePosition = 0
	estimatedLineVelocity = 0
	biteWindowStartedAt = 0
	lastServerUpdateAt = 0
	lastServerLineAt = 0
	biteCancelSent = false
	awaitingMinigameDismiss = false
end

local function refreshHudVisibility()
	local rodTool = getEquippedRod()
	local shouldShow = rodTool ~= nil
	if screenGui.Enabled == shouldShow then
		return
	end

	screenGui.Enabled = shouldShow
	if shouldShow then
		setStatus("Find a fishing area and equip a rod")
		subLabel.Text = "Tap LMB to arm, hold LMB to charge, release to cast"
		refreshRodDurabilityFromEquipped()
	else
		if isCharging or waitingForBite or inBiteWindow or activeLure then
			fishingActionRemote:FireServer({ action = "Cancel" })
		end
		isCharging = false
		chargeBeganAt = nil
		armedUntil = 0
		clearLureVisuals()
		setRodDurabilityUi(nil, nil)
	end
end

local function createLureAndLine(rodTool)
	clearLureVisuals()

	activeRodAttachment = getOrCreateTipAttachment(rodTool)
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
	local arcStrength = 3.5 + (power * 8.5)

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
		if activeLine then
			local apexBlend = math.sin(alpha * math.pi)
			local curve = arcStrength * apexBlend
			activeLine.CurveSize0 = curve
			activeLine.CurveSize1 = -curve * 0.75
		end

		if alpha >= 1 then
			castLandedBasePosition = endPos
			if activeLine then
				activeLine.CurveSize0 = 0
				activeLine.CurveSize1 = 0
			end
			if renderConnection then
				renderConnection:Disconnect()
				renderConnection = nil
			end

			renderConnection = RunService.RenderStepped:Connect(function()
				if not activeLure or not castLandedBasePosition then
					return
				end

				local t = now()
				local amp = 0.14 + (hookNoiseStrength * 0.55)
				local x = math.noise(t * 1.4, bobbleSeed, 0) * amp
				local z = math.noise(bobbleSeed * 0.5, t * 1.2, 0) * amp
				activeLure.Position = Vector3.new(castLandedBasePosition.X + x, castLandedBasePosition.Y, castLandedBasePosition.Z + z)

				if hookNoiseStrength > 0.45 and (t - lastSplashAt) > 0.32 then
					lastSplashAt = t
					emitSplash(hookNoiseStrength)
				end
			end)
		end
	end)
end

local function updateMinigameUi(position, timeLeft, maxTime)
	linePosition = math.clamp(position or linePosition, 0, 1)
	targetLinePosition = linePosition

	if typeof(timeLeft) == "number" and typeof(maxTime) == "number" and maxTime > 0 then
		local elapsedRatio = math.clamp(1 - (timeLeft / maxTime), 0, 1)
		progressFill.Size = UDim2.new(elapsedRatio, 0, 1, 0)
	end
end

local function beginBiteWindow(payload)
	inBiteWindow = true
	waitingForBite = false
	isHoldingMinigame = false
	biteCancelSent = false
	biteWindowStartedAt = now()
	lastServerUpdateAt = biteWindowStartedAt
	lastServerLineAt = biteWindowStartedAt

	biteGreenCenter = payload.greenCenter or biteGreenCenter
	biteGreenSize = payload.greenSize or biteGreenSize
	biteYellowCenter = payload.yellowCenter or biteYellowCenter
	biteYellowSize = payload.yellowSize or biteYellowSize

	greenZone.Size = UDim2.new(1, -10, biteGreenSize, 0)
	greenZone.Position = UDim2.new(0.5, 0, 1 - (biteGreenCenter + (biteGreenSize * 0.5)), 0)
	yellowZone.Size = UDim2.new(1, -10, biteYellowSize, 0)
	yellowZone.Position = UDim2.new(0.5, 0, 1 - (biteYellowCenter + (biteYellowSize * 0.5)), 0)

	setMinigameVisible(true)
	linePosition = math.clamp(payload.linePosition or 0, 0, 1)
	targetLinePosition = linePosition
	displayLinePosition = linePosition
	estimatedLineVelocity = 0
	updateMinigameMarkerVisual()
	progressFill.Size = UDim2.new(0, 0, 1, 0)
	startMinigameRender()

	setStatus("Fish bite! Hold to sweep meter, release to lock")
	subLabel.Text = "Yellow at top = best luck. Green below = normal catch."
	hookNoiseStrength = 0.95
	emitSplash(1)
end

local function endBiteWindow(keepVisible)
	inBiteWindow = false
	isHoldingMinigame = false
	stopMinigameRender()
	awaitingMinigameDismiss = keepVisible == true
	if keepVisible ~= true and not biteCancelSent then
		fishingActionRemote:FireServer({ action = "SetHolding", isHolding = false })
	end
	if keepVisible ~= true then
		setMinigameVisible(false)
	end
	hookNoiseStrength = 0.25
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
		waitingForBite = true
		setStatus("Waiting for a bite...")
		subLabel.Text = "Stay ready. Bite window is short."
		refreshRodDurabilityFromEquipped()
		return
	end

	if action == "BiteStarted" then
		biteWindowDuration = math.max(0.1, payload.duration or FishingConfig.MINIGAME_WINDOW_SECONDS)
		beginBiteWindow(payload)
		return
	end

	if action == "MinigameUpdate" then
		local nowTs = now()
		local incoming = math.clamp(payload.linePosition or linePosition, 0, 1)
		local dt = math.max(1 / 240, nowTs - lastServerLineAt)
		estimatedLineVelocity = math.clamp((incoming - targetLinePosition) / dt, -6, 6)
		linePosition = incoming
		targetLinePosition = incoming
		lastServerLineAt = nowTs
		lastServerUpdateAt = nowTs
		updateMinigameUi(payload.linePosition, payload.timeLeft, biteWindowDuration)
		if typeof(payload.timeLeft) == "number" then
			setStatus(string.format("Control the line (%.1fs)", math.max(0, payload.timeLeft)))
		end
		return
	end

	if action == "CatchResolved" then
		endBiteWindow(true)
		local zone = payload.zone == "yellow" and "YELLOW" or "GREEN"
		local sizeLabel = payload.sizeLabel or "Small"
		setStatus(string.format("%s hit! Caught %s %s (+%d XP)", zone, sizeLabel, payload.fishName or "fish", payload.xp or 0))
		subLabel.Text = "Minigame frozen for screenshot. Click LMB once to close it."
		hookNoiseStrength = 0.6
		emitSplash(0.8)
		return
	end

	if action == "InventoryFull" then
		endBiteWindow(true)
		setStatus("Inventory full. Free a slot before fishing more")
		subLabel.Text = "Minigame frozen for screenshot. Click LMB once to close it."
		return
	end

	if action == "Escaped" then
		endBiteWindow(true)
		setStatus(payload.reason or "The fish escaped")
		subLabel.Text = "Minigame frozen for screenshot. Click LMB once to close it."
		return
	end

	if action == "RodDurability" then
		if typeof(payload.durability) == "number" and typeof(payload.maxDurability) == "number" then
			setRodDurabilityUi(payload.durability, payload.maxDurability)
		end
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

	if awaitingMinigameDismiss then
		clearLureVisuals()
		setStatus("Find a fishing area and equip a rod")
		subLabel.Text = "Tap LMB to arm, hold LMB to charge, release to cast"
		return
	end

	local rodTool, rodItemId = getEquippedRod()
	if not rodTool or not rodItemId then
		setStatus("Equip a fishing rod to fish")
		return
	end

	if inBiteWindow then
		if not isHoldingMinigame then
			isHoldingMinigame = true
			setStatus("Meter moving... release in green/yellow")
			fishingActionRemote:FireServer({ action = "SetHolding", isHolding = true })
		end
		return
	end

	if waitingForBite then
		setStatus("Wait for the bite")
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

	if inBiteWindow then
		if isHoldingMinigame then
			isHoldingMinigame = false
			setStatus("Checking catch...")
			local markerSize = FishingConfig.DEFAULT_MARKER_NORMALIZED_SIZE
			if minigameBack.AbsoluteSize.Y > 0 then
				markerSize = math.clamp(lineMarker.AbsoluteSize.Y / minigameBack.AbsoluteSize.Y, 0.001, 0.25)
			end
			fishingActionRemote:FireServer({
				action = "SetHolding",
				isHolding = false,
				releasePosition = math.clamp(displayLinePosition, 0, 1),
				markerSize = markerSize,
			})
		end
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
	refreshRodDurabilityFromEquipped()

	local area = nearestValidArea()
	if not area then
		setStatus("No valid fishing area nearby")
		return
	end

	local power = math.clamp(held / FishingConfig.MAX_CHARGE_TIME, 0.1, 1)
	local castOrigin = getRodCastOrigin(rodTool)
	if not castOrigin then
		return
	end

	local root = getRoot()
	local fallbackDirection = root and root.CFrame.LookVector or Vector3.new(0, 0, -1)
	local desired = mouse.Hit and mouse.Hit.Position or (castOrigin + fallbackDirection * 30)
	if not withinArea(area, desired) then
		desired = clampToAreaSurface(area, desired)
	end

	local targetPosition = clampToAreaSurface(area, desired)
	if (targetPosition - castOrigin).Magnitude > FishingConfig.MAX_CAST_DISTANCE then
		targetPosition = castOrigin + (targetPosition - castOrigin).Unit * FishingConfig.MAX_CAST_DISTANCE
		targetPosition = clampToAreaSurface(area, targetPosition)
	end

	armedUntil = 0
	waitingForBite = true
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
	refreshHudVisibility()
end)

local function wireCharacterHudUpdates(character)
	if not character then
		return
	end
	character.ChildAdded:Connect(refreshHudVisibility)
	character.ChildRemoved:Connect(refreshHudVisibility)
	refreshHudVisibility()
end

localPlayer.CharacterAdded:Connect(function(character)
	wireCharacterHudUpdates(character)
end)

if localPlayer.Character then
	wireCharacterHudUpdates(localPlayer.Character)
else
	refreshHudVisibility()
end
