local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local isMobileDevice = UserInputService.TouchEnabled
	and not UserInputService.KeyboardEnabled
	and not UserInputService.GamepadEnabled

local MAX_STAMINA = 100
local SPRINT_SECONDS_TO_ZERO_AT_LEVEL_1 = 10
local SPRINT_DRAIN_PER_SECOND = MAX_STAMINA / SPRINT_SECONDS_TO_ZERO_AT_LEVEL_1
local JUMP_COST = 25
local JUMP_COOLDOWN_SECONDS = 2
local REGEN_PER_SECOND = 18
local CROUCH_SPEED_FACTOR = 0.55
local CONTROLLER_ACTION_PRIORITY = Enum.ContextActionPriority.High.Value + 100
local CONTROLLER_SPRINT_ACTION = "ControllerSprintHold"
local CONTROLLER_JUMP_ACTION = "ControllerJump"

local currentStamina = MAX_STAMINA
local staminaLayouts = {}

local humanoid = nil
local characterConn = nil
local walkSpeedConn = nil
local nextJumpAt = 0

local sprintInputHeld = false
local sprintActive = false
local crouchActive = false
local baseWalkSpeed = 16
local sprintWalkSpeed = 24
local crouchWalkSpeed = 10
local mobileSprintButton = nil
local boundMobileSprintButton = nil

local function canUseStamina(amount)
	return currentStamina >= amount
end

local function clampStamina(value)
	return math.clamp(value, 0, MAX_STAMINA)
end

local function setStamina(value)
	currentStamina = clampStamina(value)
end

local function consumeStamina(amount)
	if amount <= 0 then
		return true
	end
	if not canUseStamina(amount) then
		return false
	end
	setStamina(currentStamina - amount)
	return true
end

local function regenStamina(dt)
	if dt <= 0 then
		return
	end
	setStamina(currentStamina + (REGEN_PER_SECOND * dt))
end

local function isBar(instance)
	return instance and instance:IsA("GuiObject") and instance:IsDescendantOf(playerGui)
end

local function getStaminaBars()
	local bars = {}
	for _, instance in ipairs(CollectionService:GetTagged("StaminaBar")) do
		if isBar(instance) then
			table.insert(bars, instance)
		end
	end
	return bars
end

local function applyStaminaBarVisuals()
	local fraction = currentStamina / MAX_STAMINA
	local full = fraction >= 0.999

	for _, bar in ipairs(getStaminaBars()) do
		bar.Visible = not full

		local layout = staminaLayouts[bar]
		if not layout then
			local anchorX = bar.AnchorPoint.X
			layout = {
				xScale = bar.Size.X.Scale,
				xOffset = bar.Size.X.Offset,
				yScale = bar.Size.Y.Scale,
				yOffset = bar.Size.Y.Offset,
				leftXScale = bar.Position.X.Scale - (bar.Size.X.Scale * anchorX),
				leftXOffset = bar.Position.X.Offset - (bar.Size.X.Offset * anchorX),
				positionYScale = bar.Position.Y.Scale,
				positionYOffset = bar.Position.Y.Offset,
				anchorY = bar.AnchorPoint.Y,
			}
			staminaLayouts[bar] = layout

			bar.AnchorPoint = Vector2.new(0, layout.anchorY)
			bar.Position = UDim2.new(layout.leftXScale, layout.leftXOffset, layout.positionYScale, layout.positionYOffset)
		end

		local nextXScale = layout.xScale * fraction
		local nextXOffset = math.floor(layout.xOffset * fraction)
		bar.Size = UDim2.new(nextXScale, nextXOffset, layout.yScale, layout.yOffset)
	end
end

local function ensureMovementSpeeds()
	sprintWalkSpeed = math.max(baseWalkSpeed + 8, baseWalkSpeed * 1.35)
	crouchWalkSpeed = math.max(8, math.min(baseWalkSpeed, baseWalkSpeed * CROUCH_SPEED_FACTOR))
end

local function applyMovementState()
	if not humanoid then
		return
	end

	if crouchActive then
		humanoid.WalkSpeed = crouchWalkSpeed
	elseif sprintActive then
		humanoid.WalkSpeed = sprintWalkSpeed
	else
		humanoid.WalkSpeed = baseWalkSpeed
	end
end

local function setSprintActive(active)
	local nextState = active == true
	if sprintActive == nextState then
		return
	end
	sprintActive = nextState
	applyMovementState()
end

local function setCrouchActive(active)
	local nextState = active == true
	if crouchActive == nextState then
		return
	end
	crouchActive = nextState
	if crouchActive then
		sprintActive = false
		sprintInputHeld = false
	end
	applyMovementState()
end

local function clearHumanoidConnections()
	if walkSpeedConn then
		walkSpeedConn:Disconnect()
		walkSpeedConn = nil
	end
end

local function bindHumanoid(nextHumanoid)
	clearHumanoidConnections()
	humanoid = nextHumanoid
	baseWalkSpeed = humanoid.WalkSpeed
	ensureMovementSpeeds()
	crouchActive = false
	setSprintActive(false)

	walkSpeedConn = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if not sprintActive and not crouchActive then
			baseWalkSpeed = humanoid.WalkSpeed
			ensureMovementSpeeds()
		end
	end)
end

local function shouldPassControllerActionToUi()
	return UserInputService:GetFocusedTextBox() ~= nil
end

local function requestJump()
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local currentTime = os.clock()
	if currentTime < nextJumpAt then
		return
	end

	local currentState = humanoid:GetState()
	if currentState == Enum.HumanoidStateType.Seated
		or currentState == Enum.HumanoidStateType.Dead
		or currentState == Enum.HumanoidStateType.Jumping
		or currentState == Enum.HumanoidStateType.Freefall then
		return
	end

	local jumpCost = JUMP_COST
	if not consumeStamina(jumpCost) then
		humanoid.Jump = false
		return
	end

	if crouchActive then
		setCrouchActive(false)
	end

	nextJumpAt = currentTime + JUMP_COOLDOWN_SECONDS
	humanoid.Jump = true
	humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	applyStaminaBarVisuals()
end

local function toggleCrouch()
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Seated or state == Enum.HumanoidStateType.Dead then
		return
	end

	setCrouchActive(not crouchActive)
end

local function handleControllerSprintAction(_, inputState)
	if shouldPassControllerActionToUi() then
		return Enum.ContextActionResult.Pass
	end

	if inputState == Enum.UserInputState.Begin then
		if crouchActive then
			setCrouchActive(false)
		end
		sprintInputHeld = true
		return Enum.ContextActionResult.Sink
	end

	if inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
		sprintInputHeld = false
		setSprintActive(false)
		return Enum.ContextActionResult.Sink
	end

	return Enum.ContextActionResult.Sink
end

local function handleControllerJumpAction(_, inputState)
	if shouldPassControllerActionToUi() then
		return Enum.ContextActionResult.Pass
	end

	if inputState == Enum.UserInputState.Begin then
		requestJump()
	end

	return Enum.ContextActionResult.Sink
end

local function bindCharacter(character)
	local nextHumanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid")
	nextJumpAt = 0
	bindHumanoid(nextHumanoid)
end

local function findMobileSprintButton()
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

	local sprintContainer = mobileRoot:FindFirstChild("Sprint", true)
	if not sprintContainer then
		return nil
	end

	if sprintContainer:IsA("GuiButton") then
		return sprintContainer
	end

	return sprintContainer:FindFirstChildWhichIsA("GuiButton", true)
end

local function bindMobileSprintButton()
	if not isMobileDevice then
		return
	end

	local sprintButton = findMobileSprintButton()
	mobileSprintButton = sprintButton
	if not sprintButton or boundMobileSprintButton == sprintButton then
		return
	end
	boundMobileSprintButton = sprintButton

	sprintButton.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		sprintInputHeld = true
	end)

	sprintButton.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		sprintInputHeld = false
		setSprintActive(false)
	end)
end

if localPlayer.Character then
	bindCharacter(localPlayer.Character)
end

characterConn = localPlayer.CharacterAdded:Connect(bindCharacter)

CollectionService:GetInstanceAddedSignal("StaminaBar"):Connect(function(instance)
	if isBar(instance) then
		task.defer(applyStaminaBarVisuals)
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if isMobileDevice and input.UserInputType == Enum.UserInputType.Touch then
		return
	end

	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		if crouchActive then
			setCrouchActive(false)
		end
		sprintInputHeld = true
		return
	end

	if input.KeyCode == Enum.KeyCode.C or input.KeyCode == Enum.KeyCode.ButtonB then
		toggleCrouch()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if isMobileDevice and input.UserInputType == Enum.UserInputType.Touch then
		return
	end
	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		sprintInputHeld = false
		setSprintActive(false)
	end
end)

UserInputService.JumpRequest:Connect(requestJump)

ContextActionService:BindActionAtPriority(
	CONTROLLER_SPRINT_ACTION,
	handleControllerSprintAction,
	false,
	CONTROLLER_ACTION_PRIORITY,
	Enum.KeyCode.ButtonA
)

ContextActionService:BindActionAtPriority(
	CONTROLLER_JUMP_ACTION,
	handleControllerJumpAction,
	false,
	CONTROLLER_ACTION_PRIORITY,
	Enum.KeyCode.ButtonX
)

RunService.Heartbeat:Connect(function(dt)
	bindMobileSprintButton()

	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local wantsSprint = sprintInputHeld and humanoid.MoveDirection.Magnitude > 0.05
	if wantsSprint and not crouchActive then
		local sprintCost = SPRINT_DRAIN_PER_SECOND * dt
		if consumeStamina(sprintCost) then
			setSprintActive(true)
		else
			setSprintActive(false)
		end
	else
		setSprintActive(false)
		if not crouchActive then
			regenStamina(dt)
		end
	end

	if currentStamina <= 0 then
		humanoid.Jump = false
	end

	applyStaminaBarVisuals()
end)

applyStaminaBarVisuals()
