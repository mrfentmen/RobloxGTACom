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
local ROULETTE_WINNER_HOLD_SECONDS = 0.9
local ROULETTE_STEP_BASE_DELAY = 0.03
local ROULETTE_STEP_SLOWDOWN = 0.18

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

local function updateCrateTexts()
	local caseId = resolveSelectedCaseId()
	if not caseId then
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
	crateSelectionIndex += direction
	if crateSelectionIndex < 1 then
		crateSelectionIndex = #crateCaseIds
	elseif crateSelectionIndex > #crateCaseIds then
		crateSelectionIndex = 1
	end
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
	crateCaseIds = InventoryConfig.getWeaponCaseIds()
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

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WeaponVendor"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(580, 560)
root.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
root.BorderSizePixel = 0
root.Parent = screenGui

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 10)
rootCorner.Parent = root

local title = Instance.new("TextLabel")
title.Name = "Title"
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(12, 10)
title.Size = UDim2.new(1, -120, 0, 28)
title.Text = "Weapon Vendor"
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(232, 240, 255)
title.Parent = root

local walletLabel = Instance.new("TextLabel")
walletLabel.BackgroundTransparency = 1
walletLabel.Position = UDim2.fromOffset(12, 40)
walletLabel.Size = UDim2.new(1, -24, 0, 18)
walletLabel.Text = "Wallet: $0"
walletLabel.TextXAlignment = Enum.TextXAlignment.Left
walletLabel.Font = Enum.Font.Gotham
walletLabel.TextSize = 12
walletLabel.TextColor3 = Color3.fromRGB(168, 211, 168)
walletLabel.Parent = root

local hintLabel = Instance.new("TextLabel")
hintLabel.BackgroundTransparency = 1
hintLabel.Position = UDim2.fromOffset(12, 60)
hintLabel.Size = UDim2.new(1, -24, 0, 18)
hintLabel.Text = "Repair or sell carried weapons."
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 12
hintLabel.TextColor3 = Color3.fromRGB(168, 180, 205)
hintLabel.Parent = root

local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.BackgroundTransparency = 1
tabBar.Position = UDim2.fromOffset(12, 84)
tabBar.Size = UDim2.new(1, -24, 0, 30)
tabBar.Parent = root

local weaponsTabButton = Instance.new("TextButton")
weaponsTabButton.Name = "WeaponsTab"
weaponsTabButton.Size = UDim2.fromOffset(110, 28)
weaponsTabButton.Position = UDim2.fromOffset(0, 0)
weaponsTabButton.BorderSizePixel = 0
weaponsTabButton.Text = "Weapons"
weaponsTabButton.Font = Enum.Font.GothamBold
weaponsTabButton.TextSize = 12
weaponsTabButton.TextColor3 = Color3.fromRGB(235, 241, 253)
weaponsTabButton.Parent = tabBar

local weaponsTabCorner = Instance.new("UICorner")
weaponsTabCorner.CornerRadius = UDim.new(0, 6)
weaponsTabCorner.Parent = weaponsTabButton

local cratesTabButton = Instance.new("TextButton")
cratesTabButton.Name = "CratesTab"
cratesTabButton.Size = UDim2.fromOffset(132, 28)
cratesTabButton.Position = UDim2.fromOffset(118, 0)
cratesTabButton.BorderSizePixel = 0
cratesTabButton.Text = "Weapon Crates"
cratesTabButton.Font = Enum.Font.GothamBold
cratesTabButton.TextSize = 12
cratesTabButton.TextColor3 = Color3.fromRGB(235, 241, 253)
cratesTabButton.Parent = tabBar

local cratesTabCorner = Instance.new("UICorner")
cratesTabCorner.CornerRadius = UDim.new(0, 6)
cratesTabCorner.Parent = cratesTabButton

local caseContainer = Instance.new("Frame")
caseContainer.Name = "CaseContainer"
caseContainer.BackgroundColor3 = Color3.fromRGB(28, 36, 49)
caseContainer.BorderSizePixel = 0
caseContainer.Position = UDim2.fromOffset(12, 122)
caseContainer.Size = UDim2.new(1, -24, 1, -158)
caseContainer.Parent = root

local caseCorner = Instance.new("UICorner")
caseCorner.CornerRadius = UDim.new(0, 8)
caseCorner.Parent = caseContainer

local caseTitle = Instance.new("TextLabel")
caseTitle.BackgroundTransparency = 1
caseTitle.Position = UDim2.fromOffset(10, 8)
caseTitle.Size = UDim2.new(1, -20, 0, 20)
caseTitle.Text = "Weapon Crates"
caseTitle.TextXAlignment = Enum.TextXAlignment.Left
caseTitle.Font = Enum.Font.GothamBold
caseTitle.TextSize = 15
caseTitle.TextColor3 = Color3.fromRGB(226, 235, 252)
caseTitle.Parent = caseContainer

local caseHint = Instance.new("TextLabel")
caseHint.BackgroundTransparency = 1
caseHint.Position = UDim2.fromOffset(10, 28)
caseHint.Size = UDim2.new(1, -20, 0, 16)
caseHint.Text = "Buy crates and instantly roll one weapon reward."
caseHint.TextXAlignment = Enum.TextXAlignment.Left
caseHint.Font = Enum.Font.Gotham
caseHint.TextSize = 11
caseHint.TextColor3 = Color3.fromRGB(163, 178, 204)
caseHint.Parent = caseContainer

local caseList = Instance.new("Frame")
caseList.Name = "CaseList"
caseList.BackgroundTransparency = 1
caseList.Position = UDim2.fromOffset(10, 52)
caseList.Size = UDim2.new(1, -20, 1, -62)
caseList.Parent = caseContainer

local caseLayout = Instance.new("UIListLayout")
caseLayout.SortOrder = Enum.SortOrder.LayoutOrder
caseLayout.Padding = UDim.new(0, 6)
caseLayout.Parent = caseList

local closeButton = Instance.new("TextButton")
closeButton.Name = "CloseButton"
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -12, 0, 10)
closeButton.Size = UDim2.fromOffset(88, 30)
closeButton.Text = "Close"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 13
closeButton.TextColor3 = Color3.fromRGB(237, 241, 255)
closeButton.BackgroundColor3 = Color3.fromRGB(57, 68, 90)
closeButton.BorderSizePixel = 0
closeButton.Parent = root

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeButton

local listContainer = Instance.new("Frame")
listContainer.Name = "ListContainer"
listContainer.BackgroundColor3 = Color3.fromRGB(30, 38, 52)
listContainer.BorderSizePixel = 0
listContainer.Position = UDim2.fromOffset(12, 122)
listContainer.Size = UDim2.new(1, -24, 1, -158)
listContainer.Parent = root

local listCorner = Instance.new("UICorner")
listCorner.CornerRadius = UDim.new(0, 8)
listCorner.Parent = listContainer

local list = Instance.new("Frame")
list.Name = "List"
list.BackgroundTransparency = 1
list.Position = UDim2.fromOffset(10, 34)
list.Size = UDim2.new(1, -20, 1, -44)
list.Parent = listContainer

local listTitle = Instance.new("TextLabel")
listTitle.BackgroundTransparency = 1
listTitle.Position = UDim2.fromOffset(10, 8)
listTitle.Size = UDim2.new(1, -20, 0, 20)
listTitle.Text = "Carried Weapons"
listTitle.TextXAlignment = Enum.TextXAlignment.Left
listTitle.Font = Enum.Font.GothamBold
listTitle.TextSize = 15
listTitle.TextColor3 = Color3.fromRGB(226, 235, 252)
listTitle.Parent = listContainer

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 6)
listLayout.Parent = list

local statusLabel = Instance.new("TextLabel")
statusLabel.BackgroundTransparency = 1
statusLabel.Position = UDim2.new(0, 12, 1, -24)
statusLabel.Size = UDim2.new(1, -24, 0, 18)
statusLabel.Text = ""
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.TextColor3 = Color3.fromRGB(174, 196, 235)
statusLabel.Parent = root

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
		if child:IsA("Frame") or child:IsA("TextLabel") or child:IsA("TextButton") then
			child:Destroy()
		end
	end
end

local function updateWalletLabel()
	walletLabel.Text = string.format("Wallet: $%d", currentWallet)
end

local function setStatus(message, color, duration)
	noticeToken += 1
	local token = noticeToken
	statusLabel.Text = tostring(message or "")
	statusLabel.TextColor3 = color or DEFAULT_STATUS_COLOR

	if duration and duration > 0 and statusLabel.Text ~= "" then
		task.delay(duration, function()
			if token ~= noticeToken then
				return
			end
			statusLabel.Text = ""
			statusLabel.TextColor3 = DEFAULT_STATUS_COLOR
		end)
	end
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

local function getWeaponRows()
	local rows = {}
	for itemId, amount in pairs(currentSnapshot.carried or {}) do
		if amount > 0 and InventoryConfig.isWeaponItem(itemId) then
			local meta = currentSnapshot.weaponMeta and currentSnapshot.weaponMeta[itemId] or nil
			local maxDurability = meta and meta.maxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
			local durability = meta and meta.durability or maxDurability
			durability = math.clamp(math.floor(durability), 0, maxDurability)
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

	local isRepairMode = openMode == "repair"
	local isVendorMode = openMode == "vendor"
	weaponsTabButton.Visible = false
	cratesTabButton.Visible = false

	local showingWeaponsTab = isRepairMode
	listContainer.Visible = showingWeaponsTab
	caseContainer.Visible = isVendorMode
	hintLabel.Text = isRepairMode and "Repair carried weapons."
		or "Buy weapon crates and roll rewards."

	updateWalletLabel()
	clearList(caseList)
	clearList(list)

	for _, row in ipairs(getCaseRows()) do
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
	if #rows == 0 then
		local emptyLabel = Instance.new("TextLabel")
		emptyLabel.BackgroundTransparency = 1
		emptyLabel.Size = UDim2.new(1, 0, 0, 24)
		emptyLabel.Text = "No carried weapons"
		emptyLabel.TextXAlignment = Enum.TextXAlignment.Left
		emptyLabel.Font = Enum.Font.Gotham
		emptyLabel.TextSize = 13
		emptyLabel.TextColor3 = Color3.fromRGB(153, 165, 186)
		emptyLabel.Parent = list
		return
	end

	for _, row in ipairs(rows) do
		local itemRow = Instance.new("Frame")
		itemRow.Size = UDim2.new(1, 0, 0, 52)
		itemRow.BackgroundColor3 = Color3.fromRGB(45, 56, 74)
		itemRow.BorderSizePixel = 0
		itemRow.Parent = list

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 6)
		rowCorner.Parent = itemRow

		local itemText = Instance.new("TextLabel")
		itemText.BackgroundTransparency = 1
		itemText.Position = UDim2.fromOffset(8, 6)
		itemText.Size = UDim2.new(1, -200, 1, -12)
		itemText.TextXAlignment = Enum.TextXAlignment.Left
		itemText.TextYAlignment = Enum.TextYAlignment.Top
		itemText.Font = Enum.Font.Gotham
		itemText.TextSize = 12
		itemText.TextColor3 = Color3.fromRGB(235, 240, 252)
		itemText.Text = string.format("%s\nDurability %d/%d | Repair $%d", row.name, row.durability, row.maxDurability, row.repairCost)
		itemText.Parent = itemRow

		local repairButton = Instance.new("TextButton")
		repairButton.Size = UDim2.fromOffset(88, 28)
		repairButton.Position = UDim2.new(1, -96, 0.5, -14)
		repairButton.BackgroundColor3 = Color3.fromRGB(61, 141, 96)
		repairButton.BorderSizePixel = 0
		repairButton.Text = "Repair"
		repairButton.Font = Enum.Font.GothamBold
		repairButton.TextSize = 12
		repairButton.TextColor3 = Color3.fromRGB(245, 250, 255)
		repairButton.Parent = itemRow

		local repairCorner = Instance.new("UICorner")
		repairCorner.CornerRadius = UDim.new(0, 6)
		repairCorner.Parent = repairButton

		repairButton.MouseButton1Click:Connect(function()
			inventoryActionRemote:FireServer({ action = "RepairWeapon", itemId = row.itemId })
		end)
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
	screenGui.Enabled = false
	setStatus("", DEFAULT_STATUS_COLOR)
	if openMode == "repair" then
		inventoryActionRemote:FireServer({ action = "CloseRepair" })
	else
		inventoryActionRemote:FireServer({ action = "CloseVendor" })
	end
end

closeButton.MouseButton1Click:Connect(closeVendorUi)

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
	title.Text = string.format("Weapon Vendor: %s", tostring(vendorName or "Vendor"))
	screenGui.Enabled = false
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

	if not crateUi.previewModel or not crateUi.previewModel.Parent then
		logCaseCamera("Preview model missing at purchase time; rebuilding closed preview before focus")
		showClosedCasePreview(caseId)
	end

	if crateUi.previewModel and crateUi.previewModel.Parent then
		focusCameraOnCase(crateUi.previewModel)
		playPurchasedCaseOpenSequence(crateUi.previewModel, function()
			startPurchaseRoulette(caseId, winnerItemId, crateUi.previewModel)
		end)
	else
		logCaseCamera("Purchase event could not focus camera: preview model still missing")
	end
end)

repairOpenedRemote.OnClientEvent:Connect(function(repairName)
	opened = true
	openMode = "repair"
	title.Text = string.format("Repair Table: %s", tostring(repairName or "Repair Table"))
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
