local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local BurglaryRemotes = require(ReplicatedStorage.Shared.BurglaryRemotes)
local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local burglaryFolder = ReplicatedStorage:WaitForChild(BurglaryRemotes.FolderName)
local burglaryActionRemote = burglaryFolder:WaitForChild(BurglaryRemotes.Action)
local burglaryUpdatedRemote = burglaryFolder:WaitForChild(BurglaryRemotes.Updated)

local TAG_STEALING_MINIGAME = "StealingMiniGame"
local TAG_CLAIM_REWARDS = "ClaimRewards"

local refs = {
	gui = nil,
	root = nil,
	theftMeter = nil,
	meterBg = nil,
	fail = nil,
	success = nil,
	successLuck = nil,
	winFill = nil,
	greenZone = nil,
	luckZone = nil,
	stealButton = nil,
	statusLabel = nil,
	winFillOriginalSize = nil,
	winFillOriginalPos = nil,
}

local claimRefs = {
	panel = nil,
	amountLabel = nil,
	claimButton = nil,
	cashIcon = nil,
	fishIcon = nil,
}

local claimButtonConnection = nil
local stealButtonConnection = nil

local minigameActive = false
local minigameStartedAt = 0
local minigameDuration = 0
local targetLinePosition = 0.5
local displayLinePosition = 0.5
local estimatedLineVelocity = 0
local lastServerLineAt = 0
local lastServerUpdateAt = 0
local sessionCancelSent = false
local pendingRewardMoney = 0
local stealTransitionActive = false
local fadeOverlayGui = nil
local fadeOverlayFrame = nil
local lastSubmittedStopPosition = nil
local lastSyncTraceLogAt = 0
local syncTraceEnabled = (typeof(BurglaryConfig.Debug) == "table" and BurglaryConfig.Debug.syncTrace == true)
local judgeVerboseEnabled = RunService:IsStudio()
	and typeof(BurglaryConfig.Debug) == "table"
	and BurglaryConfig.Debug.judgeVerbose ~= false
local awaitingStopResult = false
local stealWindowSeconds = 0
local stealWindowEndsAt = 0
local stealWindowActive = false
local stopInputUnlockAt = 0
local currentGreenCenter = 0.5
local currentGreenSize = 0.2
local currentYellowCenter = 0.5
local currentYellowSize = 0.08

local setMainVisible
local setStealButtonEnabled

local function setProximityPromptsEnabled(enabled)
	pcall(function()
		ProximityPromptService.Enabled = enabled
	end)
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

local function syncTraceLog(message)
	if syncTraceEnabled then
		print(string.format("[BURGLARY TRACE] %s", message))
	end
end

local function judgeLog(message)
	if judgeVerboseEnabled then
		print(string.format("[BURGLARY JUDGE][Client] %s", tostring(message)))
	end
end

local function isInZone(position, center, size)
	if typeof(position) ~= "number" then
		return false
	end
	local half = (size or 0) * 0.5
	return math.abs(position - (center or 0.5)) <= half
end

local function isTextGuiObject(gui)
	return gui and (gui:IsA("TextLabel") or gui:IsA("TextButton") or gui:IsA("TextBox"))
end

local function ensureFadeOverlay()
	if fadeOverlayGui and fadeOverlayFrame and fadeOverlayGui.Parent == playerGui then
		return fadeOverlayFrame
	end

	fadeOverlayGui = Instance.new("ScreenGui")
	fadeOverlayGui.Name = "BurglaryCutsceneFade"
	fadeOverlayGui.ResetOnSpawn = false
	fadeOverlayGui.IgnoreGuiInset = true
	fadeOverlayGui.DisplayOrder = 10_000
	fadeOverlayGui.Enabled = false
	fadeOverlayGui.Parent = playerGui

	fadeOverlayFrame = Instance.new("Frame")
	fadeOverlayFrame.Name = "Fade"
	fadeOverlayFrame.BackgroundColor3 = Color3.new(0, 0, 0)
	fadeOverlayFrame.BackgroundTransparency = 1
	fadeOverlayFrame.BorderSizePixel = 0
	fadeOverlayFrame.Size = UDim2.fromScale(1, 1)
	fadeOverlayFrame.Active = true
	fadeOverlayFrame.Parent = fadeOverlayGui

	return fadeOverlayFrame
end

local function tweenFadeOverlay(targetTransparency, duration)
	local overlay = ensureFadeOverlay()
	if not overlay then
		return
	end

	fadeOverlayGui.Enabled = true
	local tween = TweenService:Create(overlay, TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
		BackgroundTransparency = targetTransparency,
	})
	tween:Play()
	tween.Completed:Wait()

	if targetTransparency >= 1 then
		fadeOverlayGui.Enabled = false
	end
end

local function playStealCutscenePlaceholder(onComplete)
	if stealTransitionActive then
		return
	end

	stealTransitionActive = true
	setStealButtonEnabled(false)
	setMainVisible(false)

	task.spawn(function()
		tweenFadeOverlay(0, 0.2)
		task.wait(2)
		tweenFadeOverlay(1, 0.25)
		stealTransitionActive = false

		if onComplete then
			onComplete()
		end
	end)
end

setMainVisible = function(visible)
	if refs.gui and refs.gui:IsA("ScreenGui") then
		refs.gui.Enabled = visible
	elseif refs.root and refs.root:IsA("GuiObject") then
		refs.root.Visible = visible
	end
end

setStealButtonEnabled = function(enabled)
	if not (refs.stealButton and refs.stealButton:IsA("GuiObject")) then
		return
	end

	refs.stealButton.Visible = enabled
	refs.stealButton.Active = enabled
end

local function setClaimPanelEnabled(panel, enabled)
	if not panel then
		return
	end
	if panel:IsA("ScreenGui") then
		panel.Enabled = enabled
	elseif panel:IsA("GuiObject") then
		panel.Visible = enabled
	end
	
	-- Clear button ref when hiding so it gets reconnected fresh when shown again
	if not enabled then
		if claimButtonConnection then
			claimButtonConnection:Disconnect()
			claimButtonConnection = nil
		end
		claimRefs.claimButton = nil
	end
end

local function ensureClaimPanel()
	local resolved = nil
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLAIM_REWARDS)) do
		if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("GuiObject")) then
			resolved = tagged
			break
		end
	end

	if not resolved then
		claimRefs.panel = nil
		claimRefs.amountLabel = nil
		claimRefs.claimButton = nil
		claimRefs.cashIcon = nil
		claimRefs.fishIcon = nil
		return
	end
	
	local previousButton = claimRefs.claimButton
	claimRefs.panel = resolved
	claimRefs.amountLabel = findAnyDescendantByNames(resolved, { "RewardsAmount", "RewardAmount", "Amount", "CashValueAmount" })
	claimRefs.claimButton = findAnyDescendantByNames(resolved, { "ClaimButton", "ClaimRewardButton" })
	claimRefs.cashIcon = findAnyDescendantByNames(resolved, { "CashIcon" })
	claimRefs.fishIcon = findAnyDescendantByNames(resolved, { "FishIcon" })

	if claimRefs.claimButton ~= previousButton then
		if claimButtonConnection then
			claimButtonConnection:Disconnect()
			claimButtonConnection = nil
		end

		if claimRefs.claimButton then
			local function onClaim()
				burglaryActionRemote:FireServer({ action = "ClaimReward" })
				setClaimPanelEnabled(claimRefs.panel, false)
				pendingRewardMoney = 0
				setMainVisible(false)
			end

			-- Ensure Active is true for ImageButton and other GuiButton types
			claimRefs.claimButton.Active = true
			if claimRefs.claimButton:IsA("GuiButton") then
				claimButtonConnection = claimRefs.claimButton.MouseButton1Click:Connect(function()
					onClaim()
				end)
			else
				claimButtonConnection = claimRefs.claimButton.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						onClaim()
					end
				end)
			end
		end
	end
end

local function setClaimWindowVisible(visible)
	ensureClaimPanel()
	setClaimPanelEnabled(claimRefs.panel, visible)
	setStealButtonEnabled(not visible)

	if claimRefs.cashIcon and claimRefs.cashIcon:IsA("GuiObject") then
		claimRefs.cashIcon.Visible = visible
	end
	if claimRefs.fishIcon and claimRefs.fishIcon:IsA("GuiObject") then
		claimRefs.fishIcon.Visible = false
	end
	if claimRefs.amountLabel and isTextGuiObject(claimRefs.amountLabel) then
		claimRefs.amountLabel.Text = string.format("$%d", math.max(0, math.floor(pendingRewardMoney or 0)))
	end
end

local function setStatus(text)
	if refs.statusLabel and isTextGuiObject(refs.statusLabel) then
		refs.statusLabel.Text = tostring(text or "")
	end
end

local function showOnlyResult(resultName)
	if refs.fail and refs.fail:IsA("GuiObject") then
		refs.fail.Visible = (resultName == "fail")
	end
	if refs.success and refs.success:IsA("GuiObject") then
		refs.success.Visible = (resultName == "success")
	end
	if refs.successLuck and refs.successLuck:IsA("GuiObject") then
		refs.successLuck.Visible = (resultName == "luck")
	end
end

local function applyZoneVisual(zoneGui, center, size)
	if not zoneGui or not zoneGui:IsA("GuiObject") then
		return
	end

	local zoneSize = math.clamp(size or 0.2, 0.02, 1)
	local left = math.clamp((center or 0.5) - (zoneSize * 0.5), 0, 1 - zoneSize)
	zoneGui.Size = UDim2.new(zoneSize, 0, zoneGui.Size.Y.Scale, zoneGui.Size.Y.Offset)
	zoneGui.Position = UDim2.new(left, 0, zoneGui.Position.Y.Scale, zoneGui.Position.Y.Offset)
end

local function updateWinFillVisual(linePosition)
	if not refs.winFill or not refs.winFill:IsA("GuiObject") then
		return
	end

	if refs.winFillOriginalSize then
		refs.winFill.Size = refs.winFillOriginalSize
	end

	local clamped = math.clamp(linePosition or 0.5, 0, 1)
	local originalPos = refs.winFillOriginalPos or refs.winFill.Position
	refs.winFill.Position = UDim2.new(clamped, 0, originalPos.Y.Scale, originalPos.Y.Offset)
end

local function getRenderedLinePosition()
	if not refs.winFill or not refs.winFill:IsA("GuiObject") then
		return nil
	end
	if not refs.meterBg or not refs.meterBg:IsA("GuiObject") then
		return nil
	end

	local meterWidth = refs.meterBg.AbsoluteSize.X
	if meterWidth <= 0 then
		return nil
	end

	local markerCenterX = refs.winFill.AbsolutePosition.X + (refs.winFill.AbsoluteSize.X * 0.5)
	local normalized = (markerCenterX - refs.meterBg.AbsolutePosition.X) / meterWidth
	return math.clamp(normalized, 0, 1)
end

local function getMarkerWidthNormalized()
	if not refs.winFill or not refs.winFill:IsA("GuiObject") then
		return nil
	end
	if not refs.meterBg or not refs.meterBg:IsA("GuiObject") then
		return nil
	end

	local meterWidth = refs.meterBg.AbsoluteSize.X
	if meterWidth <= 0 then
		return nil
	end

	local normalized = refs.winFill.AbsoluteSize.X / meterWidth
	return math.clamp(normalized, 0, 0.1)
end

local function dropLandingMarker(position, color)
	if not refs.meterBg or not refs.meterBg:IsA("GuiObject") then
		return
	end

	local marker = refs.meterBg:FindFirstChild("LandingMarker")
	if not marker or not marker:IsA("Frame") then
		marker = Instance.new("Frame")
		marker.Name = "LandingMarker"
		marker.BorderSizePixel = 0
		marker.AnchorPoint = Vector2.new(0.5, 0)
		marker.Size = UDim2.new(0, 4, 1, 0)
		marker.Visible = false
		marker.ZIndex = 20
		marker.Parent = refs.meterBg
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 2)
		corner.Parent = marker
	end

	local clamped = math.clamp(position or 0.5, 0, 1)
	marker.Position = UDim2.new(clamped, 0, 0, 0)
	marker.BackgroundColor3 = color or Color3.fromRGB(255, 255, 255)
	marker.Visible = true
end

local function resolveMinigameGui()
	refs.gui = nil
	refs.root = nil
	refs.theftMeter = nil
	refs.meterBg = nil
	refs.fail = nil
	refs.success = nil
	refs.successLuck = nil
	refs.winFill = nil
	refs.greenZone = nil
	refs.luckZone = nil
	refs.stealButton = nil
	refs.statusLabel = nil
	refs.winFillOriginalSize = nil
	refs.winFillOriginalPos = nil

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_STEALING_MINIGAME)) do
		if tagged:IsDescendantOf(playerGui) then
			if tagged:IsA("ScreenGui") then
				refs.gui = tagged
				refs.root = tagged
			elseif tagged:IsA("GuiObject") then
				refs.root = tagged
				refs.gui = tagged:FindFirstAncestorWhichIsA("ScreenGui")
			end
			break
		end
	end

	if not refs.root then
		return false
	end

	refs.theftMeter = findAnyDescendantByNames(refs.root, { "TheftMeter" })
	refs.meterBg = refs.theftMeter and findAnyDescendantByNames(refs.theftMeter, { "BG" }) or findAnyDescendantByNames(refs.root, { "BG" })
	refs.fail = refs.meterBg and findAnyDescendantByNames(refs.meterBg, { "Fail" }) or nil
	refs.success = refs.meterBg and findAnyDescendantByNames(refs.meterBg, { "Success" }) or nil
	refs.successLuck = refs.meterBg and findAnyDescendantByNames(refs.meterBg, { "SuccessLuckX", "SuccessLuck" }) or nil
	refs.winFill = refs.meterBg and findAnyDescendantByNames(refs.meterBg, { "WinFill" }) or nil
	refs.greenZone = refs.meterBg and findAnyDescendantByNames(refs.meterBg, { "GreenZone" }) or nil
	refs.luckZone = refs.meterBg and findAnyDescendantByNames(refs.meterBg, { "luckZone", "LuckZone" }) or nil
	refs.stealButton = findAnyDescendantByNames(refs.root, { "Steal", "StealButton" })
	refs.statusLabel = findAnyDescendantByNames(refs.root, { "Status", "StatusLabel", "Description" })

	if refs.winFill and refs.winFill:IsA("GuiObject") then
		refs.winFillOriginalSize = refs.winFill.Size
		refs.winFillOriginalPos = refs.winFill.Position
	end

	if refs.stealButton ~= nil then
		if stealButtonConnection then
			stealButtonConnection:Disconnect()
			stealButtonConnection = nil
		end

		local function onSteal()
			if pendingRewardMoney <= 0 then
				return
			end
			if stealWindowActive and os.clock() > stealWindowEndsAt then
				stealWindowActive = false
				pendingRewardMoney = 0
				setStealButtonEnabled(false)
				setStatus("Too slow")
				return
			end

			burglaryActionRemote:FireServer({ action = "BeginClaim" })
			stealWindowActive = false
			playStealCutscenePlaceholder(function()
				setClaimWindowVisible(true)
			end)
		end

		if refs.stealButton:IsA("GuiButton") then
			stealButtonConnection = refs.stealButton.Activated:Connect(onSteal)
		else
			refs.stealButton.Active = true
			stealButtonConnection = refs.stealButton.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					onSteal()
				end
			end)
		end
	end

	setMainVisible(false)
	setClaimWindowVisible(false)
	showOnlyResult(nil)
	setStealButtonEnabled(false)

	return true
end

local function beginMinigame(payload)
	if not refs.root then
		if not resolveMinigameGui() then
			return
		end
	end

	minigameActive = true
	minigameStartedAt = os.clock()
	minigameDuration = math.max(0.1, payload.duration or 3)
	targetLinePosition = math.clamp(payload.linePosition or 0.5, 0, 1)
	displayLinePosition = targetLinePosition
	estimatedLineVelocity = 0
	lastServerLineAt = minigameStartedAt
	lastServerUpdateAt = minigameStartedAt
	sessionCancelSent = false
	pendingRewardMoney = 0
	stealWindowSeconds = 0
	stealWindowEndsAt = 0
	stealWindowActive = false

	applyZoneVisual(refs.greenZone, payload.greenCenter or 0.5, payload.greenSize or 0.2)
	applyZoneVisual(refs.luckZone, payload.yellowCenter or payload.greenCenter or 0.5, payload.yellowSize or 0.08)
	currentGreenCenter = payload.greenCenter or 0.5
	currentGreenSize = payload.greenSize or 0.2
	currentYellowCenter = payload.yellowCenter or payload.greenCenter or 0.5
	currentYellowSize = payload.yellowSize or 0.08
	updateWinFillVisual(displayLinePosition)
	showOnlyResult(nil)
	setClaimWindowVisible(false)
	setMainVisible(true)
	setStatus("Click while marker is in green/luck zone")
	setStealButtonEnabled(false)
	setProximityPromptsEnabled(false)
	lastSubmittedStopPosition = nil
	awaitingStopResult = false
	-- Prevent proximity prompt key bleed-through from instantly submitting Stop.
	stopInputUnlockAt = os.clock() + 0.35

	local marker = refs.meterBg and refs.meterBg:FindFirstChild("LandingMarker")
	if marker and marker:IsA("GuiObject") then
		marker.Visible = false
	end

	judgeLog(string.format(
		"start line=%.3f green=[%.3f..%.3f] (center=%.3f size=%.3f) yellow=[%.3f..%.3f] (center=%.3f size=%.3f)",
		targetLinePosition,
		currentGreenCenter - (currentGreenSize * 0.5),
		currentGreenCenter + (currentGreenSize * 0.5),
		currentGreenCenter,
		currentGreenSize,
		currentYellowCenter - (currentYellowSize * 0.5),
		currentYellowCenter + (currentYellowSize * 0.5),
		currentYellowCenter,
		currentYellowSize
	))

	syncTraceLog(string.format("MinigameStarted: line=%.3f greenCenter=%.3f greenSize=%.3f yellowCenter=%.3f yellowSize=%.3f", targetLinePosition, payload.greenCenter or 0.5, payload.greenSize or 0.2, payload.yellowCenter or payload.greenCenter or 0.5, payload.yellowSize or 0.08))
end

local function failMinigame(reason, payload)
	minigameActive = false
	awaitingStopResult = false
	stealWindowActive = false
	setProximityPromptsEnabled(true)
	showOnlyResult("fail")
	setStatus(reason or "Failed")
	setStealButtonEnabled(false)

	local judgedPos = payload and payload.judgeInfo and payload.judgeInfo.judgedLinePosition or lastSubmittedStopPosition
	if judgedPos then
		dropLandingMarker(judgedPos, Color3.fromRGB(255, 80, 80))
	end
	if payload and payload.judgeInfo then
		local j = payload.judgeInfo
		judgeLog(string.format("failed submitted=%.3f judged=%.3f server=%.3f inGreen=%s inYellow=%s", j.submittedLinePosition or -1, j.judgedLinePosition or -1, j.serverLinePosition or -1, tostring(j.inGreen), tostring(j.inYellow)))
		syncTraceLog(string.format("Failed: submitted=%.3f judged=%.3f server=%.3f inGreen=%s inYellow=%s", j.submittedLinePosition or -1, j.judgedLinePosition or -1, j.serverLinePosition or -1, tostring(j.inGreen), tostring(j.inYellow)))
	end

	task.delay(1.2, function()
		if not minigameActive then
			setMainVisible(false)
			showOnlyResult(nil)
		end
	end)
end

local function resolveMinigame(payload)
	minigameActive = false
	awaitingStopResult = false
	setProximityPromptsEnabled(true)
	pendingRewardMoney = math.max(0, math.floor(payload.money or 0))
	local isLuck = payload.zone == "yellow"
	local incomingStealWindow = tonumber(payload.stealWindowSeconds)
	showOnlyResult(isLuck and "luck" or "success")
	setStatus(isLuck and "LUCKY HIT" or "SUCCESS")
	setStealButtonEnabled(true)

	stealWindowSeconds = math.max(0, incomingStealWindow or BurglaryConfig.Minigame.stealWindowSeconds or 0)
	if stealWindowSeconds > 0 then
		stealWindowActive = true
		stealWindowEndsAt = os.clock() + stealWindowSeconds
		setStatus(string.format("Press Steal %.1fs", stealWindowSeconds))
	else
		stealWindowActive = false
	end

	local judgedPos = payload and payload.judgeInfo and payload.judgeInfo.judgedLinePosition or lastSubmittedStopPosition
	if judgedPos then
		if isLuck then
			dropLandingMarker(judgedPos, Color3.fromRGB(255, 230, 60))
		else
			dropLandingMarker(judgedPos, Color3.fromRGB(80, 255, 140))
		end
	end
	if payload and payload.judgeInfo then
		local j = payload.judgeInfo
		judgeLog(string.format("resolved zone=%s submitted=%.3f judged=%.3f server=%.3f inGreen=%s inYellow=%s", tostring(payload.zone), j.submittedLinePosition or -1, j.judgedLinePosition or -1, j.serverLinePosition or -1, tostring(j.inGreen), tostring(j.inYellow)))
		syncTraceLog(string.format("Resolved zone=%s submitted=%.3f judged=%.3f server=%.3f inGreen=%s inYellow=%s", tostring(payload.zone), j.submittedLinePosition or -1, j.judgedLinePosition or -1, j.serverLinePosition or -1, tostring(j.inGreen), tostring(j.inYellow)))
	end
end

local function onBurglaryUpdate(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "StartDenied" then
		failMinigame(payload.reason or "Cannot start")
		return
	end

	if action == "MinigameStarted" then
		beginMinigame(payload)
		return
	end

	if action == "MinigameUpdate" then
		if not minigameActive then
			return
		end
		local nowTs = os.clock()
		local incoming = math.clamp(payload.linePosition or targetLinePosition, 0, 1)
		local dt = math.max(1 / 240, nowTs - lastServerLineAt)
		syncTraceLog(string.format("Update: incoming=%.3f prevTarget=%.3f display=%.3f dt=%.4f", incoming, targetLinePosition, displayLinePosition, dt))
		estimatedLineVelocity = math.clamp((incoming - targetLinePosition) / dt, -3, 3)
		targetLinePosition = incoming
		lastServerLineAt = nowTs
		lastServerUpdateAt = nowTs

		local timeLeft = math.max(0, payload.timeLeft or 0)
		setStatus(string.format("Time %.1fs", timeLeft))
		return
	end

	if action == "Resolved" then
		if payload.actionType == "pickpocket" then
			minigameActive = false
			awaitingStopResult = false
			stealWindowActive = false
			setProximityPromptsEnabled(true)
			pendingRewardMoney = math.max(0, math.floor(payload.money or 0))
			showOnlyResult(nil)
			setMainVisible(false)
			setClaimWindowVisible(true)
			return
		end

		resolveMinigame(payload)
		return
	end

	if action == "Failed" then
		failMinigame(payload.reason or "Failed", payload)
		return
	end

	if action == "Claimed" then
		pendingRewardMoney = 0
		stealWindowActive = false
		setProximityPromptsEnabled(true)
		setClaimWindowVisible(false)
		setMainVisible(false)
		showOnlyResult(nil)
	end
end

burglaryUpdatedRemote.OnClientEvent:Connect(onBurglaryUpdate)

RunService.RenderStepped:Connect(function(dt)
	if stealWindowActive and not stealTransitionActive then
		local remaining = stealWindowEndsAt - os.clock()
		if remaining <= 0 then
			stealWindowActive = false
			pendingRewardMoney = 0
			setStealButtonEnabled(false)
			setStatus("Too slow")
			task.delay(1, function()
				if not minigameActive and not stealWindowActive then
					setMainVisible(false)
					showOnlyResult(nil)
				end
			end)
		else
			setStatus(string.format("Press Steal %.1fs", remaining))
		end
	end

	if not minigameActive then
		return
	end
	if awaitingStopResult then
		return
	end

	local nowTs = os.clock()
	local predicted = targetLinePosition + (estimatedLineVelocity * (nowTs - lastServerLineAt))
	predicted = math.clamp(predicted, 0, 1)
	local alpha = math.clamp(dt * 16, 0, 1)
	displayLinePosition += (predicted - displayLinePosition) * alpha
	updateWinFillVisual(displayLinePosition)
	if syncTraceEnabled and (nowTs - lastSyncTraceLogAt) >= 0.1 then
		lastSyncTraceLogAt = nowTs
		syncTraceLog(string.format("Render: predicted=%.3f display=%.3f target=%.3f vel=%.3f", predicted, displayLinePosition, targetLinePosition, estimatedLineVelocity))
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not minigameActive then
		return
	end
	if awaitingStopResult then
		return
	end
	if os.clock() < stopInputUnlockAt then
		return
	end
	local isMouseStop = input.UserInputType == Enum.UserInputType.MouseButton1
	local isKeyStop = input.UserInputType == Enum.UserInputType.Keyboard
		and (input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return)

	if not isMouseStop and not isKeyStop then
		return
	end

	-- While the burglary minigame is active, accept stop inputs even if a GUI consumed input.
	-- This prevents false "Too slow" when focus/UI layers capture the event first.
	if gameProcessed and not isMouseStop and not isKeyStop then
		return
	end
	-- Send the displayed marker position (what the player actually saw on screen).
	-- Use os.clock() consistently with the rest of this file to avoid clock-domain drift.
	local nowTs = os.clock()
	local predicted = targetLinePosition + (estimatedLineVelocity * (nowTs - lastServerLineAt))
	predicted = math.clamp(predicted, 0, 1)
	local rendered = getRenderedLinePosition()
	local markerWidthNorm = getMarkerWidthNormalized()
	local submitted = math.clamp(rendered or displayLinePosition or predicted, 0, 1)
	local localInGreen = isInZone(submitted, currentGreenCenter, currentGreenSize)
	local localInYellow = isInZone(submitted, currentYellowCenter, currentYellowSize)
	lastSubmittedStopPosition = submitted
	awaitingStopResult = true
	displayLinePosition = submitted
	targetLinePosition = submitted
	estimatedLineVelocity = 0
	updateWinFillVisual(submitted)
	setStatus("Checking...")
	print(string.format("[BURGLARY DEBUG] Stop sent: submitted=%.3f rendered=%.3f display=%.3f", submitted, rendered or -1, displayLinePosition))
	judgeLog(string.format("stop sent gameProcessed=%s submitted=%.3f rendered=%.3f predicted=%.3f display=%.3f markerWidth=%.4f localInGreen=%s localInYellow=%s green=[%.3f..%.3f] yellow=[%.3f..%.3f]", tostring(gameProcessed), submitted, rendered or -1, predicted, displayLinePosition, markerWidthNorm or -1, tostring(localInGreen), tostring(localInYellow), currentGreenCenter - (currentGreenSize * 0.5), currentGreenCenter + (currentGreenSize * 0.5), currentYellowCenter - (currentYellowSize * 0.5), currentYellowCenter + (currentYellowSize * 0.5)))
	syncTraceLog(string.format("Stop submit: submitted=%.3f rendered=%.3f display=%.3f predicted=%.3f target=%.3f markerWidth=%.4f", submitted, rendered or -1, displayLinePosition, predicted, targetLinePosition, markerWidthNorm or -1))
	burglaryActionRemote:FireServer({ action = "Stop", linePosition = submitted, markerWidthNorm = markerWidthNorm })
end)

CollectionService:GetInstanceAddedSignal(TAG_STEALING_MINIGAME):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) then
		resolveMinigameGui()
	end
end)

resolveMinigameGui()
