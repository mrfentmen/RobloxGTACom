local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local BurglaryRemotes = require(ReplicatedStorage.Shared.BurglaryRemotes)
local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local burglaryFolder = ReplicatedStorage:WaitForChild(BurglaryRemotes.FolderName)
local burglaryActionRemote = burglaryFolder:WaitForChild(BurglaryRemotes.Action)
local burglaryUpdatedRemote = burglaryFolder:WaitForChild(BurglaryRemotes.Updated)

local TAG_MINIGAME = "StealingMiniGame"
local TAG_CLAIM    = "ClaimRewards"
local TAG_CLAIM_AMOUNT = "RewardsAmount"
local TAG_CLAIM_BUTTON = "ClaimButton"
local TAG_CLAIM_BUTTON_ALT = "ClaimRewardButton"

-- Phase enum: idle -> playing -> claiming -> idle
local clientPhase = "idle"

-- UI refs (resolved once on GUI load)
local refs = {
gui = nil, root = nil, theftMeter = nil, meterBg = nil,
fail = nil, success = nil, successLuck = nil,
winFill = nil, greenZone = nil, luckZone = nil,
stealButton = nil, statusLabel = nil,
winFillOriginalSize = nil,
winFillOriginalPos = nil,
}
local claimRefs = {
panel = nil, amountLabel = nil, claimButton = nil,
}
local claimButtonConnection = nil
local stealButtonConnection = nil

-- Minigame state (only used while phase == "playing")
local linePosition = 0.5
local displayLine = 0.5
local lineDirection = 1
local lineSpeed = 1
local minigameEndsAt = 0
local actionType = BurglaryConfig.ActionType.House
local greenCenter = 0.5
local greenSize = 0.2
local yellowCenter = 0.5
local yellowSize = 0.08
local minigameStartedAt = 0
local stopInputUnlockAt = 0
local pendingMoney = 0
local inputSent = false
local canSteal = false
local stealPromptToken = 0
local debugConfig = typeof(BurglaryConfig.Debug) == "table" and BurglaryConfig.Debug or {}
local minigameConfig = typeof(BurglaryConfig.Minigame) == "table" and BurglaryConfig.Minigame or {}
local syncTraceEnabled = RunService:IsStudio() and debugConfig.syncTrace == true
local trackEnabled = RunService:IsStudio() and debugConfig.continuousTrack == true
local judgeEnabled = RunService:IsStudio() and debugConfig.judgeVerbose == true
local lastRenderTrackAt = 0

-- Fade overlay
local fadeGui = nil
local fadeFrame = nil

-- ─── Helpers ──────────────────────────────────────────────────────────────────

local function findDescendant(root, names)
if not root then return nil end
for _, name in ipairs(names) do
local found = root:FindFirstChild(name, true)
if found then return found end
end
return nil
end

local function syncLog(...)
if syncTraceEnabled then
print(...)
end
end

local function trackLog(...)
if trackEnabled then
print(...)
end
end

local function judgeLog(...)
if judgeEnabled then
print(...)
end
end

local function setMainVisible(visible)
if refs.root and refs.root:IsA("GuiObject") then
refs.root.Visible = visible
elseif refs.gui then
refs.gui.Enabled = visible
end
end

local function setStatus(text)
if refs.statusLabel then
refs.statusLabel.Text = text or ""
end
end

local function showOnlyResult(which)
-- which: nil | "fail" | "success" | "luck"
if refs.fail then refs.fail.Visible = (which == "fail") end
if refs.success then refs.success.Visible = (which == "success") end
if refs.successLuck then refs.successLuck.Visible = (which == "luck") end
end

local function setStealButtonVisible(visible)
if refs.stealButton then
refs.stealButton.Visible = visible
if refs.stealButton:IsA("GuiObject") then
refs.stealButton.Active = visible
end
end
end

local function applyZoneVisual(frame, center, size)
if not frame or not frame:IsA("GuiObject") then return end
local clampedSize = math.clamp(size or 0.1, 0.01, 1)
local anchorX = frame.AnchorPoint.X
local positionX = center - ((0.5 - anchorX) * clampedSize)
frame.Position = UDim2.new(positionX, 0, frame.Position.Y.Scale, frame.Position.Y.Offset)
frame.Size = UDim2.new(clampedSize, 0, frame.Size.Y.Scale, frame.Size.Y.Offset)
end

local function updateMarkerVisual(pos)
if not refs.winFill or not refs.meterBg then return end
local clamped = math.clamp(pos, 0, 1)
if refs.winFillOriginalSize then
local size = refs.winFillOriginalSize
local posYScale = refs.winFillOriginalPos and refs.winFillOriginalPos.Y.Scale or 0
local posYOffset = refs.winFillOriginalPos and refs.winFillOriginalPos.Y.Offset or 0
local anchorX = refs.winFill.AnchorPoint.X

-- If the resolved object is too wide, use a thin marker width.
if size.X.Scale >= 0.35 then
size = UDim2.new(0, 4, size.Y.Scale, size.Y.Offset)
end

local xScale = clamped - ((0.5 - anchorX) * size.X.Scale)
local xOffset = -math.floor((size.X.Offset * (0.5 - anchorX)) + 0.5)
refs.winFill.Position = UDim2.new(xScale, xOffset, posYScale, posYOffset)
refs.winFill.Size = size
else
refs.winFill.Position = UDim2.new(clamped, -2, 0, 0)
refs.winFill.Size = UDim2.new(0, 4, 1, 0)
end
end

local function getRenderedLinePosition()
if not refs.winFill or not refs.winFill:IsA("GuiObject") then return nil end
if not refs.meterBg or not refs.meterBg:IsA("GuiObject") then return nil end

local meterWidth = refs.meterBg.AbsoluteSize.X
if meterWidth <= 0 then return nil end

local markerCenterX = refs.winFill.AbsolutePosition.X + (refs.winFill.AbsoluteSize.X * 0.5)
local normalized = (markerCenterX - refs.meterBg.AbsolutePosition.X) / meterWidth
return math.clamp(normalized, 0, 1), meterWidth, markerCenterX
end

local function ensureMarkerRef()
if not refs.meterBg or not refs.meterBg:IsA("GuiObject") then
return
end

if refs.winFill and refs.winFill:IsA("GuiObject") then
if refs.winFill.Size.X.Scale >= 0.9 then
refs.winFill = nil
end
end

if not refs.winFill then
refs.winFill = findDescendant(refs.meterBg, { "Line", "Marker", "Pointer", "Cursor" })
end

if not refs.winFill or not refs.winFill:IsA("GuiObject") then
local marker = refs.meterBg:FindFirstChild("RuntimeLineMarker")
if not marker or not marker:IsA("Frame") then
marker = Instance.new("Frame")
marker.Name = "RuntimeLineMarker"
marker.AnchorPoint = Vector2.new(0.5, 0)
marker.Position = UDim2.new(0.5, 0, 0, 0)
marker.Size = UDim2.new(0, 4, 1, 0)
marker.BorderSizePixel = 0
marker.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
marker.ZIndex = 20
marker.Parent = refs.meterBg
end
refs.winFill = marker
end

if refs.winFill and refs.winFill:IsA("GuiObject") then
refs.winFillOriginalSize = refs.winFill.Size
refs.winFillOriginalPos = refs.winFill.Position
end
end

-- ─── Fade overlay ─────────────────────────────────────────────────────────────

local function ensureFade()
if fadeGui and fadeGui.Parent then return end
fadeGui = Instance.new("ScreenGui")
fadeGui.Name = "BurglaryFadeOverlay"
fadeGui.IgnoreGuiInset = true
fadeGui.DisplayOrder = 999
fadeGui.ResetOnSpawn = false
fadeGui.Parent = playerGui
fadeFrame = Instance.new("Frame")
fadeFrame.Size = UDim2.new(1, 0, 1, 0)
fadeFrame.BackgroundColor3 = Color3.new(0, 0, 0)
fadeFrame.BackgroundTransparency = 1
fadeFrame.BorderSizePixel = 0
fadeFrame.Parent = fadeGui
end

local function tweenFade(targetAlpha, duration)
ensureFade()
TweenService:Create(fadeFrame, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
BackgroundTransparency = 1 - targetAlpha,
}):Play()
end

-- Steal cutscene: purely cosmetic, plays between success and claim panel
local function playStealCutscene(callback)
ensureFade()
tweenFade(1, 0.2)
task.wait(0.2 + 1.5)
tweenFade(0, 0.3)
task.wait(0.3)
if callback then callback() end
end

-- ─── Claim panel ──────────────────────────────────────────────────────────────

local function resolveClaimRefs()
claimRefs.panel = nil
claimRefs.amountLabel = nil
claimRefs.claimButton = nil

for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLAIM)) do
if tagged:IsDescendantOf(playerGui) then
claimRefs.panel = tagged
break
end
end

if not claimRefs.panel then
local byName = playerGui:FindFirstChild("ClaimRewards", true)
if byName then
claimRefs.panel = byName
end
end

if not claimRefs.panel then return false end

for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLAIM_AMOUNT)) do
if tagged:IsDescendantOf(claimRefs.panel) and tagged:IsA("TextLabel") then
claimRefs.amountLabel = tagged
break
end
end

if not claimRefs.amountLabel then
local amount = findDescendant(claimRefs.panel, { "RewardsAmount", "Amount", "AmountLabel", "MoneyLabel" })
if amount and (amount:IsA("TextLabel") or amount:IsA("TextButton") or amount:IsA("TextBox")) then
claimRefs.amountLabel = amount
end
end

for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLAIM_BUTTON)) do
if tagged:IsDescendantOf(claimRefs.panel) and tagged:IsA("GuiObject") then
claimRefs.claimButton = tagged
break
end
end

if not claimRefs.claimButton then
for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLAIM_BUTTON_ALT)) do
if tagged:IsDescendantOf(claimRefs.panel) and tagged:IsA("GuiObject") then
claimRefs.claimButton = tagged
break
end
end
end

if not claimRefs.claimButton then
local button = findDescendant(claimRefs.panel, { "ClaimButton", "ClaimRewardButton", "Claim" })
if button and button:IsA("GuiObject") then
claimRefs.claimButton = button
end
end

syncLog(string.format(
"[BURGLARY TRACE][ClientClaimRefs] panel=%s amount=%s button=%s",
tostring(claimRefs.panel and claimRefs.panel:GetFullName() or "nil"),
tostring(claimRefs.amountLabel and claimRefs.amountLabel:GetFullName() or "nil"),
tostring(claimRefs.claimButton and claimRefs.claimButton:GetFullName() or "nil")
))

return true
end

local function setClaimPanelVisible(visible)
if claimRefs.panel then
if claimRefs.panel:IsA("ScreenGui") then
claimRefs.panel.Enabled = visible
elseif claimRefs.panel:IsA("GuiObject") then
claimRefs.panel.Visible = visible
end
end
end

local function showClaimPanel(money, dismissOnly)
if not resolveClaimRefs() then return end

if claimRefs.amountLabel then
claimRefs.amountLabel.Text = string.format("$%d", money)
end

if claimButtonConnection then
claimButtonConnection:Disconnect()
claimButtonConnection = nil
end

if claimRefs.claimButton then
local fired = false
local function fireClaim()
if fired then return end
fired = true
if claimButtonConnection then
claimButtonConnection:Disconnect()
claimButtonConnection = nil
end
if dismissOnly then
setClaimPanelVisible(false)
clientPhase = "idle"
else
if clientPhase ~= "claiming" then return end
syncLog("[BURGLARY TRACE][ClientClaimClick] firing Claim action")
burglaryActionRemote:FireServer({ action = "Claim" })
end
end

if claimRefs.claimButton:IsA("GuiButton") then
claimRefs.claimButton.Active = true
claimButtonConnection = claimRefs.claimButton.Activated:Connect(fireClaim)
elseif claimRefs.claimButton:IsA("GuiObject") then
claimRefs.claimButton.Active = true
local clickableDescendant = claimRefs.claimButton:FindFirstChildWhichIsA("GuiButton", true)
if clickableDescendant then
clickableDescendant.Active = true
claimButtonConnection = clickableDescendant.Activated:Connect(fireClaim)
else
claimRefs.claimButton.Active = true
claimButtonConnection = claimRefs.claimButton.InputBegan:Connect(function(input)
if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
return
end
fireClaim()
end)
end
end
end

setClaimPanelVisible(true)
if claimRefs.panel and claimRefs.panel:IsA("GuiObject") then
claimRefs.panel.Active = true
end
clientPhase = "claiming"
end

-- ─── GUI resolution ───────────────────────────────────────────────────────────

local function resolveRefs()
refs.gui = nil; refs.root = nil; refs.theftMeter = nil; refs.meterBg = nil
refs.fail = nil; refs.success = nil; refs.successLuck = nil
refs.winFill = nil; refs.greenZone = nil; refs.luckZone = nil
refs.stealButton = nil; refs.statusLabel = nil; refs.winFillOriginalSize = nil; refs.winFillOriginalPos = nil

for _, tagged in ipairs(CollectionService:GetTagged(TAG_MINIGAME)) do
if tagged:IsDescendantOf(playerGui) then
if tagged:IsA("ScreenGui") then
refs.gui = tagged; refs.root = tagged
elseif tagged:IsA("GuiObject") then
refs.root = tagged
refs.gui = tagged:FindFirstAncestorWhichIsA("ScreenGui")
end
break
end
end

if not refs.root then return false end

refs.theftMeter   = findDescendant(refs.root, { "TheftMeter" })
refs.meterBg      = refs.theftMeter
and findDescendant(refs.theftMeter, { "BG" })
or findDescendant(refs.root, { "BG" })
refs.fail         = refs.meterBg and findDescendant(refs.meterBg, { "Fail" })
refs.success      = refs.meterBg and findDescendant(refs.meterBg, { "Success" })
refs.successLuck  = refs.meterBg and findDescendant(refs.meterBg, { "SuccessLuckX", "SuccessLuck" })
refs.winFill      = refs.meterBg and findDescendant(refs.meterBg, { "WinFill" })
refs.greenZone    = refs.meterBg and findDescendant(refs.meterBg, { "GreenZone" })
refs.luckZone     = refs.meterBg and findDescendant(refs.meterBg, { "luckZone", "LuckZone" })
refs.stealButton  = findDescendant(refs.root, { "Steal", "StealButton" })
refs.statusLabel  = findDescendant(refs.root, { "Status", "StatusLabel", "Description" })

if refs.winFill and refs.winFill:IsA("GuiObject") then
refs.winFillOriginalSize = refs.winFill.Size
refs.winFillOriginalPos = refs.winFill.Position
end

ensureMarkerRef()

-- Wire steal button
if stealButtonConnection then stealButtonConnection:Disconnect(); stealButtonConnection = nil end
if refs.stealButton then
local function onSteal()
if clientPhase ~= "playing" or not canSteal then return end
setStealButtonVisible(false)
setMainVisible(false)
clientPhase = "idle" -- block re-entry during cutscene
task.spawn(function()
playStealCutscene(function()
showClaimPanel(pendingMoney, false)
end)
end)
end
if refs.stealButton:IsA("GuiButton") then
stealButtonConnection = refs.stealButton.Activated:Connect(onSteal)
else
stealButtonConnection = refs.stealButton.InputBegan:Connect(function(input)
if input.UserInputType == Enum.UserInputType.MouseButton1
or input.UserInputType == Enum.UserInputType.Touch then
onSteal()
end
end)
end
end

return true
end

-- ─── Minigame begin / end ─────────────────────────────────────────────────────

local function beginMinigame(payload)
if not resolveRefs() then
warn("[Burglary] Could not resolve minigame GUI")
return
end

local randomSource = Random.new(math.floor(os.clock() * 1000) + localPlayer.UserId)
local areaType = BurglaryConfig.normalizeAreaType(payload.areaType)
local zones = BurglaryConfig.buildStopZones(areaType, randomSource)
local rewardClass = typeof(payload.rewardClass) == "string" and string.lower(payload.rewardClass) or "poor"

clientPhase = "playing"
inputSent = false
linePosition = randomSource:NextNumber()
displayLine = linePosition
lineDirection = randomSource:NextNumber() < 0.5 and -1 or 1
actionType = payload.actionType or BurglaryConfig.ActionType.House
lineSpeed = BurglaryConfig.getRandomLineSpeed(actionType, areaType, randomSource)
minigameStartedAt = os.clock()
local duration = tonumber(payload.duration) or BurglaryConfig.Minigame.durationSeconds or 5
minigameEndsAt = minigameStartedAt + duration + (BurglaryConfig.Minigame.timeoutGraceSeconds or 0)
stopInputUnlockAt = os.clock() + 0.15
pendingMoney = 0
canSteal = false

greenCenter = math.clamp(zones.greenCenter or 0.5, 0, 1)
greenSize = math.clamp(zones.greenSize or 0.2, 0.01, 1)
yellowCenter = math.clamp(zones.yellowCenter or greenCenter, 0, 1)
yellowSize = math.clamp(zones.yellowSize or (greenSize * 0.5), 0.001, greenSize)

if rewardClass == "rich" then
greenSize = math.clamp(greenSize * randomSource:NextNumber(0.68, 0.84), 0.05, 0.45)
yellowSize = math.clamp(yellowSize * randomSource:NextNumber(0.72, 0.9), 0.02, greenSize)
else
greenSize = math.clamp(greenSize * randomSource:NextNumber(1.06, 1.22), 0.06, 0.55)
yellowSize = math.clamp(yellowSize * randomSource:NextNumber(1.02, 1.15), 0.02, greenSize)
end

local centerNudge = randomSource:NextNumber(0.08, 0.22)
if math.abs(greenCenter - 0.5) < 0.06 then
greenCenter = math.clamp(greenCenter + (randomSource:NextNumber() < 0.5 and -centerNudge or centerNudge), greenSize * 0.5, 1 - (greenSize * 0.5))
end
yellowCenter = math.clamp(greenCenter, yellowSize * 0.5, 1 - (yellowSize * 0.5))

trackLog(string.format(
"[BURGLARY TRACK][ClientStart] line=%.4f speed=%.4f dir=%d rewardClass=%s green=[%.4f..%.4f] yellow=[%.4f..%.4f]",
linePosition,
lineSpeed,
lineDirection,
tostring(rewardClass),
greenCenter - (greenSize * 0.5),
greenCenter + (greenSize * 0.5),
yellowCenter - (yellowSize * 0.5),
yellowCenter + (yellowSize * 0.5)
))

applyZoneVisual(refs.greenZone, greenCenter, greenSize)
applyZoneVisual(refs.luckZone, yellowCenter, yellowSize)
updateMarkerVisual(displayLine)
showOnlyResult(nil)
setStealButtonVisible(false)
setClaimPanelVisible(false)
setStatus("")
setMainVisible(true)
end

local function endMinigame()
clientPhase = "idle"
inputSent = false
end

-- ─── Server event handler ─────────────────────────────────────────────────────

local function onBurglaryUpdate(payload)
if typeof(payload) ~= "table" then return end
local action = payload.action

if action == "StartDenied" then
warn(string.format("[Burglary] Start denied: %s", tostring(payload.reason)))

elseif action == "MinigameStarted" then
beginMinigame(payload)

elseif action == "Resolved" then
if clientPhase ~= "playing" then return end
pendingMoney = payload.money or 0
local zone = payload.zone or "green"
judgeLog(string.format("[BURGLARY JUDGE][ClientResolved] zone=%s money=%d xp=%d", tostring(zone), payload.money or 0, payload.xp or 0))

inputSent = true -- block further Stop sends
showOnlyResult(zone == "yellow" and "luck" or "success")
setStatus(zone == "yellow" and "Lucky!" or "")

if payload.actionType == BurglaryConfig.ActionType.House then
canSteal = false
setStealButtonVisible(false)
setStatus("Hold on...")

stealPromptToken += 1
local myToken = stealPromptToken
local promptDelay = math.clamp(tonumber(payload.promptDelay) or 2.3, 2, 3)
local promptWindow = math.max(0.6, tonumber(payload.promptWindow) or (BurglaryConfig.Minigame.stealWindowSeconds or 2))
task.delay(promptDelay, function()
if clientPhase ~= "playing" or myToken ~= stealPromptToken then return end
canSteal = true
setStealButtonVisible(true)
setStatus("Press Steal!")

task.delay(promptWindow, function()
if clientPhase ~= "playing" or myToken ~= stealPromptToken or not canSteal then return end
canSteal = false
setStealButtonVisible(false)
showOnlyResult("fail")
setStatus("Too slow")
burglaryActionRemote:FireServer({ action = "Cancel" })
task.delay(1.2, function()
setMainVisible(false)
endMinigame()
end)
end)
end)
else
-- Pickpocket: go straight to claim
task.spawn(function()
setMainVisible(false)
showClaimPanel(pendingMoney, false)
end)
end

elseif action == "Failed" then
judgeLog(string.format("[BURGLARY JUDGE][ClientFailed] reason=%s", tostring(payload.reason)))
if clientPhase ~= "playing" then
-- Could be a late fail from a previous session; just hide everything
setMainVisible(false)
setClaimPanelVisible(false)
endMinigame()
return
end
showOnlyResult("fail")
setStatus(payload.reason or "Failed")
setStealButtonVisible(false)
canSteal = false
stealPromptToken += 1
task.delay(1.5, function()
setMainVisible(false)
endMinigame()
end)

elseif action == "Claimed" then
setClaimPanelVisible(false)
clientPhase = "idle"
canSteal = false
stealPromptToken += 1

end
end

-- ─── RenderStepped: smooth marker interpolation ───────────────────────────────

RunService.RenderStepped:Connect(function(dt)
if clientPhase ~= "playing" or inputSent then return end

linePosition += lineDirection * lineSpeed * dt
if linePosition >= 1 then
linePosition = 1
lineDirection = -1
elseif linePosition <= 0 then
linePosition = 0
lineDirection = 1
end
displayLine = linePosition

if os.clock() >= minigameEndsAt then
inputSent = true
setStatus("Too slow")
showOnlyResult("fail")
setStealButtonVisible(false)
canSteal = false
burglaryActionRemote:FireServer({ action = "Cancel" })
task.delay(1.2, function()
setMainVisible(false)
endMinigame()
end)
return
end

updateMarkerVisual(displayLine)

if trackEnabled then
local nowTs = os.clock()
if (nowTs - lastRenderTrackAt) >= 0.06 then
lastRenderTrackAt = nowTs
trackLog(string.format("[BURGLARY TRACK][ClientRender] display=%.4f line=%.4f", displayLine, linePosition))
end
end
end)

-- ─── Input: send Stop to server ───────────────────────────────────────────────

UserInputService.InputBegan:Connect(function(input, gameProcessed)
if gameProcessed then return end
if clientPhase ~= "playing" then return end
if inputSent then return end
if os.clock() < stopInputUnlockAt then return end

local isStop = input.UserInputType == Enum.UserInputType.MouseButton1
or input.UserInputType == Enum.UserInputType.Touch
or input.KeyCode == Enum.KeyCode.E
or input.KeyCode == Enum.KeyCode.Space
or input.KeyCode == Enum.KeyCode.Return

if not isStop then return end

inputSent = true
judgeLog(string.format("[BURGLARY JUDGE][ClientStop] display=%.4f line=%.4f", displayLine, linePosition))
local renderedLine = getRenderedLinePosition()
local finalLine = renderedLine or displayLine
local inGreen = BurglaryConfig.isInZone(finalLine, greenCenter, greenSize)
local inYellow = inGreen and BurglaryConfig.isInZone(finalLine, yellowCenter, yellowSize)
local zone = inYellow and "yellow" or inGreen and "green" or nil

syncLog(string.format(
"[BURGLARY TRACE][ClientStopSnapshot] display=%.4f line=%.4f final=%.4f zone=%s",
displayLine,
linePosition,
finalLine,
tostring(zone)
))

if not zone then
showOnlyResult("fail")
setStatus("Missed the timing")
setStealButtonVisible(false)
canSteal = false
stealPromptToken += 1
burglaryActionRemote:FireServer({ action = "Cancel" })
task.delay(1.2, function()
setMainVisible(false)
endMinigame()
end)
return
end

burglaryActionRemote:FireServer({ action = "Stop", zone = zone })
end)

-- ─── Wire remote and tag signal ───────────────────────────────────────────────

burglaryUpdatedRemote.OnClientEvent:Connect(onBurglaryUpdate)

CollectionService:GetInstanceAddedSignal(TAG_MINIGAME):Connect(function(instance)
if instance:IsDescendantOf(playerGui) then
resolveRefs()
end
end)

resolveRefs()