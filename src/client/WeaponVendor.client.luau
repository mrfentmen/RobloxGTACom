local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local inventoryFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getInventorySnapshotRemote = inventoryFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local inventoryActionRemote = inventoryFolder:WaitForChild(InventoryRemotes.Action)
local inventoryUpdatedRemote = inventoryFolder:WaitForChild(InventoryRemotes.Updated)
local vendorOpenedRemote = inventoryFolder:WaitForChild(InventoryRemotes.VendorOpened)
local repairOpenedRemote = inventoryFolder:WaitForChild(InventoryRemotes.RepairOpened)
local weaponCasePurchasedRemote = inventoryFolder:WaitForChild(InventoryRemotes.WeaponCasePurchased)
local inventoryNoticeRemote = inventoryFolder:WaitForChild(InventoryRemotes.Notice)

local moneyFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getMoneySnapshotRemote = moneyFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local moneyUpdatedRemote = moneyFolder:WaitForChild(MoneyRemotes.Updated)

local TAG_CRATE_ROOT = "WeaponCrateGUI"
local CASE_PREVIEW_FOLDER = ReplicatedStorage:WaitForChild("WeaponCase")
local CRATE_SPAWN_TAG = "CrateSpwan"
local CRATE_SPAWN_TAG_FALLBACK = "CrateSpawn"
local CASE_MODEL_NAME_BY_ID = {
	streetcase = "StreetCase",
	gangcase = "GangCase",
	tacticalcase = "TacticalCase",
	crimeordcase = "CrimeLordCase",
	viparsenacase = "VIPArsenalCase",
}
local CASE_FADE_TIME = 0.18
local CASE_CLOSE_TWEEN_TIME = 0.55
local CASE_CLOSE_HOLD_AFTER_ROULETTE = 2.0
local _CASE_CAMERA_FOCUS_TWEEN_TIME = 0.4
local CASE_CAMERA_FOV = 52
local DEBUG_CASE_CAMERA = true
local CASE_CAMERA_DEBUG_LOG_INTERVAL = 0.2
local PREVIEW_TOOLS_FOLDER_NAME = "WeaponCasePreviewTools"
local ROULETTE_SPIN_COUNT = 12
local ROULETTE_WINNER_HOLD_SECONDS = 2.0
local ROULETTE_STEP_BASE_DELAY = 0.03
local ROULETTE_STEP_SLOWDOWN = 0.45

local crateUi = {
	root = nil,
	buyPanel = nil,
	confirmPanel = nil,
	buyButton = nil,
	buyCloseButton = nil,
	leftButton = nil,
	rightButton = nil,
	confirmYesButton = nil,
	confirmNoButton = nil,
	confirmCloseButton = nil,
	weaponCaseText = nil,
	buyCostAmount = nil,
	confirmCaseAmount = nil,
	gateBlocker = nil,
	gateBlockerText = nil,
	previewModel = nil,
	previewSpawn = nil,
	previewBaseTransparencyByPart = nil,
	roulettePreviewModel = nil,
	rouletteBillboard = nil,
}

local crateUiConnections = {}
local crateCaseIds = {}
local crateSelectionIndex = 1
local pendingPurchaseCaseId = nil
local currentWallet = 0
local rouletteSpinToken = 0
local closeAndFadeCaseModel
local restoreGameplayCamera

local caseCameraActive = false
local caseCameraTween = nil
local cameraLockedCFrame = nil
local CASE_CAMERA_BIND_NAME = "WeaponVendorCaseCameraLock"
local caseCameraDebugLastLogAt = 0
local caseWatchdogToken = 0
local caseSequenceActive = false
local CASE_SEQUENCE_TIMEOUT = 15
local hiddenCharacterParts = {}
local savedCamera = {
	cameraType = nil,
	cameraSubject = nil,
	cframe = nil,
	fieldOfView = nil,
}

local function setLocalCharacterHidden(hidden)
	local character = localPlayer.Character
	if not character then
		return
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			if hidden then
				if hiddenCharacterParts[descendant] == nil then
					hiddenCharacterParts[descendant] = descendant.LocalTransparencyModifier
				end
				descendant.LocalTransparencyModifier = 1
			else
				local original = hiddenCharacterParts[descendant]
				if original ~= nil then
					descendant.LocalTransparencyModifier = original
					hiddenCharacterParts[descendant] = nil
				end
			end
		end
	end

	if not hidden then
		table.clear(hiddenCharacterParts)
	end
end

local function getCameraSubjectName(subject)
	if not subject then
		return "nil"
	end
	local ok, fullName = pcall(function()
		return subject:GetFullName()
	end)
	if ok and fullName then
		return fullName
	end
	return tostring(subject)
end

local function logCaseCamera(message)
	if not DEBUG_CASE_CAMERA then
		return
	end
	print(string.format("[WeaponVendorCameraDebug] %s", message))
end

local function findTaggedCrateGuiRoot()
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_CRATE_ROOT)) do
		if tagged:IsDescendantOf(playerGui) then
			return tagged
		end
	end
	return nil
end

local function findDescendantByName(rootInstance, name)
	if not rootInstance then
		return nil
	end
	for _, descendant in ipairs(rootInstance:GetDescendants()) do
		if descendant.Name == name then
			return descendant
		end
	end
	return nil
end

local function findTaggedInRoot(rootInstance, tagName)
	if not rootInstance then
		return nil
	end
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged == rootInstance or tagged:IsDescendantOf(rootInstance) then
			return tagged
		end
	end
	return nil
end

local function findFirstTextDescendant(rootInstance)
	if not rootInstance then
		return nil
	end
	if rootInstance:IsA("TextLabel") or rootInstance:IsA("TextButton") or rootInstance:IsA("TextBox") then
		return rootInstance
	end
	for _, descendant in ipairs(rootInstance:GetDescendants()) do
		if descendant:IsA("TextLabel") or descendant:IsA("TextButton") or descendant:IsA("TextBox") then
			return descendant
		end
	end
	return nil
end

local function setGuiInstanceVisible(instance, visible)
	if not instance then
		return
	end
	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
		return
	end
	if instance:IsA("GuiObject") then
		instance.Visible = visible
		local current = instance.Parent
		while current do
			if current:IsA("ScreenGui") then
				current.Enabled = visible
				break
			end
			current = current.Parent
		end
	end
end

local function disconnectCrateUiConnections()
	for _, connection in ipairs(crateUiConnections) do
		connection:Disconnect()
	end
	table.clear(crateUiConnections)
end

local function setTextOnInstance(instance, text)
	if not instance then
		return
	end
	if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		instance.Text = tostring(text)
	end
end

local function getCaseModelTemplate(caseId)
	local modelName = CASE_MODEL_NAME_BY_ID[caseId]
	if not modelName then
		return nil
	end
	local template = CASE_PREVIEW_FOLDER:FindFirstChild(modelName)
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

local function getModelParts(model)
	local parts = {}
	if not model then
		return parts
	end
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		end
	end
	return parts
end

local function cleanupRoulettePreview(invalidateSpin)
	if invalidateSpin ~= false then
		rouletteSpinToken += 1
	end
	if crateUi.roulettePreviewModel then
		crateUi.roulettePreviewModel:Destroy()
		crateUi.roulettePreviewModel = nil
	end
	if crateUi.rouletteBillboard then
		crateUi.rouletteBillboard:Destroy()
		crateUi.rouletteBillboard = nil
	end
end

local function focusCameraOnCase(caseModel)
	local camera = Workspace.CurrentCamera
	if not camera or not caseModel then
		return
	end

	if caseCameraTween then
		caseCameraTween:Cancel()
		caseCameraTween = nil
	end
	RunService:UnbindFromRenderStep(CASE_CAMERA_BIND_NAME)

	if not caseCameraActive then
		savedCamera.cameraType = camera.CameraType
		savedCamera.cameraSubject = camera.CameraSubject
		savedCamera.cframe = camera.CFrame
		savedCamera.fieldOfView = camera.FieldOfView
	end

	local centerCFrame, size = caseModel:GetBoundingBox()
	local focusCenter = centerCFrame.Position
	local maxAxis = math.max(size.X, size.Y, size.Z)
	local frontOffset = centerCFrame.LookVector * (maxAxis * 1.4)
	local heightOffset = Vector3.new(0, maxAxis * 1.1, 0)
	local targetPosition = focusCenter + frontOffset + heightOffset
	cameraLockedCFrame = CFrame.lookAt(targetPosition, focusCenter)
	caseCameraDebugLastLogAt = 0

	logCaseCamera(string.format(
		"Focus begin | case=%s | savedType=%s | savedSubject=%s | targetPos=(%.2f, %.2f, %.2f) | focusCenter=(%.2f, %.2f, %.2f)",
		caseModel:GetFullName(),
		tostring(savedCamera.cameraType),
		getCameraSubjectName(savedCamera.cameraSubject),
		targetPosition.X,
		targetPosition.Y,
		targetPosition.Z,
		focusCenter.X,
		focusCenter.Y,
		focusCenter.Z
	))

	camera.CameraType = Enum.CameraType.Scriptable
	camera.CameraSubject = nil
	camera.CFrame = cameraLockedCFrame
	camera.FieldOfView = CASE_CAMERA_FOV
	setLocalCharacterHidden(true)
	caseCameraActive = true

	-- Run after the default camera update so the case camera cannot be overridden.
	RunService:BindToRenderStep(CASE_CAMERA_BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function()
		if not caseCameraActive or not cameraLockedCFrame then
			RunService:UnbindFromRenderStep(CASE_CAMERA_BIND_NAME)
			logCaseCamera("RenderStep unbound (inactive or missing locked cframe)")
			return
		end

		local activeCamera = Workspace.CurrentCamera
		if not activeCamera then
			return
		end

		if DEBUG_CASE_CAMERA then
			local now = os.clock()
			local subjectName = getCameraSubjectName(activeCamera.CameraSubject)
			local posDrift = (activeCamera.CFrame.Position - cameraLockedCFrame.Position).Magnitude
			local lookDrift = (activeCamera.CFrame.LookVector - cameraLockedCFrame.LookVector).Magnitude
			local shouldLog = activeCamera.CameraType ~= Enum.CameraType.Scriptable
				or activeCamera.CameraSubject ~= nil
				or posDrift > 0.05
				or lookDrift > 0.01

			if shouldLog and (now - caseCameraDebugLastLogAt) >= CASE_CAMERA_DEBUG_LOG_INTERVAL then
				caseCameraDebugLastLogAt = now
				logCaseCamera(string.format(
					"Override detected BEFORE lock | type=%s | subject=%s | posDrift=%.3f | lookDrift=%.3f | fov=%.2f",
					tostring(activeCamera.CameraType),
					subjectName,
					posDrift,
					lookDrift,
					activeCamera.FieldOfView
				))
			end
		end

		activeCamera.CameraType = Enum.CameraType.Scriptable
		activeCamera.CameraSubject = nil
		activeCamera.CFrame = cameraLockedCFrame
		activeCamera.FieldOfView = CASE_CAMERA_FOV
	end)
end

restoreGameplayCamera = function()
	if not caseCameraActive then
		return
	end
	caseCameraActive = false
	caseSequenceActive = false
	cameraLockedCFrame = nil
	setLocalCharacterHidden(false)
	logCaseCamera("Restore begin")

	RunService:UnbindFromRenderStep(CASE_CAMERA_BIND_NAME)
	if caseCameraTween then
		caseCameraTween:Cancel()
		caseCameraTween = nil
	end

	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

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

	logCaseCamera(string.format(
		"Restore complete | type=%s | subject=%s | fov=%.2f",
		tostring(camera.CameraType),
		getCameraSubjectName(camera.CameraSubject),
		camera.FieldOfView
	))
end

local function findToolTemplate(itemId)
	if typeof(itemId) ~= "string" or itemId == "" then
		return nil
	end

	local wanted = string.lower(itemId)
	local roots = {
		ReplicatedStorage:FindFirstChild(PREVIEW_TOOLS_FOLDER_NAME),
		ReplicatedStorage:FindFirstChild("Tools"),
	}

	for _, root in ipairs(roots) do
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

local function showRouletteRewardPreview(itemId)
	if not crateUi.previewSpawn then
		return
	end

	if crateUi.roulettePreviewModel then
		crateUi.roulettePreviewModel:Destroy()
		crateUi.roulettePreviewModel = nil
	end

	local previewModel = Instance.new("Model")
	previewModel.Name = "CrateRoulettePreview"
	previewModel.Parent = Workspace

	local spawnCFrame = nil
	if crateUi.previewSpawn:IsA("BasePart") then
		spawnCFrame = crateUi.previewSpawn.CFrame
	elseif crateUi.previewSpawn:IsA("Attachment") then
		spawnCFrame = crateUi.previewSpawn.WorldCFrame
	elseif crateUi.previewSpawn:IsA("Model") then
		local primary = crateUi.previewSpawn.PrimaryPart or crateUi.previewSpawn:FindFirstChildWhichIsA("BasePart", true)
		if primary then
			spawnCFrame = primary.CFrame
		end
	end
	if not spawnCFrame then
		previewModel:Destroy()
		return
	end

	local displayCFrame = spawnCFrame * CFrame.new(0, 2.2, 0)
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
		warn(string.format("[WeaponVendorFlow][Client] Roulette fallback preview for itemId=%s (tool template not found)", tostring(itemId)))
		local fallbackPart = Instance.new("Part")
		fallbackPart.Name = "FallbackPreview"
		fallbackPart.Size = Vector3.new(2.0, 0.6, 2.6)
		fallbackPart.Color = Color3.fromRGB(255, 214, 102)
		fallbackPart.Material = Enum.Material.Neon
		fallbackPart.Anchored = true
		fallbackPart.CanCollide = false
		fallbackPart.CanTouch = false
		fallbackPart.CanQuery = false
		fallbackPart.Parent = previewModel
		pivotPart = fallbackPart
	end

	previewModel.PrimaryPart = pivotPart
	local camera = Workspace.CurrentCamera
	local cameraRight = camera and camera.CFrame.RightVector or nil
	local sideDirection = horizontalized(cameraRight or spawnCFrame.RightVector, Vector3.new(1, 0, 0))
	local uprightSideCFrame = CFrame.lookAt(displayCFrame.Position, displayCFrame.Position + sideDirection, Vector3.yAxis)
	previewModel:PivotTo(uprightSideCFrame)
	crateUi.roulettePreviewModel = previewModel

	if crateUi.rouletteBillboard then
		crateUi.rouletteBillboard:Destroy()
		crateUi.rouletteBillboard = nil
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "RouletteLabel"
	billboard.Size = UDim2.fromOffset(320, 68)
	billboard.AlwaysOnTop = true
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 1.3, 0)
	billboard.Adornee = pivotPart
	billboard.Parent = previewModel

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 0.25
	label.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 26
	label.TextColor3 = Color3.fromRGB(244, 247, 255)
	label.TextStrokeTransparency = 0.45
	label.Text = InventoryConfig.getDisplayName(itemId)
	label.Parent = billboard

	crateUi.rouletteBillboard = billboard
end

local function startPurchaseRoulette(caseId, winnerItemId, caseModel)
	local caseDef = InventoryConfig.getWeaponCaseDefinition(caseId)
	local rewards = caseDef and caseDef.rewards or nil
	if typeof(rewards) ~= "table" or #rewards == 0 then
		warn(string.format("[WeaponVendorFlow][Client] Roulette skipped: no rewards table for caseId=%s", tostring(caseId)))
		return
	end

	local winnerIndex = nil
	if typeof(winnerItemId) == "string" and winnerItemId ~= "" then
		for i, reward in ipairs(rewards) do
			if typeof(reward) == "table" and reward.itemId == winnerItemId then
				winnerIndex = i
				break
			end
		end
	end
	if not winnerIndex then
		winnerIndex = math.random(1, #rewards)
		local fallbackReward = rewards[winnerIndex]
		if typeof(fallbackReward) == "table" then
			winnerItemId = fallbackReward.itemId
		end
	end

	cleanupRoulettePreview()
	local spinToken = rouletteSpinToken

	-- Skip Crate Spinning game pass: reveal the won item immediately (no roulette),
	-- then run the SAME close path so the camera lock is always released.
	if localPlayer:GetAttribute("GP_SkipCrate") == true then
		task.spawn(function()
			showRouletteRewardPreview(winnerItemId)
			if winnerItemId then
				print(string.format("[WeaponVendorFlow][Client] Skip-crate winner: %s", InventoryConfig.getDisplayName(winnerItemId)))
			end
			task.wait(1.5)
			if spinToken ~= rouletteSpinToken then
				return
			end
			cleanupRoulettePreview(false)
			task.wait(0.4)
			if spinToken ~= rouletteSpinToken then
				return
			end
			if closeAndFadeCaseModel then
				closeAndFadeCaseModel(caseModel)
			end
		end)
		return
	end

	task.spawn(function()
		local spinList = {}
		for i = 1, ROULETTE_SPIN_COUNT do
			spinList[i] = rewards[math.random(1, #rewards)]
		end
		spinList[ROULETTE_SPIN_COUNT + 1] = rewards[winnerIndex]

		local totalSteps = #spinList
		for i, reward in ipairs(spinList) do
			if spinToken ~= rouletteSpinToken then
				return
			end
			if typeof(reward) == "table" then
				showRouletteRewardPreview(reward.itemId)
			end

			local t = (i - 1) / math.max(totalSteps - 1, 1)
			task.wait(ROULETTE_STEP_BASE_DELAY + t * t * ROULETTE_STEP_SLOWDOWN)
		end

		if spinToken ~= rouletteSpinToken then
			return
		end

		if winnerItemId then
			print(string.format("[WeaponVendorFlow][Client] Roulette winner: %s", InventoryConfig.getDisplayName(winnerItemId)))
		end
		task.wait(ROULETTE_WINNER_HOLD_SECONDS)
		if spinToken ~= rouletteSpinToken then
			return
		end
		cleanupRoulettePreview(false)

		task.wait(CASE_CLOSE_HOLD_AFTER_ROULETTE)
		if spinToken ~= rouletteSpinToken then
			return
		end
		if closeAndFadeCaseModel then
			closeAndFadeCaseModel(caseModel)
		end
	end)
end

local function resolveInstancePosition(instance)
	if not instance then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance.Position
	end
	if instance:IsA("Attachment") then
		return instance.WorldPosition
	end
	if instance:IsA("Model") then
		local primary = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
		if primary then
			return primary.Position
		end
	end
	return nil
end

local function resolveSpawnCFrame(instance)
	if not instance then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance.CFrame
	end
	if instance:IsA("Attachment") then
		return instance.WorldCFrame
	end
	if instance:IsA("Model") then
		local primary = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
		if primary then
			return primary.CFrame
		end
	end
	return nil
end

local function resolveSpawnSurfaceY(instance)
	if not instance then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance.Position.Y + (instance.Size.Y * 0.5)
	end
	if instance:IsA("Attachment") then
		return instance.WorldPosition.Y
	end
	if instance:IsA("Model") then
		local primary = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
		if primary then
			return primary.Position.Y + (primary.Size.Y * 0.5)
		end
	end
	return nil
end

local function getTaggedInstances(tagName)
	local instances = CollectionService:GetTagged(tagName)
	if instances and #instances > 0 then
		return instances
	end
	return {}
end

local function resolveNearestCrateSpawn()
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local playerPosition = rootPart and rootPart.Position or nil
	local nearest = nil
	local nearestDistance = math.huge

	for _, tagName in ipairs({ CRATE_SPAWN_TAG, CRATE_SPAWN_TAG_FALLBACK }) do
		for _, instance in ipairs(getTaggedInstances(tagName)) do
			local instancePosition = resolveInstancePosition(instance)
			if instancePosition then
				if not playerPosition then
					return instance
				end
				local distance = (instancePosition - playerPosition).Magnitude
				if distance < nearestDistance then
					nearest = instance
					nearestDistance = distance
				end
			end
		end
		if nearest then
			break
		end
	end

	return nearest
end

local function fadeModelTo(model, targetTransparency, duration, baseTransparencyByPart)
	if not model then
		return {}
	end
	local tweens = {}
	for _, part in ipairs(getModelParts(model)) do
		local finalTransparency = targetTransparency
		if baseTransparencyByPart and targetTransparency <= 0 then
			local baseValue = baseTransparencyByPart[part]
			if typeof(baseValue) == "number" then
				finalTransparency = baseValue
			end
		end
		local tween = TweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = finalTransparency,
		})
		tween:Play()
		table.insert(tweens, tween)
	end
	return tweens
end

local function showClosedCasePreview(caseId)
	crateUi.previewSpawn = crateUi.previewSpawn or resolveNearestCrateSpawn()
	if not crateUi.previewSpawn then
		warn("[WeaponVendorFlow][Client] Missing tagged CrateSpwan/CrateSpawn instance for world preview")
		return
	end

	cleanupRoulettePreview()

	local previousModel = crateUi.previewModel
	if previousModel then
		fadeModelTo(previousModel, 1, CASE_FADE_TIME)
		task.delay(CASE_FADE_TIME, function()
			if previousModel and previousModel.Parent then
				previousModel:Destroy()
			end
		end)
	end

	local template = getCaseModelTemplate(caseId)
	if not template then
		warn(string.format("[WeaponVendorFlow][Client] Missing closed case model for caseId=%s", tostring(caseId)))
		crateUi.previewModel = nil
		return
	end

	local previewModel = template:Clone()
	previewModel.Name = "CurrentCasePreview"
	previewModel.Parent = Workspace
	local baseTransparencyByPart = {}
	local spawnCFrame = resolveSpawnCFrame(crateUi.previewSpawn)
	if spawnCFrame then
		previewModel:PivotTo(spawnCFrame)
		local boundingCFrame, boundingSize = previewModel:GetBoundingBox()
		local currentBottomY = boundingCFrame.Position.Y - (boundingSize.Y * 0.5)
		local targetSurfaceY = resolveSpawnSurfaceY(crateUi.previewSpawn) or spawnCFrame.Position.Y
		local lift = (targetSurfaceY - currentBottomY) + 0.02
		if math.abs(lift) > 0.001 then
			previewModel:PivotTo(previewModel:GetPivot() + Vector3.new(0, lift, 0))
		end
	end
	for _, part in ipairs(getModelParts(previewModel)) do
		baseTransparencyByPart[part] = part.Transparency
		if part.Name == "SpawnLocation" then
			baseTransparencyByPart[part] = 1
		end
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Transparency = 1
	end

	crateUi.previewModel = previewModel
	crateUi.previewBaseTransparencyByPart = baseTransparencyByPart
	fadeModelTo(previewModel, 0, CASE_FADE_TIME, baseTransparencyByPart)
end

local function tweenCasePartToCFrame(part, targetCFrame, duration)
	if not part or not targetCFrame then
		return nil
	end
	local tween = TweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = targetCFrame,
	})
	tween:Play()
	return tween
end

closeAndFadeCaseModel = function(caseModel)
	if not caseModel or not caseModel.Parent then
		return
	end

	local latches = caseModel:FindFirstChild("Latches")
	local top = caseModel:FindFirstChild("Top")

	local closeTop = nil
	if top and top:IsA("BasePart") then
		local pivot = top.PivotOffset
		closeTop = top.CFrame * pivot * CFrame.Angles(math.rad(-110), 0, 0) * pivot:Inverse()
	end

	local closeLatches = nil
	if latches and latches:IsA("BasePart") then
		local pivot = latches.PivotOffset
		closeLatches = latches.CFrame * pivot * CFrame.Angles(math.rad(30), 0, 0) * pivot:Inverse()
	end

	local function fadeAndCleanup()
		fadeModelTo(caseModel, 1, CASE_FADE_TIME)
		task.delay(CASE_FADE_TIME, function()
			if caseModel and caseModel.Parent then
				caseModel:Destroy()
			end
			if crateUi.previewModel == caseModel then
				crateUi.previewModel = nil
				crateUi.previewBaseTransparencyByPart = nil
			end
			inventoryActionRemote:FireServer({ action = "CloseVendor" })
			if restoreGameplayCamera then
				restoreGameplayCamera()
			end
		end)
	end

	local topTween = tweenCasePartToCFrame(top, closeTop, CASE_CLOSE_TWEEN_TIME)
	if topTween then
		topTween.Completed:Connect(function()
			local latchesTween = tweenCasePartToCFrame(latches, closeLatches, CASE_CLOSE_TWEEN_TIME)
			if latchesTween then
				latchesTween.Completed:Connect(fadeAndCleanup)
			else
				fadeAndCleanup()
			end
		end)
	else
		local latchesTween = tweenCasePartToCFrame(latches, closeLatches, CASE_CLOSE_TWEEN_TIME)
		if latchesTween then
			latchesTween.Completed:Connect(fadeAndCleanup)
		else
			fadeAndCleanup()
		end
	end
end

local function playPurchasedCaseOpenSequence(caseModel, onOpened)
	if not caseModel then
		return
	end

	local latches = caseModel:FindFirstChild("Latches")
	local top = caseModel:FindFirstChild("Top")

	local openTop = nil
	if top and top:IsA("BasePart") then
		local pivot = top.PivotOffset
		openTop = top.CFrame * pivot * CFrame.Angles(math.rad(110), 0, 0) * pivot:Inverse()
	end

	local openLatches = nil
	if latches and latches:IsA("BasePart") then
		local pivot = latches.PivotOffset
		openLatches = latches.CFrame * pivot * CFrame.Angles(math.rad(-30), 0, 0) * pivot:Inverse()
	end

	local latchesTween = tweenCasePartToCFrame(latches, openLatches, 0.55)
	if latchesTween and top and openTop then
		latchesTween.Completed:Connect(function()
			local topTween = tweenCasePartToCFrame(top, openTop, 0.65)
			if topTween and onOpened then
				topTween.Completed:Connect(onOpened)
			elseif onOpened then
				onOpened()
			end
		end)
	elseif top and openTop then
		local topTween = tweenCasePartToCFrame(top, openTop, 0.65)
		if topTween and onOpened then
			topTween.Completed:Connect(onOpened)
		elseif onOpened then
			onOpened()
		end
	elseif onOpened then
		onOpened()
	end
end

local function resolveSelectedCaseId()
	return crateCaseIds[crateSelectionIndex]
end

local function getOrderedCaseIds()
	local caseIds = InventoryConfig.getWeaponCaseIds()
	table.sort(caseIds, function(a, b)
		local aPrice = InventoryConfig.getWeaponCaseWalletPrice(a)
		local bPrice = InventoryConfig.getWeaponCaseWalletPrice(b)
		if aPrice == bPrice then
			return tostring(a) < tostring(b)
		end
		return aPrice < bPrice
	end)
	return caseIds
end

local function refreshCrateArrowVisibility()
	local hasCases = #crateCaseIds > 0
	if crateUi.leftButton and crateUi.leftButton:IsA("GuiObject") then
		local canGoLeft = hasCases and crateSelectionIndex > 1
		crateUi.leftButton.Visible = canGoLeft
		crateUi.leftButton.Active = canGoLeft
		if crateUi.leftButton:IsA("GuiButton") then
			crateUi.leftButton.AutoButtonColor = canGoLeft
		end
	end
	if crateUi.rightButton and crateUi.rightButton:IsA("GuiObject") then
		local canGoRight = hasCases and crateSelectionIndex < #crateCaseIds
		crateUi.rightButton.Visible = canGoRight
		crateUi.rightButton.Active = canGoRight
		if crateUi.rightButton:IsA("GuiButton") then
			crateUi.rightButton.AutoButtonColor = canGoRight
		end
	end
end

local function updateCrateTexts()
	local caseId = resolveSelectedCaseId()
	if not caseId then
		refreshCrateArrowVisibility()
		return
	end

	local caseName = InventoryConfig.getWeaponCaseDisplayName(caseId)
	local price = InventoryConfig.getWeaponCaseWalletPrice(caseId)

	setTextOnInstance(crateUi.weaponCaseText, caseName)
	setTextOnInstance(crateUi.buyCostAmount, string.format("$%d", price))
	setTextOnInstance(crateUi.confirmCaseAmount, string.format("$%d", price))
	showClosedCasePreview(caseId)
	if crateUi.previewModel and crateUi.previewModel.Parent then
		focusCameraOnCase(crateUi.previewModel)
	end
	refreshCrateArrowVisibility()
end

local function showCrateBuyPanel()
	setGuiInstanceVisible(crateUi.buyPanel, true)
	setGuiInstanceVisible(crateUi.confirmPanel, false)
	setGuiInstanceVisible(crateUi.gateBlocker, false)
	updateCrateTexts()
	if crateUi.root then
		setGuiInstanceVisible(crateUi.root, true)
	end
	print(string.format("[WeaponVendorFlow][Client] Showing BuyCrate for caseId=%s index=%d", tostring(resolveSelectedCaseId()), crateSelectionIndex))
end

local function showCrateConfirmPanel()
	setGuiInstanceVisible(crateUi.buyPanel, false)
	setGuiInstanceVisible(crateUi.confirmPanel, true)
	setGuiInstanceVisible(crateUi.gateBlocker, false)
	updateCrateTexts()
	print(string.format("[WeaponVendorFlow][Client] Showing ConfirmBuy for caseId=%s", tostring(resolveSelectedCaseId())))
end

local function showGateBlocker(message)
	setGuiInstanceVisible(crateUi.gateBlocker, true)
	setTextOnInstance(crateUi.gateBlockerText, message)
end

local function hideCrateGuiForRoll()
	setGuiInstanceVisible(crateUi.root, false)
	setGuiInstanceVisible(crateUi.gateBlocker, false)
	print("[WeaponVendorFlow][Client] Hid crate GUI for active roll")
end

local function closeTaggedWeaponCrateGui()
	setGuiInstanceVisible(crateUi.root, false)
	cleanupRoulettePreview()
	if restoreGameplayCamera then
		restoreGameplayCamera()
	end
	if crateUi.previewModel then
		crateUi.previewModel:Destroy()
		crateUi.previewModel = nil
	end
	crateUi.previewBaseTransparencyByPart = nil
	crateUi.previewSpawn = nil
	inventoryActionRemote:FireServer({ action = "CloseVendor" })
	print("[WeaponVendorFlow][Client] Closed tagged crate GUI")
end

local function stepCrateSelection(direction)
	if #crateCaseIds == 0 then
		return
	end
	crateSelectionIndex = math.clamp(crateSelectionIndex + direction, 1, #crateCaseIds)
	showCrateBuyPanel()
end

local function resolveCrateUiRefs()
	crateUi.root = findTaggedCrateGuiRoot()
	crateUi.buyPanel = findDescendantByName(crateUi.root, "BuyCrate")
	crateUi.confirmPanel = findTaggedInRoot(crateUi.root, "ConfirmBuyCrate") or findDescendantByName(crateUi.root, "ConfirmBuy") or findDescendantByName(crateUi.root, "ConfirmBuyCrate")
	crateUi.buyButton = crateUi.buyPanel and findDescendantByName(crateUi.buyPanel, "BuyButton") or nil
	crateUi.buyCloseButton = crateUi.buyPanel and findDescendantByName(crateUi.buyPanel, "CloseButton") or nil
	crateUi.leftButton = crateUi.buyPanel and findDescendantByName(crateUi.buyPanel, "Left") or nil
	crateUi.rightButton = crateUi.buyPanel and findDescendantByName(crateUi.buyPanel, "Right") or nil
	crateUi.weaponCaseText = crateUi.buyPanel and findDescendantByName(crateUi.buyPanel, "WeaponCaseText") or nil
	crateUi.buyCostAmount = crateUi.buyPanel and findDescendantByName(crateUi.buyPanel, "CostAmount") or nil
	crateUi.confirmYesButton = crateUi.confirmPanel and (findTaggedInRoot(crateUi.confirmPanel, "AcceptPurchase") or findDescendantByName(crateUi.confirmPanel, "AcceptPurchase") or findDescendantByName(crateUi.confirmPanel, "Yes")) or nil
	crateUi.confirmNoButton = crateUi.confirmPanel and (findTaggedInRoot(crateUi.confirmPanel, "DeclinePurchase") or findDescendantByName(crateUi.confirmPanel, "DeclinePurchase") or findDescendantByName(crateUi.confirmPanel, "No")) or nil
	crateUi.confirmCloseButton = crateUi.confirmPanel and (findTaggedInRoot(crateUi.confirmPanel, "CloseBuyCrate") or findDescendantByName(crateUi.confirmPanel, "CloseBuyCrate") or findDescendantByName(crateUi.confirmPanel, "CloseButton")) or nil
	crateUi.confirmCaseAmount = crateUi.confirmPanel and (findTaggedInRoot(crateUi.confirmPanel, "CaseAmount") or findDescendantByName(crateUi.confirmPanel, "CaseAmount")) or nil
	crateUi.gateBlocker = crateUi.confirmPanel and findTaggedInRoot(crateUi.confirmPanel, "GateBlocker") or nil
	crateUi.gateBlockerText = findFirstTextDescendant(crateUi.gateBlocker)

	print(string.format(
		"[WeaponVendorFlow][Client] Resolved crate UI root=%s buy=%s confirm=%s",
		tostring(crateUi.root ~= nil),
		tostring(crateUi.buyPanel ~= nil),
		tostring(crateUi.confirmPanel ~= nil)
	))
	if crateUi.root then
		local names = {}
		for _, descendant in ipairs(crateUi.root:GetDescendants()) do
			table.insert(names, descendant.Name)
		end
		table.sort(names)
		print("[WeaponVendorFlow][Client] Crate UI descendants: " .. table.concat(names, ", "))
	end
end

local function wireCrateUi()
	disconnectCrateUiConnections()
	if crateUi.buyButton then
		table.insert(crateUiConnections, crateUi.buyButton.Activated:Connect(showCrateConfirmPanel))
	end
	if crateUi.buyCloseButton then
		table.insert(crateUiConnections, crateUi.buyCloseButton.Activated:Connect(closeTaggedWeaponCrateGui))
	end
	if crateUi.leftButton then
		table.insert(crateUiConnections, crateUi.leftButton.Activated:Connect(function()
			stepCrateSelection(-1)
		end))
	end
	if crateUi.rightButton then
		table.insert(crateUiConnections, crateUi.rightButton.Activated:Connect(function()
			stepCrateSelection(1)
		end))
	end
	if crateUi.confirmYesButton then
		table.insert(crateUiConnections, crateUi.confirmYesButton.Activated:Connect(function()
			local caseId = resolveSelectedCaseId()
			if not caseId then
				warn("[WeaponVendorFlow][Client] Confirm clicked with no selected case")
				showCrateBuyPanel()
				return
			end

			local cost = InventoryConfig.getWeaponCaseWalletPrice(caseId)
			if currentWallet < cost then
				local shortfall = cost - currentWallet
				local caseName = InventoryConfig.getWeaponCaseDisplayName(caseId)
				showGateBlocker(string.format("Cannot buy %s: you need $%d more.", caseName, shortfall))
				return
			end

			pendingPurchaseCaseId = caseId
			inventoryActionRemote:FireServer({ action = "BuyWeaponCase", caseId = caseId })
			hideCrateGuiForRoll()
		end))
	end
	if crateUi.confirmNoButton then
		table.insert(crateUiConnections, crateUi.confirmNoButton.Activated:Connect(showCrateBuyPanel))
	end
	if crateUi.confirmCloseButton then
		table.insert(crateUiConnections, crateUi.confirmCloseButton.Activated:Connect(closeTaggedWeaponCrateGui))
	end
	print(string.format("[WeaponVendorFlow][Client] Wired crate UI buttons buy=%s left=%s right=%s yes=%s no=%s",
		tostring(crateUi.buyButton ~= nil),
		tostring(crateUi.leftButton ~= nil),
		tostring(crateUi.rightButton ~= nil),
		tostring(crateUi.confirmYesButton ~= nil),
		tostring(crateUi.confirmNoButton ~= nil)
	))
end

local function openTaggedWeaponCrateGui()
	crateCaseIds = getOrderedCaseIds()
	crateSelectionIndex = math.clamp(crateSelectionIndex, 1, math.max(#crateCaseIds, 1))

	resolveCrateUiRefs()
	if not crateUi.root then
		warn("[WeaponVendorFlow][Client] No WeaponCrateGUI tag found in PlayerGui")
		return false
	end
	if not crateUi.buyPanel then
		warn("[WeaponVendorFlow][Client] No BuyCrate panel found under WeaponCrateGUI")
		return false
	end
	if not crateUi.confirmPanel then
		warn("[WeaponVendorFlow][Client] No ConfirmBuy/ConfirmBuyCrate panel found under WeaponCrateGUI")
		return false
	end

	wireCrateUi()
	showCrateBuyPanel()

	print(string.format("[WeaponVendorFlow][Client] Opened tagged crate GUI root=%s caseCount=%d", crateUi.root:GetFullName(), #crateCaseIds))

	return true
end

-- RepairTable GUI elements resolved from the tagged ScreenGui (tag = "RepairTable")
local screenGui = nil
local title = nil
local secondaryTitle = nil
local walletLabel = nil
local hintLabel = nil
local closeButton = nil
local list = nil         -- ScrollingFrame that item rows are parented into
local statusLabel = nil
local itemTemplate = nil -- "Item" frame used as clone template
-- Vendor/case containers are not present in the RepairTable GUI; kept as nil for render() guards
local caseContainer = nil
local caseList = nil
local weaponsTabButton = nil
local cratesTabButton = nil
local repairGuiWired = false

local function findAndResolveRepairGui()
	for _, tagged in ipairs(CollectionService:GetTagged("RepairTable")) do
		if tagged:IsDescendantOf(playerGui) and tagged:IsA("ScreenGui") then
			screenGui = tagged
			title       = tagged:FindFirstChild("Title",        true)
			secondaryTitle = tagged:FindFirstChild("RepairTitle", true)
			walletLabel = tagged:FindFirstChild("WalletLabel",  true)
			hintLabel   = tagged:FindFirstChild("HintLabel",    true)
			closeButton = tagged:FindFirstChild("CloseButton",  true)
			statusLabel = tagged:FindFirstChild("StatusLabel",  true)
			local listFrame = tagged:FindFirstChild("List", true)
			list = listFrame
			if listFrame then
				itemTemplate = listFrame:FindFirstChild("Item")
				if itemTemplate then
					itemTemplate.Visible = false
				end
			end
			return true
		end
	end
	warn("[RepairTable] No ScreenGui tagged 'RepairTable' found in PlayerGui")
	return false
end

local opened = false
local openMode = "vendor"
local noticeToken = 0
local currentSnapshot = {
	carried = {},
	safe = {},
	weaponMeta = {},
}

local DEFAULT_STATUS_COLOR = Color3.fromRGB(174, 196, 235)
local WARNING_STATUS_COLOR = Color3.fromRGB(231, 199, 113)

local CASE_RARITY_COLORS = {
	Common = Color3.fromRGB(169, 186, 207),
	Uncommon = Color3.fromRGB(128, 212, 154),
	Rare = Color3.fromRGB(117, 165, 255),
	Epic = Color3.fromRGB(230, 141, 255),
	Legendary = Color3.fromRGB(255, 196, 91),
}

local function clearList(container)
	for _, child in ipairs(container:GetChildren()) do
		if child == itemTemplate then
			continue
		end
		if child:IsA("UIListLayout") or child:IsA("UIPadding") or child:IsA("UIGridLayout") then
			continue
		end
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function updateWalletLabel()
	if walletLabel then
		walletLabel.Text = string.format("Wallet: $%d", currentWallet)
	end
end

local function setStatus(message, color, duration)
	noticeToken += 1
	local token = noticeToken
	if statusLabel then
		statusLabel.Text = tostring(message or "")
		statusLabel.TextColor3 = color or DEFAULT_STATUS_COLOR
	end

	if statusLabel and duration and duration > 0 and tostring(message or "") ~= "" then
		task.delay(duration, function()
			if token ~= noticeToken then
				return
			end
			if statusLabel then
				statusLabel.Text = ""
				statusLabel.TextColor3 = DEFAULT_STATUS_COLOR
			end
		end)
	end
end

local function getRepairItemImage(itemId)
	for _, container in ipairs({ localPlayer.Backpack, localPlayer.Character }) do
		if not container then continue end
		for _, tool in ipairs(container:GetChildren()) do
			if not tool:IsA("Tool") then continue end
			local id = tool:GetAttribute("ItemId")
				or tool:GetAttribute("InventoryItemId")
				or tool.Name:lower():gsub("%s+", "")
			if id == itemId and tool.TextureId and tool.TextureId ~= "" then
				return tool.TextureId, nil
			end
		end
	end
	local configImg = InventoryConfig.getImage(itemId)
	if configImg ~= "" then
		return configImg, nil
	end
	return "", InventoryConfig.getDropColor(itemId)
end

local function getCaseRows()
	local rows = {}
	for _, caseId in ipairs(InventoryConfig.getWeaponCaseIds()) do
		table.insert(rows, {
			caseId = caseId,
			name = InventoryConfig.getWeaponCaseDisplayName(caseId),
			rarity = InventoryConfig.getWeaponCaseRarity(caseId),
			walletPrice = InventoryConfig.getWeaponCaseWalletPrice(caseId),
			developerProductId = InventoryConfig.getWeaponCaseDeveloperProductId(caseId),
		})
	end
	return rows
end

local function getLiveToolDurability(itemId)
	for _, container in ipairs({ localPlayer.Backpack, localPlayer.Character }) do
		if not container then
			continue
		end
		for _, tool in ipairs(container:GetChildren()) do
			if not tool:IsA("Tool") then
				continue
			end
			local inferredId = tool:GetAttribute("ItemId")
				or tool:GetAttribute("InventoryItemId")
				or tool.Name:lower():gsub("%s+", "")
			if inferredId == itemId then
				local liveDurability = tool:GetAttribute("Durability")
				local liveMaxDurability = tool:GetAttribute("MaxDurability")
				if typeof(liveDurability) == "number" and typeof(liveMaxDurability) == "number" and liveMaxDurability > 0 then
					return math.floor(liveDurability), math.floor(liveMaxDurability)
				end
			end
		end
	end
	return nil, nil
end

local function getWeaponRows()
	local rows = {}
	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 and InventoryConfig.isWeaponItem(itemId) then
			local meta = currentSnapshot.weaponMeta and currentSnapshot.weaponMeta[itemId] or nil
			local maxDurability = meta and meta.maxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
			local durability = meta and meta.durability or maxDurability
			local liveDurability, liveMaxDurability = getLiveToolDurability(itemId)
			if liveDurability and liveMaxDurability then
				durability = liveDurability
				maxDurability = liveMaxDurability
			end
			durability = math.clamp(math.floor(durability), 0, maxDurability)
			if durability >= maxDurability then
				continue
			end
			local value = InventoryConfig.getWeaponValueForDurability(itemId, durability, maxDurability)
			local repairCost = InventoryConfig.getWeaponRepairCost(itemId)

			table.insert(rows, {
				itemId = itemId,
				name = InventoryConfig.getDisplayName(itemId),
				durability = durability,
				maxDurability = maxDurability,
				value = value,
				repairCost = repairCost,
			})
		end
	end

	table.sort(rows, function(a, b)
		if a.name == b.name then
			return a.itemId < b.itemId
		end
		return a.name < b.name
	end)

	return rows
end

local function render()
	if not opened then
		return
	end
	if not screenGui then
		return
	end

	local isRepairMode = openMode == "repair"
	local isVendorMode = openMode == "vendor"
	if weaponsTabButton then weaponsTabButton.Visible = false end
	if cratesTabButton then cratesTabButton.Visible = false end

	local _showingWeaponsTab = isRepairMode
	if caseContainer then caseContainer.Visible = isVendorMode end
	if hintLabel then
		hintLabel.Text = isRepairMode and "Repair carried weapons."
			or "Buy weapon crates and roll rewards."
	end

	updateWalletLabel()
	if caseList then clearList(caseList) end
	if list then clearList(list) end

	for _, row in ipairs(caseList and getCaseRows() or {}) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 42)
		itemRow.BackgroundColor3 = Color3.fromRGB(45, 56, 74)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = caseList

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = itemRow

		local itemText = Instance.new("TextLabel")
		itemText.BackgroundTransparency = 1
		itemText.Position = UDim2.fromOffset(8, 0)
		itemText.Size = UDim2.new(1, -204, 1, 0)
		itemText.TextXAlignment = Enum.TextXAlignment.Left
		itemText.Font = Enum.Font.Gotham
		itemText.TextSize = 12
		itemText.TextColor3 = CASE_RARITY_COLORS[row.rarity] or Color3.fromRGB(235, 240, 252)
		itemText.Text = string.format("%s  |  %s  |  $%d", row.name, row.rarity, row.walletPrice)
		itemText.Parent = itemRow

		local walletButton = Instance.new("TextButton")
		walletButton.Size = UDim2.fromOffset(92, 28)
		walletButton.Position = UDim2.new(1, -188, 0.5, -14)
		walletButton.BackgroundColor3 = Color3.fromRGB(61, 141, 96)
		walletButton.BorderSizePixel = 0
		walletButton.Text = string.format("Buy $%d", row.walletPrice)
		walletButton.Font = Enum.Font.GothamBold
		walletButton.TextSize = 12
		walletButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		walletButton.Parent = itemRow

		local walletCorner = Instance.new("UICorner")
		walletCorner.CornerRadius = UDim.new(0, 6)
		walletCorner.Parent = walletButton

		local robuxButton = Instance.new("TextButton")
		robuxButton.Size = UDim2.fromOffset(82, 28)
		robuxButton.Position = UDim2.new(1, -88, 0.5, -14)
		robuxButton.BorderSizePixel = 0
		robuxButton.Font = Enum.Font.GothamBold
		robuxButton.TextSize = 12
		robuxButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		robuxButton.Parent = itemRow

		local robuxCorner = Instance.new("UICorner")
		robuxCorner.CornerRadius = UDim.new(0, 6)
		robuxCorner.Parent = robuxButton

		walletButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "BuyWeaponCase", caseId = row.caseId })
		end)

		if row.developerProductId then
			robuxButton.BackgroundColor3 = Color3.fromRGB(78, 114, 191)
			robuxButton.Text = "Robux"
			robuxButton.MouseButton1Click:Connect(function()
				MarketplaceService:PromptProductPurchase(localPlayer, row.developerProductId)
			end)
		else
			robuxButton.BackgroundColor3 = Color3.fromRGB(81, 88, 103)
			robuxButton.Text = "Soon"
			robuxButton.AutoButtonColor = false
			robuxButton.MouseButton1Click:Connect(function()
				setStatus(string.format("%s Robux product is not configured yet.", row.name), WARNING_STATUS_COLOR, 2.8)
			end)
		end
	end

	local rows = getWeaponRows()
	if not list then
		return
	end
	if #rows == 0 then
		local emptyLabel = Instance.new("TextLabel")
		emptyLabel.BackgroundTransparency = 1
		emptyLabel.Size = UDim2.new(1, 0, 0, 24)
		emptyLabel.Text = "No weapons need repair"
		emptyLabel.TextXAlignment = Enum.TextXAlignment.Left
		emptyLabel.Font = Enum.Font.Gotham
		emptyLabel.TextSize = 13
		emptyLabel.TextColor3 = Color3.fromRGB(153, 165, 186)
		emptyLabel.Parent = list
		return
	end

	for _, row in ipairs(rows) do
		if not itemTemplate then
			warn("[RepairTable] Item template not found; skipping row:", row.itemId)
			break
		end
		local clone = itemTemplate:Clone()

		local nameLabel = clone:FindFirstChild("ItemName", true)
		if nameLabel then
			nameLabel.Text = row.name
		end

		local durLabel = clone:FindFirstChild("DurabilityAndRepairCost", true)
			or clone:FindFirstChild("Durabilityandrepaircost", true)
			or clone:FindFirstChild("Durability and repair cost", true)
		if durLabel then
			durLabel.Text = string.format("Durability %d/%d  |  Repair Cost $%d", row.durability, row.maxDurability, row.repairCost)
		end

		local toolImage = clone:FindFirstChild("ToolImage", true)
		if toolImage then
			local img, tint = getRepairItemImage(row.itemId)
			if img ~= "" then
				toolImage.Image = img
				toolImage.ImageColor3 = Color3.fromRGB(255, 255, 255)
			elseif tint then
				toolImage.Image = ""
				toolImage.BackgroundColor3 = tint
			end
		end

		local repairButton = clone:FindFirstChild("RepairButton", true)
		if repairButton then
			repairButton.MouseButton1Click:Connect(function()
				inventoryActionRemote:FireServer({ action = "RepairWeapon", itemId = row.itemId })
			end)
		end

		clone.Visible = true
		clone.Parent = list
	end
end

local function applyInventorySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.carried) ~= "table" then
		return
	end

	currentSnapshot = {
		carried = snapshot.carried,
		safe = typeof(snapshot.safe) == "table" and snapshot.safe or {},
		weaponMeta = typeof(snapshot.weaponMeta) == "table" and snapshot.weaponMeta or {},
	}
	render()
end

local function applyMoneySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.walletMoney) ~= "number" then
		return
	end
	currentWallet = math.max(0, math.floor(snapshot.walletMoney))
	render()
end

local function closeVendorUi()
	if not opened then
		return
	end
	opened = false
	if screenGui then screenGui.Enabled = false end
	setStatus("", DEFAULT_STATUS_COLOR)
	if openMode == "repair" then
		inventoryActionRemote:FireServer({ action = "CloseRepair" })
	else
		inventoryActionRemote:FireServer({ action = "CloseVendor" })
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		closeVendorUi()
	end
end)

inventoryUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if not opened then
		return
	end
	applyInventorySnapshot(snapshot)
end)

moneyUpdatedRemote.OnClientEvent:Connect(function(snapshot)
	if not opened then
		return
	end
	applyMoneySnapshot(snapshot)
end)

inventoryNoticeRemote.OnClientEvent:Connect(function(message)
	if not opened then
		return
	end
	if typeof(message) ~= "string" then
		return
	end
	setStatus(message, DEFAULT_STATUS_COLOR, 2.8)
end)

vendorOpenedRemote.OnClientEvent:Connect(function(vendorName)
	print(string.format("[WeaponVendorFlow][Client] VendorOpened received for '%s' (legacy UI stays hidden)", tostring(vendorName or "Vendor")))
	opened = false
	openMode = "vendor"
	if title then title.Text = string.format("Weapon Vendor: %s", tostring(vendorName or "Vendor")) end
	if screenGui then screenGui.Enabled = false end
	local okMoney, moneySnapshot = pcall(function()
		return getMoneySnapshotRemote:InvokeServer()
	end)
	if okMoney then
		applyMoneySnapshot(moneySnapshot)
	end
	openTaggedWeaponCrateGui()
end)

weaponCasePurchasedRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		logCaseCamera("Purchase event ignored: payload not table")
		return
	end
	local caseId = payload.caseId
	if typeof(caseId) ~= "string" then
		logCaseCamera("Purchase event ignored: missing caseId")
		return
	end
	local winnerItemId = payload.rewardItemId
	logCaseCamera(string.format("Purchase event received | caseId=%s | winnerItemId=%s", tostring(caseId), tostring(winnerItemId)))

	if pendingPurchaseCaseId and pendingPurchaseCaseId ~= caseId then
		print(string.format("[WeaponVendorFlow][Client] Received purchase for %s while pending was %s", caseId, pendingPurchaseCaseId))
	end

	pendingPurchaseCaseId = nil

	if caseSequenceActive then
		logCaseCamera("Duplicate purchase event ignored (case sequence already active)")
		return
	end
	caseSequenceActive = true

	if not crateUi.previewModel or not crateUi.previewModel.Parent then
		logCaseCamera("Preview model missing at purchase time; rebuilding closed preview before focus")
		showClosedCasePreview(caseId)
	end

	if crateUi.previewModel and crateUi.previewModel.Parent then
		-- Safety watchdog: if the open/roulette/close chain is ever interrupted,
		-- force the case to tear down and the camera to restore so the player is
		-- never left permanently stuck on the crate.
		caseWatchdogToken += 1
		local watchdogToken = caseWatchdogToken
		task.delay(CASE_SEQUENCE_TIMEOUT, function()
			if watchdogToken ~= caseWatchdogToken then
				return
			end
			if not caseCameraActive and not caseSequenceActive then
				return
			end
			logCaseCamera("Watchdog: forcing case teardown after timeout")
			cleanupRoulettePreview()
			local stuckModel = crateUi.previewModel
			if stuckModel and stuckModel.Parent then
				stuckModel:Destroy()
			end
			if crateUi.previewModel == stuckModel then
				crateUi.previewModel = nil
				crateUi.previewBaseTransparencyByPart = nil
			end
			if restoreGameplayCamera then
				restoreGameplayCamera()
			end
			caseSequenceActive = false
			inventoryActionRemote:FireServer({ action = "CloseVendor" })
		end)

		focusCameraOnCase(crateUi.previewModel)
		playPurchasedCaseOpenSequence(crateUi.previewModel, function()
			startPurchaseRoulette(caseId, winnerItemId, crateUi.previewModel)
		end)
	else
		logCaseCamera("Purchase event could not focus camera: preview model still missing")
		caseSequenceActive = false
	end
end)

repairOpenedRemote.OnClientEvent:Connect(function(repairName)
	if not findAndResolveRepairGui() then
		return
	end
	if not repairGuiWired then
		repairGuiWired = true
		if closeButton then
			closeButton.MouseButton1Click:Connect(closeVendorUi)
		end
	end
	opened = true
	openMode = "repair"
	if title then title.Text = string.format("Repair Table: %s", localPlayer.DisplayName) end
	if secondaryTitle then secondaryTitle.Text = string.format("Repair Table: %s", localPlayer.DisplayName) end
	screenGui.Enabled = true
	setStatus("", DEFAULT_STATUS_COLOR)

	local okInventory, inventorySnapshot = pcall(function()
		return getInventorySnapshotRemote:InvokeServer()
	end)
	if okInventory then
		applyInventorySnapshot(inventorySnapshot)
	end

	local okMoney, moneySnapshot = pcall(function()
		return getMoneySnapshotRemote:InvokeServer()
	end)
	if okMoney then
		applyMoneySnapshot(moneySnapshot)
	end

	render()
end)
