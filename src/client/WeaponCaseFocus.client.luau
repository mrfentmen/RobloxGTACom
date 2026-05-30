local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)

local localPlayer = Players.LocalPlayer

local remotesFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local focusRemote = remotesFolder:WaitForChild(InventoryRemotes.WeaponCaseFocus)

local FOCUS_TWEEN_TIME = 0.4
local PROMPT_NAME = "WeaponCaseDebugPrompt"
local SPAWN_LOCATION_TAG = "SpawnLocation"
local WINNER_HOLD_SECONDS = 1.2
local ROULETTE_EXTRA_SECONDS = 5
local ROULETTE_FAST_DELAY = 0.02
local ROULETTE_SLOW_DELAY = 0.62

local focusActive = false
local focusCenter = Vector3.zero
local focusExitRadius = 10
local focusedModel = nil
local focusedPart = nil
local focusedPrompt = nil
local activeTween = nil
local isExitingFocus = false

local latchesPart = nil
local topPart = nil
local originalLatchesCFrame = nil
local originalTopCFrame = nil
local openedLatchesCFrame = nil
local openedTopCFrame = nil

local spawnPart = nil
local rouletteBillboard = nil
local roulettePreviewModel = nil
local rouletteActive = false
local promptsDisabledForFocus = {}

local PREVIEW_TOOLS_FOLDER_NAME = "WeaponCasePreviewTools"

local savedCamera = {
	cameraType = nil,
	cameraSubject = nil,
	cframe = nil,
	fieldOfView = nil,
}

local restoreCamera -- forward declaration

local function cancelActiveTween()
	if activeTween then
		activeTween:Cancel()
		activeTween = nil
	end
end

local function cacheCaseAnimationState()
	latchesPart = nil
	topPart = nil
	originalLatchesCFrame = nil
	originalTopCFrame = nil
	openedLatchesCFrame = nil
	openedTopCFrame = nil
	spawnPart = nil

	if not focusedModel then
		return
	end

	local latches = focusedModel:FindFirstChild("Latches")
	if latches and latches:IsA("BasePart") then
		latchesPart = latches
		originalLatchesCFrame = latches.CFrame
		-- Rotate -30° around local X through PivotOffset hinge (Y = -0.4)
		local pivot = latches.PivotOffset
		openedLatchesCFrame = originalLatchesCFrame * pivot * CFrame.Angles(math.rad(-30), 0, 0) * pivot:Inverse()
	end

	local top = focusedModel:FindFirstChild("Top")
	if top and top:IsA("BasePart") then
		topPart = top
		originalTopCFrame = top.CFrame
		-- Rotate around the PivotOffset hinge point (e.g. Z=1.4 = rear edge hinge)
		-- Angle derived from open/closed orientation data: actual hinge rotation ≈ 110°
		local pivot = top.PivotOffset
		openedTopCFrame = originalTopCFrame * pivot * CFrame.Angles(math.rad(110), 0, 0) * pivot:Inverse()
	end

	local function resolveSpawnInContainer(container)
		if not container then
			return nil
		end

		local named = container:FindFirstChild("SpawnLocation")
		if named and named:IsA("BasePart") then
			return named
		end

		for _, descendant in ipairs(container:GetDescendants()) do
			if descendant:IsA("BasePart") and CollectionService:HasTag(descendant, SPAWN_LOCATION_TAG) then
				return descendant
			end
		end

		return nil
	end

	-- Support both structures:
	-- 1) SpawnLocation inside Weaponcase model
	-- 2) SpawnLocation sibling of Weaponcase under a shared container model
	spawnPart = resolveSpawnInContainer(focusedModel)
	if not spawnPart and focusedModel.Parent then
		spawnPart = resolveSpawnInContainer(focusedModel.Parent)
	end
end

local function animateLatchesOpen()
	if not latchesPart or not openedLatchesCFrame then
		return
	end

	local tween = TweenService:Create(
		latchesPart,
		TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = openedLatchesCFrame }
	)
	tween:Play()

	return tween
end

local function animateTopOpen()
	if not topPart or not openedTopCFrame then
		return
	end

	local tween = TweenService:Create(
		topPart,
		TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = openedTopCFrame }
	)
	tween:Play()

	return tween
end

local function cleanupRoulette()
	rouletteActive = false
	if roulettePreviewModel then
		roulettePreviewModel:Destroy()
		roulettePreviewModel = nil
	end
	if rouletteBillboard then
		rouletteBillboard:Destroy()
		rouletteBillboard = nil
	end
end

local function setCasePromptsEnabled(model, enabled)
	table.clear(promptsDisabledForFocus)
	if not model then
		return
	end
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("ProximityPrompt") and descendant.Name == PROMPT_NAME then
			if enabled then
				descendant.Enabled = true
			else
				descendant.Enabled = false
				table.insert(promptsDisabledForFocus, descendant)
			end
		end
	end
end

local function findToolTemplate(itemId)
	if typeof(itemId) ~= "string" then
		return nil
	end

	local wanted = string.lower(itemId)
	local searchRoots = {
		ReplicatedStorage:FindFirstChild(PREVIEW_TOOLS_FOLDER_NAME),
		ReplicatedStorage:FindFirstChild("Tools"),
	}

	for _, root in ipairs(searchRoots) do
		if root then
			local direct = root:FindFirstChild(itemId, true)
			if direct and direct:IsA("Tool") then
				return direct
			end

			for _, descendant in ipairs(root:GetDescendants()) do
				if descendant:IsA("Tool") then
					local attrItemId = descendant:GetAttribute("ItemId")
					if typeof(attrItemId) == "string" and string.lower(attrItemId) == wanted then
						return descendant
					end

					local attrInventoryItemId = descendant:GetAttribute("InventoryItemId")
					if typeof(attrInventoryItemId) == "string" and string.lower(attrInventoryItemId) == wanted then
						return descendant
					end

					if string.lower(descendant.Name) == wanted then
						return descendant
					end
				end
			end
		end
	end

	return nil
end

local function horizontalized(vector, fallback)
	local flat = Vector3.new(vector.X, 0, vector.Z)
	if flat.Magnitude < 0.001 then
		return fallback
	end
	return flat.Unit
end

local function showRewardPreview(itemId)
	if not spawnPart then
		return
	end

	if roulettePreviewModel then
		roulettePreviewModel:Destroy()
		roulettePreviewModel = nil
	end

	local previewModel = Instance.new("Model")
	previewModel.Name = "RoulettePreview"
	previewModel.Parent = Workspace

	local spawnCFrame = spawnPart.CFrame * CFrame.new(0, 1.0, 0)
	local template = findToolTemplate(itemId)
	local pivotPart = nil

	if template then
		for _, descendant in ipairs(template:GetDescendants()) do
			if descendant:IsA("BasePart") then
				local clonedPart = descendant:Clone()
				clonedPart.Anchored = true
				clonedPart.CanCollide = false
				clonedPart.CanTouch = false
				clonedPart.CanQuery = false
				clonedPart.Massless = true
				clonedPart.Parent = previewModel
				if not pivotPart then
					pivotPart = clonedPart
				end
			end
		end
	end

	if not pivotPart then
		local fallbackPart = Instance.new("Part")
		fallbackPart.Name = "FallbackPreview"
		fallbackPart.Size = Vector3.new(1.4, 0.4, 2.0)
		fallbackPart.Color = Color3.fromRGB(230, 230, 230)
		fallbackPart.Material = Enum.Material.Metal
		fallbackPart.Anchored = true
		fallbackPart.CanCollide = false
		fallbackPart.CanTouch = false
		fallbackPart.CanQuery = false
		fallbackPart.Parent = previewModel
		pivotPart = fallbackPart
	end

	previewModel.PrimaryPart = pivotPart
	local sideDirection = horizontalized(spawnPart.CFrame.RightVector, Vector3.new(1, 0, 0))
	local uprightSideCFrame = CFrame.lookAt(spawnCFrame.Position, spawnCFrame.Position + sideDirection, Vector3.yAxis)
	previewModel:PivotTo(uprightSideCFrame)
	roulettePreviewModel = previewModel
end

local function startRoulette(rewards, winnerIndex)
	if not spawnPart or typeof(rewards) ~= "table" or #rewards == 0 then
		if not spawnPart then
			warn("[WeaponCaseFocus] Roulette aborted: no SpawnLocation part found in focused case")
		end
		return
	end
	if typeof(winnerIndex) ~= "number" or winnerIndex < 1 or winnerIndex > #rewards then
		return
	end

	cleanupRoulette()

	-- Skip Crate Spinning game pass: reveal the winner instantly, no roulette.
	if game:GetService("Players").LocalPlayer:GetAttribute("GP_SkipCrate") == true then
		rouletteActive = true
		local winner = rewards[winnerIndex]
		showRewardPreview(winner and winner.itemId)
		task.spawn(function()
			task.wait(WINNER_HOLD_SECONDS)
			if rouletteActive and restoreCamera then
				restoreCamera()
			end
		end)
		return
	end

	local SPIN_COUNT = 24
	local spinList = {}
	for i = 1, SPIN_COUNT do
		spinList[i] = rewards[math.random(1, #rewards)]
	end
	spinList[SPIN_COUNT + 1] = rewards[winnerIndex]

	rouletteActive = true

	task.spawn(function()
		local totalSteps = #spinList
		local delayByStep = {}
		local oldTotalDuration = 0
		local shapedTotalDuration = 0
		for i = 1, totalSteps do
			local t = (i - 1) / math.max(totalSteps - 1, 1)
			oldTotalDuration += (0.04 + t * t * 0.46)
			local eased = 1 - ((1 - t) ^ 3)
			local shapedDelay = ROULETTE_FAST_DELAY + ((ROULETTE_SLOW_DELAY - ROULETTE_FAST_DELAY) * eased)
			delayByStep[i] = shapedDelay
			shapedTotalDuration += shapedDelay
		end
		local targetDuration = oldTotalDuration + ROULETTE_EXTRA_SECONDS
		local delayScale = shapedTotalDuration > 0 and (targetDuration / shapedTotalDuration) or 1

		for i, reward in ipairs(spinList) do
			if not rouletteActive then
				break
			end

			if typeof(reward) == "table" then
				local itemId = reward.itemId
				showRewardPreview(itemId)
			end

			task.wait((delayByStep[i] or ROULETTE_FAST_DELAY) * delayScale)
		end

		if rouletteActive then
			local winner = rewards[winnerIndex]
			local winnerId = winner and winner.itemId
			showRewardPreview(winnerId)
			task.wait(WINNER_HOLD_SECONDS)
			if rouletteActive and restoreCamera then
				restoreCamera()
			end
		end
	end)
end

local function playOpeningSequence(rewards, winnerIndex)
	task.wait(FOCUS_TWEEN_TIME + 0.2)

	local latchesTween = animateLatchesOpen()
	if latchesTween then
		latchesTween.Completed:Connect(function()
			local topTween = animateTopOpen()
			if topTween then
				topTween.Completed:Connect(function()
					startRoulette(rewards, winnerIndex)
				end)
			else
				startRoulette(rewards, winnerIndex)
			end
		end)
	else
		local topTween = animateTopOpen()
		if topTween then
			topTween.Completed:Connect(function()
				startRoulette(rewards, winnerIndex)
			end)
		else
			startRoulette(rewards, winnerIndex)
		end
	end
end

local function animateLatchesClose()
	if not latchesPart or not originalLatchesCFrame then
		return
	end

	local tween = TweenService:Create(
		latchesPart,
		TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ CFrame = originalLatchesCFrame }
	)
	tween:Play()

	return tween
end

local function animateTopClose()
	if not topPart or not originalTopCFrame then
		return
	end

	local tween = TweenService:Create(
		topPart,
		TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ CFrame = originalTopCFrame }
	)
	tween:Play()

	return tween
end

local function playClosingSequence()
	local topTween = animateTopClose()
	if topTween then
		topTween.Completed:Connect(function()
			animateLatchesClose()
		end)
	else
		animateLatchesClose()
	end
end

local function resolveFocusPart(instance)
	if not instance or not instance.Parent then
		return nil, nil
	end

	if instance:IsA("BasePart") then
		return instance, instance:FindFirstAncestorOfClass("Model")
	end

	if instance:IsA("Model") then
		local model = instance
		local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		return part, model
	end

	local model = instance:FindFirstAncestorOfClass("Model")
	if model then
		local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		return part, model
	end

	return nil, nil
end

restoreCamera = function()
	if isExitingFocus then
		return
	end
	isExitingFocus = true

	local camera = Workspace.CurrentCamera
	if not camera then
		isExitingFocus = false
		return
	end

	cancelActiveTween()

	cleanupRoulette()
	playClosingSequence()
	task.wait(0.9)

	if savedCamera.fieldOfView then
		camera.FieldOfView = savedCamera.fieldOfView
	end
	if savedCamera.cframe then
		camera.CFrame = savedCamera.cframe
	end

	camera.CameraType = savedCamera.cameraType or Enum.CameraType.Custom
	if savedCamera.cameraSubject then
		camera.CameraSubject = savedCamera.cameraSubject
	end

	if focusedPrompt then
		focusedPrompt.Enabled = true
	end
	for _, prompt in ipairs(promptsDisabledForFocus) do
		if prompt and prompt.Parent then
			prompt.Enabled = true
		end
	end
	table.clear(promptsDisabledForFocus)

	focusActive = false
	focusedModel = nil
	focusedPart = nil
	focusedPrompt = nil
	cacheCaseAnimationState()
	isExitingFocus = false
end

local function stopFocusIfNearCase(screenPosition)
	if not focusActive then
		return
	end

	local camera = Workspace.CurrentCamera
	if not camera then
		restoreCamera()
		return
	end

	local ray = camera:ViewportPointToRay(screenPosition.X, screenPosition.Y)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local character = localPlayer.Character
	if character then
		rayParams.FilterDescendantsInstances = { character }
	end

	local result = Workspace:Raycast(ray.Origin, ray.Direction * 1000, rayParams)
	if not result then
		return
	end

	local hitInstance = result.Instance
	if focusedModel and hitInstance and hitInstance:IsDescendantOf(focusedModel) then
		restoreCamera()
		return
	end

	if (result.Position - focusCenter).Magnitude <= focusExitRadius then
		restoreCamera()
	end
end

local function beginFocus(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local focusInstance = payload.focusInstance
	local focusPart, focusModel = resolveFocusPart(focusInstance)
	if not focusPart then
		return
	end

	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	cancelActiveTween()

	savedCamera.cameraType = camera.CameraType
	savedCamera.cameraSubject = camera.CameraSubject
	savedCamera.cframe = camera.CFrame
	savedCamera.fieldOfView = camera.FieldOfView

	focusedPart = focusPart
	focusedModel = focusModel
	focusedPrompt = payload.focusPrompt
	if (not focusedPrompt or not focusedPrompt:IsA("ProximityPrompt")) and focusPart then
		focusedPrompt = focusPart:FindFirstChild(PROMPT_NAME)
		if (not focusedPrompt or not focusedPrompt:IsA("ProximityPrompt")) and focusModel then
			local promptInModel = focusModel:FindFirstChild(PROMPT_NAME, true)
			if promptInModel and promptInModel:IsA("ProximityPrompt") then
				focusedPrompt = promptInModel
			end
		end
	end
	cacheCaseAnimationState()

	if focusedPrompt then
		focusedPrompt.Enabled = false
	end
	setCasePromptsEnabled(focusModel, false)

	local centerCFrame = focusPart.CFrame
	local size = focusPart.Size
	if focusModel then
		local modelCFrame, modelSize = focusModel:GetBoundingBox()
		centerCFrame = modelCFrame
		size = modelSize
	end

	focusCenter = centerCFrame.Position
	focusExitRadius = math.max(8, size.Magnitude * 1.25)

	local maxAxis = math.max(size.X, size.Y, size.Z)
	local frontOffset = centerCFrame.LookVector * (maxAxis * 2.2)
	local heightOffset = Vector3.new(0, maxAxis * 0.55, 0)
	local targetPosition = focusCenter + frontOffset + heightOffset
	local targetLook = focusCenter + Vector3.new(0, size.Y * 0.2, 0)
	local targetCFrame = CFrame.lookAt(targetPosition, targetLook)

	camera.CameraType = Enum.CameraType.Scriptable

	activeTween = TweenService:Create(camera, TweenInfo.new(FOCUS_TWEEN_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
		CFrame = targetCFrame,
		FieldOfView = 52,
	})
	activeTween:Play()

	focusActive = true

	local _rewards = payload.rewards
	local _winnerIndex = payload.winnerIndex
	task.spawn(function()
		playOpeningSequence(_rewards, _winnerIndex)
	end)
end

focusRemote.OnClientEvent:Connect(beginFocus)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if not focusActive then
		return
	end

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		stopFocusIfNearCase(UserInputService:GetMouseLocation())
		return
	end

	if input.UserInputType == Enum.UserInputType.Touch then
		stopFocusIfNearCase(input.Position)
		return
	end

	if input.KeyCode == Enum.KeyCode.Escape then
		restoreCamera()
	end
end)

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	if not focusActive then
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
end)
