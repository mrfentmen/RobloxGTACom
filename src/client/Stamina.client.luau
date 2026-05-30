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
local JUMP_COST = MAX_STAMINA * 0.25 -- 25% per jump -> 4 jumps from full before recharge
local JUMP_REGEN_DELAY = 0.75 -- seconds after a jump before stamina begins regenerating again
local JUMP_DEBOUNCE = 0.15 -- ignore duplicate Jumping events fired within this window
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
local jumpingConn = nil
local lastJumpAt = 0
local regenLockUntil = 0
local jumpEnabledState = nil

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

-- Enable jumping only while the player can actually afford a jump. Disabling the
-- Jumping humanoid state hard-blocks the default controller, so holding Space
-- cannot produce jumps you don't have stamina for.
local function updateJumpAvailability()
	if not humanoid then
		return
	end
	local canJump = currentStamina >= JUMP_COST
	if jumpEnabledState ~= canJump then
		jumpEnabledState = canJump
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, canJump)
	end
end

-- Charge stamina for every real jump. Humanoid.Jumping fires once per jump from
-- any source (keyboard, gamepad, touch), so this is the single point of truth.
local function onHumanoidJumped()
	local now = os.clock()
	if now - lastJumpAt < JUMP_DEBOUNCE then
		return
	end
	lastJumpAt = now
	regenLockUntil = now + JUMP_REGEN_DELAY

	if crouchActive then
		setCrouchActive(false)
	end

	setStamina(currentStamina - JUMP_COST)
	updateJumpAvailability()
	applyStaminaBarVisuals()
end

local function clearHumanoidConnections()
	if walkSpeedConn then
		walkSpeedConn:Disconnect()
		walkSpeedConn = nil
	end
	if jumpingConn then
		jumpingConn:Disconnect()
		jumpingConn = nil
	end
end

local function bindHumanoid(nextHumanoid)
	clearHumanoidConnections()
	humanoid = nextHumanoid
	baseWalkSpeed = humanoid.WalkSpeed
	ensureMovementSpeeds()
	crouchActive = false
	setSprintActive(false)

	jumpEnabledState = nil
	updateJumpAvailability()

	jumpingConn = humanoid.Jumping:Connect(function(isJumping)
		if isJumping then
			onHumanoidJumped()
		end
	end)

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

-- Used for the gamepad jump button (ButtonX), which is a custom binding rather
-- than Roblox's default jump. We only trigger the jump here; the actual stamina
-- cost is applied by onHumanoidJumped via the Humanoid.Jumping event.
local function requestJump()
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	if currentStamina < JUMP_COST then
		return
	end

	local currentState = humanoid:GetState()
	if currentState == Enum.HumanoidStateType.Seated
		or currentState == Enum.HumanoidStateType.Dead
		or currentState == Enum.HumanoidStateType.Jumping
		or currentState == Enum.HumanoidStateType.Freefall then
		return
	end

	humanoid.Jump = true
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
	lastJumpAt = 0
	regenLockUntil = 0
	setStamina(MAX_STAMINA)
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

-- Keyboard/touch jumps are handled by Roblox's default controller; we gate them
-- through Humanoid:SetStateEnabled(Jumping) and charge each one in the Jumping
-- event, so JumpRequest is intentionally not connected here.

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

local function isRecoveringFromJump()
	if humanoid then
		local state = humanoid:GetState()
		if state == Enum.HumanoidStateType.Jumping
			or state == Enum.HumanoidStateType.Freefall then
			return true
		end
	end
	-- Brief lock after each jump so rapid (held-Space) bounces can't be offset
	-- by regen before their stamina cost is felt.
	if os.clock() < regenLockUntil then
		return true
	end
	return false
end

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
		if not crouchActive and not isRecoveringFromJump() then
			regenStamina(dt)
		end
	end

	updateJumpAvailability()
	applyStaminaBarVisuals()
end)

applyStaminaBarVisuals()
