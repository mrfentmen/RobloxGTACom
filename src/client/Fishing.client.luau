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
local isMobileDevice = UserInputService.TouchEnabled
	and not UserInputService.KeyboardEnabled
	and not UserInputService.GamepadEnabled

local fishingRemoteFolder = ReplicatedStorage:WaitForChild(FishingRemotes.FolderName)
local fishingActionRemote = fishingRemoteFolder:WaitForChild(FishingRemotes.Action)
local fishingUpdatedRemote = fishingRemoteFolder:WaitForChild(FishingRemotes.Updated)

local jobRemoteFolder = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local getJobSnapshotRemote = jobRemoteFolder:WaitForChild(JobRemotes.GetSnapshot)
local jobUpdatedRemote = jobRemoteFolder:WaitForChild(JobRemotes.Updated)

local fishingLevel = 1
local waitingForBite = false
local inBiteWindow = false
local claimWindowOpen = false

local activeLure = nil
local activeHookAttachment = nil
local activeRodAttachment = nil
local activeLine = nil
local castLandedBasePosition = nil
local hookNoiseStrength = 0
local lastSplashAt = 0
local bobbleSeed = math.random(1000, 9000)
local renderConnection = nil
local meterUpdateConnection = nil

local isHoldingLmb = false
local fillPosition = 0
local fillSpeed = 0.5
local fillSpeedCurrent = 0.5
local fillSpeedTarget = 0.5
local nextFillSpeedRetargetAt = 0
local fillDirection = 1
local inPullWindow = false
local lockedZone = nil
local lockedPosition = nil
local waitingForPullPrompt = false
local pullPromptToken = 0

local biteGreenCenter = 0.72
local biteGreenSize = 0.3
local biteYellowCenter = 0.95
local biteYellowSize = 0.1

local TIP_TAG = "tip"
local clearLureVisuals

local taggedGui = nil
local rootFrame = nil
local pullButton = nil
local statusLabel = nil
local fishingMeter = nil
local meterBg = nil
local failZone = nil
local successZone = nil
local successLuckZone = nil
local winFill = nil
local greenZoneVisual = nil
local luckZoneVisual = nil

local claimPanel = nil
local claimLabel = nil
local claimAmountLabel = nil
local claimButton = nil
local claimCashIcon = nil
local claimFishIcon = nil
local claimButtonConnection = nil
local pullButtonConnection = nil
local mobileFishButton = nil
local boundMobileFishButton = nil

local function now()
return os.clock()
end

local ZONE_EPSILON = 1e-3

local function isInZone(position, center, size)
local safePosition = math.clamp(position or 0, 0, 1)
local safeCenter = center or 0.5
local half = math.max(0, size or 0) * 0.5
local minBound = math.max(0, safeCenter - half) - ZONE_EPSILON
local maxBound = math.min(1, safeCenter + half) + ZONE_EPSILON
return safePosition >= minBound and safePosition <= maxBound
end

local DEBUG_FISHING_PULL = false
local DEBUG_FISHING_TOUCH = true

local touchDebugConnections = {}
local activeTouchPairs = setmetatable({}, { __mode = "k" })

local function debugPull(...)
if not DEBUG_FISHING_PULL then
return
end
warn("[FishingClient]", ...)
end

local function debugTouch(...)
	if not DEBUG_FISHING_TOUCH then
		return
	end
	warn("[FishingTouch]", ...)
end

local function isFishingAreaPart(part)
	if not part or not part:IsA("BasePart") then
		return false
	end
	if CollectionService:HasTag(part, FishingConfig.Tags.Area) then
		return true
	end
	if part:GetAttribute("IsFishingArea") == true then
		return true
	end
	local lowered = string.lower(part.Name)
	return lowered == "fishingarea" or string.find(lowered, "fishing_area", 1, true) ~= nil
end

local function disconnectTouchDebugConnections()
	for _, connection in ipairs(touchDebugConnections) do
		connection:Disconnect()
	end
	table.clear(touchDebugConnections)
	activeTouchPairs = setmetatable({}, { __mode = "k" })
end

local function connectBodyPartTouchDebug(bodyPart)
	if not bodyPart or not bodyPart:IsA("BasePart") then
		return
	end

	table.insert(touchDebugConnections, bodyPart.Touched:Connect(function(other)
		if not isFishingAreaPart(other) then
			return
		end
		local touchedAreas = activeTouchPairs[bodyPart]
		if not touchedAreas then
			touchedAreas = setmetatable({}, { __mode = "k" })
			activeTouchPairs[bodyPart] = touchedAreas
		end
		if touchedAreas[other] then
			return
		end
		touchedAreas[other] = true
		debugTouch("ENTER", bodyPart:GetFullName(), "->", other:GetFullName(), "CanTouch=", tostring(other.CanTouch), "CanCollide=", tostring(other.CanCollide), "CanQuery=", tostring(other.CanQuery))
	end))

	table.insert(touchDebugConnections, bodyPart.TouchEnded:Connect(function(other)
		if not isFishingAreaPart(other) then
			return
		end
		local touchedAreas = activeTouchPairs[bodyPart]
		if touchedAreas and touchedAreas[other] then
			touchedAreas[other] = nil
			debugTouch("EXIT", bodyPart:GetFullName(), "->", other:GetFullName())
		end
	end))
end

local function wireCharacterTouchDebug(character)
	disconnectTouchDebugConnections()
	if not character then
		return
	end

	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("BasePart") then
			connectBodyPartTouchDebug(desc)
		end
	end

	table.insert(touchDebugConnections, character.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			connectBodyPartTouchDebug(desc)
		end
	end))
end

local function isTextGuiObject(gui)
return gui and (gui:IsA("TextLabel") or gui:IsA("TextButton") or gui:IsA("TextBox"))
end

local function findAnyDescendantByNames(root, names)
if not root then
return nil
end

for _, name in ipairs(names) do
local direct = root:FindFirstChild(name)
if direct then
return direct
end
end

for _, descendant in ipairs(root:GetDescendants()) do
for _, name in ipairs(names) do
if descendant.Name == name then
return descendant
end
end
end

return nil
end

local function setGuiEnabled(enabled)
if taggedGui and taggedGui:IsA("ScreenGui") then
taggedGui.Enabled = enabled
elseif rootFrame and rootFrame:IsA("GuiObject") then
rootFrame.Visible = enabled
end
end

local function setStatus(text)
if isTextGuiObject(statusLabel) then
statusLabel.Text = tostring(text or "")
end
end

local function findMobileFishButton()
	if not isMobileDevice then
		return nil
	end

	local guiHud = playerGui:FindFirstChild("GUIHUD")
	if not guiHud then
		return nil
	end

	local mobileRoot = guiHud:FindFirstChild("MobileBottomRight", true)
	if not mobileRoot then
		return nil
	end

	local fireContainer = mobileRoot:FindFirstChild("Fire", true)
	if not fireContainer then
		return nil
	end

	if fireContainer:IsA("GuiButton") then
		return fireContainer
	end

	return fireContainer:FindFirstChildWhichIsA("GuiButton", true)
end

local setClaimWindowVisible

local function setClaimPanelEnabled(panel, enabled)
if not panel then
return
end
if panel:IsA("ScreenGui") then
panel.Enabled = enabled
elseif panel:IsA("GuiObject") then
panel.Visible = enabled
end
end

local function ensureClaimPanel()
local resolved = nil
for _, tagged in ipairs(CollectionService:GetTagged("ClaimRewards")) do
if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("Frame")) then
resolved = tagged
break
end
end

if not resolved then
local byName = playerGui:FindFirstChild("ClaimRewards")
if byName and (byName:IsA("ScreenGui") or byName:IsA("Frame")) then
resolved = byName
end
end

if not resolved then
claimPanel = nil
claimLabel = nil
claimAmountLabel = nil
claimButton = nil
claimCashIcon = nil
claimFishIcon = nil
return
end

local previousButton = claimButton
claimPanel = resolved
claimAmountLabel = findAnyDescendantByNames(resolved, { "RewardsAmount" })
claimLabel = claimAmountLabel or findAnyDescendantByNames(resolved, { "Rewards" })
claimButton = findAnyDescendantByNames(resolved, { "ClaimButton", "ClaimRewardButton" })
claimCashIcon = findAnyDescendantByNames(resolved, { "CashIcon" })
claimFishIcon = findAnyDescendantByNames(resolved, { "FishIcon" })

if claimButton ~= previousButton then
if claimButtonConnection then
claimButtonConnection:Disconnect()
claimButtonConnection = nil
end

if claimButton then
local function onClaimClicked()
if not claimWindowOpen then
return
end
claimWindowOpen = false
setClaimWindowVisible(false)
debugPull("Claim clicked", "sending Claim")
fishingActionRemote:FireServer({ action = "Claim" })
end

if claimButton:IsA("GuiButton") then
claimButtonConnection = claimButton.Activated:Connect(onClaimClicked)
else
claimButton.Active = true
claimButtonConnection = claimButton.InputBegan:Connect(function(input)
if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
onClaimClicked()
end
end)
end
end
end
end

setClaimWindowVisible = function(visible)
ensureClaimPanel()
setClaimPanelEnabled(claimPanel, visible)

if claimCashIcon and claimCashIcon:IsA("GuiObject") then
claimCashIcon.Visible = not visible
end
if claimFishIcon and claimFishIcon:IsA("GuiObject") then
claimFishIcon.Visible = visible
end

if claimButton then
if claimButton:IsA("GuiButton") then
claimButton.Active = visible
claimButton.AutoButtonColor = visible
end
if isTextGuiObject(claimButton) then
claimButton.Text = "Claim"
end
end
end

local function updateWinFillVisual()
if not winFill or not winFill:IsA("GuiObject") then
return
end
local clamped = math.clamp(fillPosition, 0, 1)
winFill.AnchorPoint = Vector2.new(0, 1)
winFill.Position = UDim2.new(0, 0, 1, 0)
winFill.Size = UDim2.new(1, 0, clamped, 0)
end

local function applyZoneVisual(zoneGui, center, size)
if not zoneGui or not zoneGui:IsA("GuiObject") then
return
end
local clampedSize = math.clamp(size or 0.2, 0.02, 1)
local top = 1 - math.clamp((center or 0.5) + (clampedSize * 0.5), 0, 1)
zoneGui.AnchorPoint = Vector2.new(0, 0)
zoneGui.Position = UDim2.new(0, 0, top, 0)
zoneGui.Size = UDim2.new(1, 0, clampedSize, 0)
end

local function stopFillLoop()
if meterUpdateConnection then
meterUpdateConnection:Disconnect()
meterUpdateConnection = nil
end
end

local function flashResultFrame(frame, duration)
if not frame or not frame:IsA("GuiObject") then
return
end
frame.Visible = true
task.delay(duration or 2, function()
if frame then
frame.Visible = false
end
end)
end

local function setMinigameVisible(visible)
if fishingMeter and fishingMeter:IsA("GuiObject") then
fishingMeter.Visible = visible
end
if meterBg and meterBg:IsA("GuiObject") then
meterBg.Visible = visible
end
if winFill and winFill:IsA("GuiObject") then
winFill.Visible = visible
end
if greenZoneVisual and greenZoneVisual:IsA("GuiObject") then
greenZoneVisual.Visible = visible
end
if luckZoneVisual and luckZoneVisual:IsA("GuiObject") then
luckZoneVisual.Visible = visible
end
if not visible then
if failZone and failZone:IsA("GuiObject") then failZone.Visible = false end
if successZone and successZone:IsA("GuiObject") then successZone.Visible = false end
if successLuckZone and successLuckZone:IsA("GuiObject") then successLuckZone.Visible = false end
if pullButton and pullButton:IsA("GuiObject") then pullButton.Visible = false end
setClaimWindowVisible(false)
end
end

local function startFillLoop()
stopFillLoop()
meterUpdateConnection = RunService.RenderStepped:Connect(function(deltaTime)
if not inBiteWindow then
return
end
if isHoldingLmb then
local timestamp = now()
if timestamp >= nextFillSpeedRetargetAt then
local minSpeed = math.max(0.4, FishingConfig.MINIGAME_FILL_SPEED_MIN * 0.72)
local maxSpeed = math.max(minSpeed + 0.2, FishingConfig.MINIGAME_FILL_SPEED_MAX * 0.88)
fillSpeedTarget = math.clamp(fillSpeed * (0.8 + (math.random() * 0.45)), minSpeed, maxSpeed)
nextFillSpeedRetargetAt = timestamp + (0.14 + (math.random() * 0.28))
end

local smoothingAlpha = math.clamp(deltaTime * 6.5, 0, 1)
fillSpeedCurrent += (fillSpeedTarget - fillSpeedCurrent) * smoothingAlpha
fillPosition += fillSpeedCurrent * deltaTime * fillDirection
if fillPosition >= 1 then
fillPosition = 1
fillDirection = -1
elseif fillPosition <= 0 then
fillPosition = 0
fillDirection = 1
end
updateWinFillVisual()
end
end)
end

local function resolveFishingMiniGameGui()
local resolvedRoot = nil
for _, tagged in ipairs(CollectionService:GetTagged("FishingMiniGame")) do
if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("Frame")) then
resolvedRoot = tagged
break
end
end

if not resolvedRoot then
local named = playerGui:FindFirstChild("FishingMiniGame", true)
if named and (named:IsA("ScreenGui") or named:IsA("Frame")) then
resolvedRoot = named
end
end

if not resolvedRoot then
return false
end

taggedGui = resolvedRoot
rootFrame = resolvedRoot:IsA("ScreenGui") and findAnyDescendantByNames(resolvedRoot, { "Frame" }) or resolvedRoot
if not rootFrame then
rootFrame = resolvedRoot
end

pullButton = findAnyDescendantByNames(resolvedRoot, { "Pull", "PullButton" })
statusLabel = findAnyDescendantByNames(resolvedRoot, { "Status", "StatusLabel", "Description" })
fishingMeter = findAnyDescendantByNames(resolvedRoot, { "FishingMeter" })
meterBg = findAnyDescendantByNames(resolvedRoot, { "BG" })
failZone = findAnyDescendantByNames(resolvedRoot, { "Fail" })
successZone = findAnyDescendantByNames(resolvedRoot, { "Success" })
successLuckZone = findAnyDescendantByNames(resolvedRoot, { "SuccessLuckX" })
winFill = findAnyDescendantByNames(resolvedRoot, { "WinFill" })
greenZoneVisual = findAnyDescendantByNames(resolvedRoot, { "FishingMeterGreenZone" })
luckZoneVisual = findAnyDescendantByNames(resolvedRoot, { "FishingMeterLuckZone" })

if pullButtonConnection then
pullButtonConnection:Disconnect()
pullButtonConnection = nil
end

if pullButton and pullButton:IsA("GuiButton") then
pullButton.Visible = false
pullButton.Active = false
pullButton.AutoButtonColor = false
pullButtonConnection = pullButton.Activated:Connect(function()
if not inPullWindow then
debugPull("Pull click ignored", "inPullWindow=false", "inBiteWindow=", inBiteWindow, "fillPosition=", string.format("%.3f", fillPosition))
return
end
debugPull("Pull clicked", "position=", string.format("%.3f", fillPosition), "lockedZone=", tostring(lockedZone))
inPullWindow = false
inBiteWindow = false
pullButton.Active = false
pullButton.AutoButtonColor = false
pullButton.Visible = false
stopFillLoop()
local submittedPosition = lockedPosition or fillPosition
debugPull("Submitting pull position", string.format("%.3f", submittedPosition), "lockedPosition=", tostring(lockedPosition))
fishingActionRemote:FireServer({ action = "Pull", position = submittedPosition, zone = lockedZone })
end)
end

setGuiEnabled(false)
setMinigameVisible(false)
setStatus("Click water in fishing area to cast")
return true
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

local function horizontalDistanceToArea(areaPart, worldPosition)
	local localPoint = areaPart.CFrame:PointToObjectSpace(worldPosition)
	local half = areaPart.Size * 0.5
	local dx = math.max(0, math.abs(localPoint.X) - half.X)
	local dz = math.max(0, math.abs(localPoint.Z) - half.Z)
	return math.sqrt((dx * dx) + (dz * dz))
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
local distance = horizontalDistanceToArea(item, root.Position)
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
half.Y + 0.05,
math.clamp(localPoint.Z, -half.Z, half.Z)
)
return areaPart.CFrame:PointToWorldSpace(clamped)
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
stopFillLoop()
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
inPullWindow = false
waitingForPullPrompt = false
isHoldingLmb = false
lockedZone = nil
lockedPosition = nil
pullPromptToken += 1
claimWindowOpen = false
setMinigameVisible(false)
setClaimWindowVisible(false)
fillPosition = 0
fillDirection = 1
end

local function refreshHudVisibility()
local rodTool = getEquippedRod()
local shouldShow = rodTool ~= nil and taggedGui ~= nil
setGuiEnabled(shouldShow)
if shouldShow then
setStatus("Click water in fishing area to cast")
else
if waitingForBite or inBiteWindow or claimWindowOpen or activeLure then
fishingActionRemote:FireServer({ action = "Cancel" })
end
clearLureVisuals()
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

local function beginBiteWindow(payload)
local randomSource = Random.new(math.floor(now() * 1000) + localPlayer.UserId)
local zones = FishingConfig.buildBiteZones(randomSource)

inBiteWindow = true
waitingForBite = false
claimWindowOpen = false
isHoldingLmb = false
fillPosition = 0
lockedPosition = nil
fillSpeed = math.max(0.1, payload.fillSpeed or 1.05)
fillSpeedCurrent = fillSpeed
fillSpeedTarget = fillSpeed
nextFillSpeedRetargetAt = 0
fillDirection = 1
inPullWindow = false
waitingForPullPrompt = false
lockedZone = nil

biteGreenCenter = zones.greenCenter or biteGreenCenter
biteGreenSize = zones.greenSize or biteGreenSize
biteYellowCenter = zones.yellowCenter or biteYellowCenter
biteYellowSize = zones.yellowSize or biteYellowSize

applyZoneVisual(greenZoneVisual, biteGreenCenter, biteGreenSize)
applyZoneVisual(luckZoneVisual, biteYellowCenter, biteYellowSize)

updateWinFillVisual()
setMinigameVisible(true)
if pullButton and pullButton:IsA("GuiButton") then
pullButton.Visible = false
pullButton.Active = false
pullButton.AutoButtonColor = false
end

setStatus("Fish bite! Hold LMB to fill the meter, release to lock")
hookNoiseStrength = 0.95
emitSplash(1)
startFillLoop()
end

local function openClaimWindow(payload)
claimWindowOpen = true
if pullButton and pullButton:IsA("GuiObject") then
pullButton.Visible = false
end
setClaimWindowVisible(true)
local fishText = tostring(payload.fishName or "Fish")
if claimAmountLabel and isTextGuiObject(claimAmountLabel) then
claimAmountLabel.Text = fishText
end
if claimLabel and claimLabel ~= claimAmountLabel and isTextGuiObject(claimLabel) then
claimLabel.Text = fishText
end
if claimButton then
if claimButton:IsA("GuiButton") then
	claimButton.Active = true
	claimButton.AutoButtonColor = true
end
if isTextGuiObject(claimButton) then
claimButton.Text = "Claim"
end
end
debugPull("Claim window opened", "fish=", tostring(payload.fishName), "size=", tostring(payload.sizeLabel), "zone=", tostring(payload.zone))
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

if not resolveFishingMiniGameGui() then
-- FishingMiniGame GUI may not be in PlayerGui yet at startup; the
-- GetInstanceAddedSignal and DescendantAdded connections below will
-- pick it up once it appears. No action needed here.
end

CollectionService:GetInstanceAddedSignal("FishingMiniGame"):Connect(function(instance)
if instance:IsDescendantOf(playerGui) and (instance:IsA("ScreenGui") or instance:IsA("Frame")) then
if resolveFishingMiniGameGui() then
refreshHudVisibility()
end
end
end)

playerGui.DescendantAdded:Connect(function(instance)
if instance.Name == "FishingMiniGame" and (instance:IsA("ScreenGui") or instance:IsA("Frame")) then
if resolveFishingMiniGameGui() then
refreshHudVisibility()
end
end
end)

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
return
end

if action == "BiteStarted" then
beginBiteWindow(payload)
return
end

if action == "PullSuccess" then
debugPull("PullSuccess received", "serverZone=", tostring(payload.zone), "clientLockedZone=", tostring(lockedZone), "fish=", tostring(payload.fishName), "size=", tostring(payload.sizeLabel))
inBiteWindow = false
inPullWindow = false
isHoldingLmb = false
stopFillLoop()
if lockedZone == "yellow" then
flashResultFrame(successLuckZone, 2)
else
flashResultFrame(successZone, 2)
end
setStatus(string.format("Locked in: %s %s!", payload.sizeLabel or "Small", payload.fishName or "Fish"))
hookNoiseStrength = 0.6
emitSplash(0.8)
task.delay(2, function()
openClaimWindow(payload)
end)
return
end

if action == "CatchResolved" then
claimWindowOpen = false
setClaimWindowVisible(false)
setStatus(string.format("Caught %s %s (+%d XP)", payload.sizeLabel or "Small", payload.fishName or "Fish", payload.xp or 0))
clearLureVisuals()
return
end

if action == "InventoryFull" then
claimWindowOpen = false
setClaimWindowVisible(false)
setStatus("Inventory full")
clearLureVisuals()
return
end

if action == "Escaped" then
debugPull("Escaped received", "reason=", tostring(payload.reason), "lockedZone=", tostring(lockedZone), "fillPosition=", string.format("%.3f", fillPosition))
inBiteWindow = false
inPullWindow = false
waitingForPullPrompt = false
isHoldingLmb = false
stopFillLoop()
pullPromptToken += 1
claimWindowOpen = false
setClaimWindowVisible(false)
flashResultFrame(failZone, 2)
setStatus(payload.reason or "The fish escaped")
task.delay(2, clearLureVisuals)
return
end
end)

local function requestCastFromCurrentRod()
	if claimWindowOpen then
		return
	end

	if inBiteWindow then
		isHoldingLmb = true
		return
	end

	if waitingForBite then
		setStatus("Wait for the bite")
		return
	end

	local rodTool, rodItemId = getEquippedRod()
	if not rodTool or not rodItemId then
		setStatus("Equip a fishing rod")
		return
	end

	local area = nearestValidArea()
	if not area then
		setStatus("Move closer to a fishing area")
		return
	end

	local castOrigin = getRodCastOrigin(rodTool)
	if not castOrigin then
		return
	end

	local root = getRoot()
	local fallbackDirection = root and root.CFrame.LookVector or Vector3.new(0, 0, -1)
	local desired = mouse.Hit and mouse.Hit.Position or (castOrigin + fallbackDirection * 30)
	local targetPosition = desired
	if withinArea(area, targetPosition) then
		local localPoint = area.CFrame:PointToObjectSpace(targetPosition)
		local half = area.Size * 0.5
		targetPosition = area.CFrame:PointToWorldSpace(Vector3.new(localPoint.X, half.Y + 0.05, localPoint.Z))
	else
		targetPosition = clampToAreaSurface(area, targetPosition)
	end

	local toTarget = targetPosition - castOrigin
	local horizontal = Vector3.new(toTarget.X, 0, toTarget.Z)
	if horizontal.Magnitude > FishingConfig.MAX_CAST_DISTANCE then
		local fallbackHorizontal = Vector3.new(fallbackDirection.X, 0, fallbackDirection.Z)
		local direction = horizontal.Magnitude > 0.001 and horizontal.Unit
			or (fallbackHorizontal.Magnitude > 0.001 and fallbackHorizontal.Unit or Vector3.new(0, 0, -1))
		targetPosition = Vector3.new(
			castOrigin.X + direction.X * FishingConfig.MAX_CAST_DISTANCE,
			targetPosition.Y,
			castOrigin.Z + direction.Z * FishingConfig.MAX_CAST_DISTANCE
		)
		targetPosition = clampToAreaSurface(area, targetPosition)
	end

	waitingForBite = true
	setStatus("Cast sent...")
	animateCast(1, targetPosition)
	fishingActionRemote:FireServer({
		action = "Cast",
		power = 1,
		targetPosition = targetPosition,
	})
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
if gameProcessed then
return
end
if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
return
end

if isMobileDevice then
	return
end

requestCastFromCurrentRod()
end)

RunService.Heartbeat:Connect(function()
	if not isMobileDevice then
		return
	end

	local button = findMobileFishButton()
	mobileFishButton = button
	if not button or boundMobileFishButton == button then
		return
	end
	boundMobileFishButton = button

	button.Activated:Connect(function()
		requestCastFromCurrentRod()
	end)
	button.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if inBiteWindow then
			isHoldingLmb = true
		end
	end)
	button.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if not inBiteWindow or not isHoldingLmb then
			return
		end
		isHoldingLmb = false
		local locked = fillPosition
		lockedPosition = locked
		lockedZone = isInZone(locked, biteGreenCenter, biteGreenSize) and "green"
			or (isInZone(locked, biteYellowCenter, biteYellowSize) and "yellow" or "miss")
		waitingForPullPrompt = false
		inPullWindow = true
		pullPromptToken += 1
		setStatus("Resolving catch...")
		local submittedPosition = locked
		fishingActionRemote:FireServer({ action = "Pull", position = submittedPosition, zone = lockedZone })
		setMeterVisible(false)
	end)
end)

UserInputService.InputEnded:Connect(function(input, gameProcessed)
if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
return
end
if not inBiteWindow or not isHoldingLmb then
return
end
isHoldingLmb = false
local locked = fillPosition
lockedPosition = locked
local hitYellow = isInZone(locked, biteYellowCenter, biteYellowSize)
local hitGreen = isInZone(locked, biteGreenCenter, biteGreenSize)
if hitYellow then
lockedZone = "yellow"
elseif hitGreen then
lockedZone = "green"
else
lockedZone = nil
end
debugPull("Released LMB", "locked=", string.format("%.3f", locked), "yellowCenter=", string.format("%.3f", biteYellowCenter), "yellowHalf=", string.format("%.3f", biteYellowSize * 0.5), "greenCenter=", string.format("%.3f", biteGreenCenter), "greenHalf=", string.format("%.3f", biteGreenSize * 0.5), "lockedZone=", tostring(lockedZone))
if lockedZone then
inBiteWindow = false
inPullWindow = false
waitingForPullPrompt = true
stopFillLoop()
if pullButton and pullButton:IsA("GuiButton") then
pullButton.Visible = false
pullButton.Active = false
pullButton.AutoButtonColor = false
end
setStatus("Get ready...")

pullPromptToken += 1
local myToken = pullPromptToken
local promptDelay = 2 + (math.random() * 1)
local promptWindow = math.max(0.75, FishingConfig.PULL_WINDOW_SECONDS or 2)
task.delay(promptDelay, function()
if not waitingForPullPrompt or myToken ~= pullPromptToken then
return
end
waitingForPullPrompt = false
inPullWindow = true
if pullButton and pullButton:IsA("GuiButton") then
pullButton.Visible = true
pullButton.Active = true
pullButton.AutoButtonColor = true
end
debugPull("Opening pull window", "lockedZone=", tostring(lockedZone), "position=", string.format("%.3f", locked), "delay=", string.format("%.2f", promptDelay))
setStatus("Press Pull!")

task.delay(promptWindow, function()
if not inPullWindow or myToken ~= pullPromptToken then
return
end
inPullWindow = false
if pullButton and pullButton:IsA("GuiButton") then
pullButton.Visible = false
pullButton.Active = false
pullButton.AutoButtonColor = false
end
flashResultFrame(failZone, 2)
setStatus("Too slow")
fishingActionRemote:FireServer({ action = "Cancel" })
task.delay(2, function()
setMinigameVisible(false)
end)
end)
end)
else
inBiteWindow = false
inPullWindow = false
waitingForPullPrompt = false
stopFillLoop()
flashResultFrame(failZone, 2)
debugPull("Missed zone on release", "position=", string.format("%.3f", locked), "sending Cancel")
setStatus("Missed!")
fishingActionRemote:FireServer({ action = "Cancel" })
task.delay(2, function()
setMinigameVisible(false)
end)
end
end)

localPlayer.CharacterRemoving:Connect(function()
	disconnectTouchDebugConnections()
clearLureVisuals()
refreshHudVisibility()
end)

local function wireCharacterHudUpdates(character)
if not character then
return
end
wireCharacterTouchDebug(character)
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
-- Fishing area parts must have CanQuery = true so mouse.Hit raycasts land on them.
-- CanCollide can be false (lets players swim through) without affecting clickability,
-- but some Studio workflows also zero out CanQuery — this corrects that.
local function ensureFishingAreaQueryable(part)
	if part:IsA("BasePart") and not part.CanQuery then
		part.CanQuery = true
	end
end
for _, area in ipairs(CollectionService:GetTagged(FishingConfig.Tags.Area)) do
	ensureFishingAreaQueryable(area)
end
CollectionService:GetInstanceAddedSignal(FishingConfig.Tags.Area):Connect(ensureFishingAreaQueryable)