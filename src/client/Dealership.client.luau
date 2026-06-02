local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CarRemotes = require(ReplicatedStorage.Shared.CarRemotes)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local SoundManager = require(ReplicatedStorage.Shared.SoundManager)

local DEALERSHIP_DEBUG_LOGS = false

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") -- luacheck: ignore

local remotesFolder = ReplicatedStorage:WaitForChild(CarRemotes.FolderName)
local openedRemote = remotesFolder:WaitForChild(CarRemotes.DealershipOpened)
local closedRemote = remotesFolder:WaitForChild(CarRemotes.DealershipClosed)
local actionRemote = remotesFolder:WaitForChild(CarRemotes.DealershipAction)
local inventoryRemoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local inventoryNoticeRemote = inventoryRemoteFolder:WaitForChild(InventoryRemotes.Notice)

local function debugWarn(...)
	if DEALERSHIP_DEBUG_LOGS then
		warn(...)
	end
end

local function playAction(actionPath)
	SoundManager.play(actionPath)
end

local function findDescendantByName(root, name)
	if not root then
		return nil
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if desc.Name == name then
			return desc
		end
	end
	return nil
end

local function getAncestorScreenGui(instance)
	local current = instance
	while current do
		if current:IsA("ScreenGui") then
			return current
		end
		current = current.Parent
	end
	return nil
end

-- Wait for the GUI tagged "DealershipGUI" that lives under PlayerGui.
local taggedGuiRoot
local screenGui
repeat
	local tagged = CollectionService:GetTagged("DealershipGUI")
	for _, inst in ipairs(tagged) do
		if inst:IsDescendantOf(playerGui) then
			local ancestor = getAncestorScreenGui(inst)
			if ancestor then
				taggedGuiRoot = inst
				screenGui = ancestor
				break
			end
		end
	end
	if not screenGui then
		task.wait(0.1)
	end
until screenGui

-- Resolve elements from the existing hierarchy
local frame = nil
if taggedGuiRoot and taggedGuiRoot:IsA("GuiObject") then
	frame = taggedGuiRoot
end
if not frame and taggedGuiRoot then
	frame = taggedGuiRoot:FindFirstChild("Frame")
	if not frame then
		frame = findDescendantByName(taggedGuiRoot, "Frame")
	end
end
if not frame then
	frame = screenGui:FindFirstChild("Frame")
	if not frame then
		frame = findDescendantByName(screenGui, "Frame")
	end
end
if not frame then
	for _, desc in ipairs(screenGui:GetDescendants()) do
		if desc:IsA("GuiObject") then
			frame = desc
			break
		end
	end
end

local buyPanel = frame and (frame:FindFirstChild("BuyCar") or frame:FindFirstChild("BuyCar", true)) or nil
local confirmPanel = frame and (frame:FindFirstChild("ConfirmBuy") or frame:FindFirstChild("ConfirmBuy", true)) or nil

local titleLabel = frame and (frame:FindFirstChild("Title") or frame:FindFirstChild("Title", true)) or nil
local walletLabel = frame and (frame:FindFirstChild("WalletLabel") or frame:FindFirstChild("WalletLabel", true)) or nil
local carForSaleLabel = frame and (frame:FindFirstChild("CarForSale") or frame:FindFirstChild("CarForSale", true)) or nil
local hintLabel = frame and (frame:FindFirstChild("HintLabel") or frame:FindFirstChild("HintLabel", true)) or nil

local buyButton = buyPanel and (buyPanel:FindFirstChild("BuyBotton") or buyPanel:FindFirstChild("BuyButton")) or nil
local buyCloseButton = buyPanel and buyPanel:FindFirstChild("CloseButton") or nil
local leftButton = buyPanel and buyPanel:FindFirstChild("Left") or nil
local rightButton = buyPanel and buyPanel:FindFirstChild("Right") or nil
local buyItemName = buyPanel and buyPanel:FindFirstChild("ItemName") or nil
local buyCostAmount = buyPanel and buyPanel:FindFirstChild("CostAmount") or nil

local confirmCloseButton = confirmPanel and confirmPanel:FindFirstChild("CloseButton") or nil
local confirmYesButton = confirmPanel and (confirmPanel:FindFirstChild("Yes") or confirmPanel:FindFirstChild("AcceptPurchase")) or nil
local confirmNoButton = confirmPanel and (confirmPanel:FindFirstChild("No") or confirmPanel:FindFirstChild("DeclinePurchase")) or nil
local confirmCarAmount = confirmPanel and (confirmPanel:FindFirstChild("CarAmount") or confirmPanel:FindFirstChild("CaseAmount")) or nil

local legacyListContainer = frame and (frame:FindFirstChild("ListContainer") or frame:FindFirstChild("ListContainer", true)) or nil
local legacyList = legacyListContainer and legacyListContainer:FindFirstChild("List") or nil
local legacyItemTemplate = legacyList and legacyList:FindFirstChild("CarItemTemplate") or nil
local legacyCloseButton = legacyListContainer and legacyListContainer:FindFirstChild("CloseButton") or nil

if legacyItemTemplate then
	legacyItemTemplate.Visible = false
end

if screenGui then
	screenGui:SetAttribute("NoGuiSounds", true)
	screenGui.Enabled = false
end

if not frame then
	warn("[Dealership] Could not resolve dealership GUI root/frame. Tag a ScreenGui or container under it with DealershipGUI.")
end

local vehicles = {}
local selectionIndex = 1
local pendingTemplateName = nil
local hiddenHudStates = {}
local currentSpawnPart = nil
local previewModel = nil
local currentWallet = 0
local showBuyPanel
local updateSelectionUi

local cameraRestore = {
	active = false,
	cameraType = nil,
	cameraSubject = nil,
	cframe = nil,
	fieldOfView = nil,
	bound = false,
	lockedCFrame = nil,
}

local function setText(instance, text)
	if instance and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox")) then
		instance.Text = text
	end
end

local function setHintMessage(message)
	setText(hintLabel, tostring(message or ""))
end

local function findTextInButton(button)
	if not button then
		return nil
	end
	for _, desc in ipairs(button:GetDescendants()) do
		if desc:IsA("TextLabel") or desc:IsA("TextButton") or desc:IsA("TextBox") then
			return desc
		end
	end
	return nil
end

local function setButtonEnabled(button, enabled)
	if not button or not button:IsA("GuiButton") then
		return
	end
	button.Active = enabled
	button.AutoButtonColor = enabled
	if button:IsA("GuiObject") then
		button.Visible = true
	end
end

local function setPanelVisible(panel, visible)
	if panel and panel:IsA("GuiObject") then
		panel.Visible = visible
	end
end

local function ensureGuiChainVisible(instance)
	local current = instance
	while current and current ~= screenGui do
		if current:IsA("GuiObject") then
			current.Visible = true
		end
		current = current.Parent
	end
	if screenGui then
		screenGui.Enabled = true
	end
end

local function restoreDealershipUiState()
	ensureGuiChainVisible(taggedGuiRoot)
	ensureGuiChainVisible(frame)
	ensureGuiChainVisible(buyPanel)
	ensureGuiChainVisible(legacyListContainer)
	showBuyPanel()
	updateSelectionUi()
	if frame and frame:IsA("GuiObject") then
		frame.Active = true
	end
end

local function getNumericAttribute(part, attrName, defaultValue, minValue, maxValue)
	if not part or not part:IsA("Instance") then
		return defaultValue
	end
	local raw = part:GetAttribute(attrName)
	local value = tonumber(raw)
	if not value then
		return defaultValue
	end
	if minValue ~= nil and value < minValue then
		value = minValue
	end
	if maxValue ~= nil and value > maxValue then
		value = maxValue
	end
	return value
end

local function getBooleanAttribute(part, attrName, defaultValue)
	if not part or not part:IsA("Instance") then
		return defaultValue
	end
	local raw = part:GetAttribute(attrName)
	if typeof(raw) == "boolean" then
		return raw
	end
	if typeof(raw) == "number" then
		return raw ~= 0
	end
	if typeof(raw) == "string" then
		local lower = string.lower(raw)
		if lower == "true" or lower == "1" or lower == "yes" or lower == "on" then
			return true
		end
		if lower == "false" or lower == "0" or lower == "no" or lower == "off" then
			return false
		end
	end
	return defaultValue
end

local function getStringAttribute(part, attrName, defaultValue)
	if not part or not part:IsA("Instance") then
		return defaultValue
	end
	local raw = part:GetAttribute(attrName)
	if typeof(raw) == "string" and raw ~= "" then
		return raw
	end
	return defaultValue
end

local function computeShowcaseCarCFrame(spawnPart)
	if not spawnPart or not spawnPart:IsA("BasePart") then
		return nil
	end

	local offsetX = getNumericAttribute(spawnPart, "ShowcaseCarOffsetX", 0, -200, 200)
	local offsetY = getNumericAttribute(spawnPart, "ShowcaseCarOffsetY", 0, -200, 200)
	local offsetZ = getNumericAttribute(spawnPart, "ShowcaseCarOffsetZ", 0, -200, 200)
	local pitch = math.rad(getNumericAttribute(spawnPart, "ShowcaseCarPitch", 0, -180, 180))
	local yaw = math.rad(getNumericAttribute(spawnPart, "ShowcaseCarYaw", 0, -180, 180))
	local roll = math.rad(getNumericAttribute(spawnPart, "ShowcaseCarRoll", -90, -180, 180))

	local base = spawnPart.CFrame * CFrame.new(offsetX, offsetY, offsetZ) * CFrame.Angles(pitch, yaw, roll)

	local spinEnabled = getBooleanAttribute(spawnPart, "ShowcaseSpinEnabled", true)
	if not spinEnabled then
		return base
	end

	local spinSpeedDeg = getNumericAttribute(spawnPart, "ShowcaseSpinSpeedDeg", 20, -720, 720)
	local spinAngle = math.rad(spinSpeedDeg) * os.clock()

	local axisX = getNumericAttribute(spawnPart, "ShowcaseSpinAxisX", 0, -1, 1)
	local axisY = getNumericAttribute(spawnPart, "ShowcaseSpinAxisY", 1, -1, 1)
	local axisZ = getNumericAttribute(spawnPart, "ShowcaseSpinAxisZ", 0, -1, 1)
	local axis = Vector3.new(axisX, axisY, axisZ)
	if axis.Magnitude < 0.001 then
		axis = Vector3.new(0, 1, 0)
	else
		axis = axis.Unit
	end

	local spinSpace = string.lower(getStringAttribute(spawnPart, "ShowcaseSpinSpace", "Local"))
	local spinRotation = CFrame.fromAxisAngle(axis, spinAngle)
	if spinSpace == "world" then
		return spinRotation * base
	end
	return base * spinRotation
end

local function computeShowcaseCamera(spawnPart)
	if not spawnPart or not spawnPart:IsA("BasePart") then
		return nil, nil
	end

	local lookHeight = getNumericAttribute(spawnPart, "ShowcaseCamLookHeight", 2, -20, 50)
	local camHeight = getNumericAttribute(spawnPart, "ShowcaseCamHeight", 10, -20, 100)
	local camDistance = getNumericAttribute(spawnPart, "ShowcaseCamDistance", 0, 0, 200)
	local camOffsetX = getNumericAttribute(spawnPart, "ShowcaseCamOffsetX", 5, -200, 200)
	local camOffsetZ = getNumericAttribute(spawnPart, "ShowcaseCamOffsetZ", 0, -200, 200)
	local camFov = getNumericAttribute(spawnPart, "ShowcaseCamFov", 45, 20, 100)

	local lookAt = spawnPart.Position + Vector3.new(0, lookHeight, 0)
	local targetPos = (spawnPart.CFrame * CFrame.new(camOffsetX, camHeight, camDistance + camOffsetZ)).Position
	return CFrame.lookAt(targetPos, lookAt), camFov
end

local function cleanupPreviewModel()
	if previewModel and previewModel.Parent then
		previewModel:Destroy()
	end
	previewModel = nil
end

local function findTemplateByName(templateName)
	if typeof(templateName) ~= "string" or templateName == "" then
		debugWarn(string.format("[FindTemplate] Invalid templateName: %s", tostring(templateName)))
		return nil
	end

	local dealershipRoot = ReplicatedStorage:FindFirstChild("Dealership")
	debugWarn(string.format("[FindTemplate] Searching for '%s', Dealership root exists=%s", templateName, tostring(dealershipRoot ~= nil)))
	if dealershipRoot then
		local direct = dealershipRoot:FindFirstChild(templateName, true)
		if direct and direct:IsA("Model") then
			debugWarn(string.format("[FindTemplate] Found '%s' in Dealership root", templateName))
			return direct
		end
	end

	for _, descendant in ipairs(ReplicatedStorage:GetDescendants()) do
		if descendant:IsA("Model") and descendant.Name == templateName then
			debugWarn(string.format("[FindTemplate] Found '%s' in ReplicatedStorage descendants", templateName))
			return descendant
		end
	end

	debugWarn(string.format("[FindTemplate] FAILED to find '%s'", templateName))
	return nil
end

local function setModelDisplayPhysics(model)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = true
		end
	end
end

local function updatePreviewTransformLive()
	if not previewModel or not previewModel.Parent then
		return
	end
	local targetCFrame = computeShowcaseCarCFrame(currentSpawnPart)
	if not targetCFrame then
		return
	end
	previewModel:PivotTo(targetCFrame)
end

local function showSelectedVehiclePreview(vehicle)
	cleanupPreviewModel()
	debugWarn(string.format("[ShowPreview] Called: vehicle=%s, spawnPart=%s", tostring(vehicle and vehicle.templateName), tostring(currentSpawnPart and currentSpawnPart.Name or "nil")))
	if not vehicle or not currentSpawnPart or not currentSpawnPart:IsA("BasePart") then
		debugWarn(string.format("[ShowPreview] Early return: vehicle=%s, spawnPart=%s, isBasePart=%s", tostring(vehicle ~= nil), tostring(currentSpawnPart ~= nil), tostring(currentSpawnPart and currentSpawnPart:IsA("BasePart") or false)))
		return
	end

	local template = findTemplateByName(vehicle.templateName)
	debugWarn(string.format("[ShowPreview] Template lookup: '%s' found=%s", vehicle.templateName, tostring(template ~= nil)))
	if not template then
		warn(string.format("[Dealership] Could not find template model '%s' for preview", tostring(vehicle.templateName)))
		return
	end

	local clone = template:Clone()
	clone.Name = "DealershipPreviewVehicle"
	clone.Parent = Workspace
	setModelDisplayPhysics(clone)

	local scale = getNumericAttribute(currentSpawnPart, "ShowcaseCarScale", 1, 0.05, 10)
	if math.abs(scale - 1) > 0.001 then
		clone:ScaleTo(scale)
	end

	previewModel = clone
	debugWarn("[ShowPreview] Preview model created and positioned")
	updatePreviewTransformLive()
end

local function restoreGameplayCamera()
	if not cameraRestore.active then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = cameraRestore.cameraType or Enum.CameraType.Custom
		camera.CameraSubject = cameraRestore.cameraSubject
		if cameraRestore.cframe then
			camera.CFrame = cameraRestore.cframe
		end
		if cameraRestore.fieldOfView then
			camera.FieldOfView = cameraRestore.fieldOfView
		end
	end
	if cameraRestore.bound then
		RunService:UnbindFromRenderStep("DealershipCameraLock")
		cameraRestore.bound = false
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	cameraRestore.active = false
	cameraRestore.lockedCFrame = nil
end

local function setGuiHudHidden(hidden)
	if hidden then
		table.clear(hiddenHudStates)
		for _, desc in ipairs(playerGui:GetDescendants()) do
			local lowerName = string.lower(desc.Name)
			if lowerName == "guihud" then
				if desc:IsA("ScreenGui") then
					table.insert(hiddenHudStates, { instance = desc, isScreenGui = true, enabled = desc.Enabled })
					desc.Enabled = false
				elseif desc:IsA("GuiObject") then
					table.insert(hiddenHudStates, { instance = desc, isScreenGui = false, visible = desc.Visible })
					desc.Visible = false
				end
			end
		end
		return
	end

	for _, state in ipairs(hiddenHudStates) do
		local instance = state.instance
		if instance and instance.Parent then
			if state.isScreenGui and instance:IsA("ScreenGui") then
				instance.Enabled = state.enabled ~= false
			elseif not state.isScreenGui and instance:IsA("GuiObject") then
				instance.Visible = state.visible ~= false
			end
		end
	end
	table.clear(hiddenHudStates)
end

local function focusCameraAtSpawn(spawnPart)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if not cameraRestore.active then
		cameraRestore.cameraType = camera.CameraType
		cameraRestore.cameraSubject = camera.CameraSubject
		cameraRestore.cframe = camera.CFrame
		cameraRestore.fieldOfView = camera.FieldOfView
		cameraRestore.active = true
	end

	local targetPos
	local lookAt
	if spawnPart and spawnPart:IsA("BasePart") then
		local liveCFrame, liveFov = computeShowcaseCamera(spawnPart)
		cameraRestore.lockedCFrame = liveCFrame
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = cameraRestore.lockedCFrame
		camera.FieldOfView = liveFov or 56
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		if not cameraRestore.bound then
			RunService:BindToRenderStep("DealershipCameraLock", Enum.RenderPriority.Camera.Value + 1, function()
				local activeCamera = Workspace.CurrentCamera
				updatePreviewTransformLive()
				if currentSpawnPart then
					local updatedCFrame, updatedFov = computeShowcaseCamera(currentSpawnPart)
					cameraRestore.lockedCFrame = updatedCFrame or cameraRestore.lockedCFrame
					if activeCamera and updatedFov then
						activeCamera.FieldOfView = updatedFov
					end
				end
				if activeCamera and cameraRestore.lockedCFrame then
					activeCamera.CameraType = Enum.CameraType.Scriptable
					activeCamera.CFrame = cameraRestore.lockedCFrame
				end
			end)
			cameraRestore.bound = true
		end
		return
	else
		local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			return
		end
		local forward = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		if forward.Magnitude < 0.01 then
			forward = Vector3.new(0, 0, -1)
		else
			forward = forward.Unit
		end
		lookAt = root.Position + (forward * 10) + Vector3.new(0, 1.6, 0)
		targetPos = lookAt - (forward * 10) + Vector3.new(0, 4.8, 0)
	end

	cameraRestore.lockedCFrame = CFrame.lookAt(targetPos, lookAt)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = cameraRestore.lockedCFrame
	camera.FieldOfView = 56
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true

	if not cameraRestore.bound then
		RunService:BindToRenderStep("DealershipCameraLock", Enum.RenderPriority.Camera.Value + 1, function()
			local activeCamera = Workspace.CurrentCamera
			updatePreviewTransformLive()
			if activeCamera and cameraRestore.lockedCFrame then
				activeCamera.CameraType = Enum.CameraType.Scriptable
				activeCamera.CFrame = cameraRestore.lockedCFrame
			end
		end)
		cameraRestore.bound = true
	end
end

local function getSelectedVehicle()
	if #vehicles == 0 then
		return nil
	end
	selectionIndex = math.clamp(selectionIndex, 1, #vehicles)
	return vehicles[selectionIndex]
end

local function refreshArrowState()
	local canGoLeft = #vehicles > 1 and selectionIndex > 1
	local canGoRight = #vehicles > 1 and selectionIndex < #vehicles
	setButtonEnabled(leftButton, canGoLeft)
	setButtonEnabled(rightButton, canGoRight)
	if leftButton then leftButton.Visible = canGoLeft end
	if rightButton then rightButton.Visible = canGoRight end
end

showBuyPanel = function()
	setPanelVisible(buyPanel, true)
	setPanelVisible(confirmPanel, false)
	pendingTemplateName = nil
end

local function showConfirmPanel()
	setPanelVisible(buyPanel, false)
	setPanelVisible(confirmPanel, true)
end

updateSelectionUi = function()
	debugWarn("[UpdateSelectionUi] Called")
	local selected = getSelectedVehicle()
	if not selected then
		setText(buyItemName, "No Vehicles")
		setText(buyCostAmount, "$0")
		setText(confirmCarAmount, "$0")
		setHintMessage("No vehicles available")
		cleanupPreviewModel()
		refreshArrowState()
		return
	end

	local displayName = tostring(selected.displayName or selected.templateName or "Vehicle")
	local price = tonumber(selected.price) or 0
	local canAfford = selected.owned == true or currentWallet >= price
	setText(buyItemName, displayName)
	setText(buyCostAmount, string.format("$%d", price))
	setText(confirmCarAmount, string.format("$%d", price))

	if buyButton and buyButton:IsA("GuiButton") then
		local textNode = findTextInButton(buyButton)
		if selected.owned == true then
			setText(textNode, "Spawn Owned")
			setHintMessage("Spawn your owned vehicle")
		else
			setText(textNode, "Buy Car")
			if canAfford then
				setHintMessage("Confirm purchase to spawn this vehicle")
			else
				setHintMessage(string.format("Need $%d more to buy this vehicle", math.max(0, price - currentWallet)))
			end
		end
		setButtonEnabled(buyButton, canAfford)
	end

	debugWarn(string.format("[UpdateSelectionUi] Calling showSelectedVehiclePreview with vehicle: %s", selected.templateName))
	showSelectedVehiclePreview(selected)

	refreshArrowState()
end

local function renderLegacyList(payload)
	if not legacyList or not legacyItemTemplate then
		return
	end
	for _, child in ipairs(legacyList:GetChildren()) do
		if child ~= legacyItemTemplate and child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	for _, vehicle in ipairs(vehicles) do
		if typeof(vehicle) == "table" then
			local row = legacyItemTemplate:Clone()
			row.Name = "VehicleRow_" .. tostring(vehicle.templateName or "")
			row.Visible = true

			local nameLabel = row:FindFirstChild("ItemName")
			if nameLabel then
				nameLabel.Text = tostring(vehicle.displayName or vehicle.templateName or "Vehicle")
			end

			local priceLabel = row:FindFirstChild("CarPrice")
			if priceLabel then
				priceLabel.Text = string.format("$%d", tonumber(vehicle.price) or 0)
			end

			local rowBuyButton = row:FindFirstChild("BuyCar")
			if rowBuyButton and rowBuyButton:IsA("GuiButton") then
				local rowText = findTextInButton(rowBuyButton)
				setText(rowText, vehicle.owned == true and "Spawn Owned" or "Buy Car")
				rowBuyButton.Activated:Connect(function()
					actionRemote:FireServer({
						action = "PurchaseVehicle",
						templateName = vehicle.templateName,
					})
				end)
			end

			row.Parent = legacyList
		end
	end
end

local function closeUi(notifyServer)
	if screenGui then
		screenGui.Enabled = false
	end
	restoreGameplayCamera()
	cleanupPreviewModel()
	setGuiHudHidden(false)
	if notifyServer ~= false then
		actionRemote:FireServer({ action = "CloseDealership" })
	end
end

local function render(payload)
	vehicles = {}
	if typeof(payload.vehicles) == "table" then
		for _, vehicle in ipairs(payload.vehicles) do
			if typeof(vehicle) == "table" then
				table.insert(vehicles, vehicle)
			end
		end
	end
	selectionIndex = 1
	debugWarn(string.format("[Render] Opened dealership with %d vehicles", #vehicles))

	local tier = tostring(payload.tier or "")
	local tierDisplay = string.upper(string.sub(tier, 1, 1)) .. string.sub(tier, 2)

	if titleLabel then
		titleLabel.Text = tierDisplay .. " Dealership"
	end

	if walletLabel then
		walletLabel.Text = string.format("$%d", tonumber(payload.wallet) or 0)
	end
	currentWallet = math.max(0, math.floor(tonumber(payload.wallet) or 0))

	local vehicleCount = #vehicles

	if carForSaleLabel then
		carForSaleLabel.Text = string.format("%d vehicle%s for sale", vehicleCount, vehicleCount == 1 and "" or "s")
	end

	if hintLabel then
		hintLabel.Text = string.format("Browse %s tier vehicles", tierDisplay)
	end

	local spawnPart = payload.spawnPart
	debugWarn(string.format("[Render] Payload spawnPart: %s", tostring(spawnPart and spawnPart.Name or "nil")))
	if spawnPart and spawnPart:IsA("BasePart") then
		currentSpawnPart = spawnPart
		debugWarn(string.format("[Render] Set currentSpawnPart to %s", spawnPart.Name))
		focusCameraAtSpawn(spawnPart)
	else
		currentSpawnPart = nil
		debugWarn("[Render] spawnPart was nil or not a BasePart")
		focusCameraAtSpawn(nil)
	end

	showBuyPanel()
	debugWarn("[Render] About to call updateSelectionUi")
	restoreDealershipUiState()
	renderLegacyList(payload)

	if vehicleCount == 0 then
		setButtonEnabled(buyButton, false)
		setButtonEnabled(leftButton, false)
		setButtonEnabled(rightButton, false)
		return
	end
	setButtonEnabled(leftButton, true)
	setButtonEnabled(rightButton, true)
	refreshArrowState()

	local selected = getSelectedVehicle()
	if selected and selected.templateName then
		pendingTemplateName = selected.templateName
	end
end

if buyCloseButton and buyCloseButton:IsA("GuiButton") then
	buyCloseButton.Activated:Connect(function()
		playAction("ui.buttonPress")
		closeUi()
	end)
end

if confirmCloseButton and confirmCloseButton:IsA("GuiButton") then
	confirmCloseButton.Activated:Connect(function()
		playAction("ui.buttonPress")
		closeUi()
	end)
end

if legacyCloseButton and legacyCloseButton:IsA("GuiButton") then
	legacyCloseButton.Activated:Connect(function()
		playAction("ui.buttonPress")
		closeUi()
	end)
end

if leftButton and leftButton:IsA("GuiButton") then
	leftButton.Activated:Connect(function()
		if #vehicles == 0 then
			return
		end
		playAction("ui.buttonPress")
		selectionIndex = math.max(1, selectionIndex - 1)
		updateSelectionUi()
	end)
end

if rightButton and rightButton:IsA("GuiButton") then
	rightButton.Activated:Connect(function()
		if #vehicles == 0 then
			return
		end
		playAction("ui.buttonPress")
		selectionIndex = math.min(#vehicles, selectionIndex + 1)
		updateSelectionUi()
	end)
end

if buyButton and buyButton:IsA("GuiButton") then
	buyButton.Activated:Connect(function()
		local selected = getSelectedVehicle()
		if not selected or not selected.templateName then
			return
		end
		local price = tonumber(selected.price) or 0
		if selected.owned ~= true and currentWallet < price then
			setHintMessage(string.format("Need $%d more to buy this vehicle", math.max(0, price - currentWallet)))
			return
		end
		playAction("ui.buttonPress")
		pendingTemplateName = selected.templateName
		showConfirmPanel()
		updateSelectionUi()
	end)
end

if confirmNoButton and confirmNoButton:IsA("GuiButton") then
	confirmNoButton.Activated:Connect(function()
		playAction("ui.buttonPress")
		showBuyPanel()
		updateSelectionUi()
	end)
end

if confirmYesButton and confirmYesButton:IsA("GuiButton") then
	confirmYesButton.Activated:Connect(function()
		local selected = getSelectedVehicle()
		local templateName = pendingTemplateName
		if not templateName and selected then
			templateName = selected.templateName
		end
		if typeof(templateName) ~= "string" or templateName == "" then
			return
		end
		playAction("stores.purchase")
		actionRemote:FireServer({
			action = "PurchaseVehicle",
			templateName = templateName,
		})
		showBuyPanel()
	end)
end

openedRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	playAction("stores.enter")
	render(payload)
	setGuiHudHidden(true)
	restoreDealershipUiState()
end)

closedRemote.OnClientEvent:Connect(function()
	closeUi(false)
end)

inventoryNoticeRemote.OnClientEvent:Connect(function(message)
	if typeof(message) ~= "string" or message == "" then
		return
	end
	local lowered = string.lower(message)
	if string.find(lowered, "purchased ", 1, true) == 1 then
		playAction("stores.purchase")
	end
	if screenGui and screenGui.Enabled then
		setHintMessage(message)
	end
	debugWarn("[DealershipNotice] " .. message)
end)

if screenGui then
	screenGui:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not screenGui.Enabled then
			restoreGameplayCamera()
			cleanupPreviewModel()
			setGuiHudHidden(false)
		end
	end)
end

