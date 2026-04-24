local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local MAX_STAMINA = 100
local SPRINT_DRAIN_PER_SECOND = 10
local JUMP_COST = 30
local REGEN_PER_SECOND = 18

local currentStamina = MAX_STAMINA
local staminaLayouts = {}

local humanoid = nil
local characterConn = nil
local walkSpeedConn = nil

local sprintInputHeld = false
local sprintActive = false
local baseWalkSpeed = 16
local sprintWalkSpeed = 24

local function getCostMultiplier()
	local multiplier = tonumber(localPlayer:GetAttribute("StaminaCostMultiplier"))
	if not multiplier or multiplier <= 0 then
		return 1
	end
	return multiplier
end

local function scaledCost(baseCost)
	return baseCost * getCostMultiplier()
end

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

local function ensureSprintWalkSpeed()
	sprintWalkSpeed = math.max(baseWalkSpeed + 8, baseWalkSpeed * 1.35)
end

local function applySprintState()
	if not humanoid then
		return
	end

	if sprintActive then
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
	applySprintState()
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
	ensureSprintWalkSpeed()
	setSprintActive(false)

	walkSpeedConn = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if not sprintActive then
			baseWalkSpeed = humanoid.WalkSpeed
			ensureSprintWalkSpeed()
		end
	end)
end

local function bindCharacter(character)
	local nextHumanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid")
	bindHumanoid(nextHumanoid)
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

	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		sprintInputHeld = true
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		sprintInputHeld = false
		setSprintActive(false)
	end
end)

UserInputService.JumpRequest:Connect(function()
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local jumpCost = scaledCost(JUMP_COST)
	if not consumeStamina(jumpCost) then
		humanoid.Jump = false
		return
	end

	applyStaminaBarVisuals()
end)

RunService.Heartbeat:Connect(function(dt)
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local wantsSprint = sprintInputHeld and humanoid.MoveDirection.Magnitude > 0.05
	if wantsSprint then
		local sprintCost = scaledCost(SPRINT_DRAIN_PER_SECOND) * dt
		if consumeStamina(sprintCost) then
			setSprintActive(true)
		else
			setSprintActive(false)
		end
	else
		setSprintActive(false)
		regenStamina(dt)
	end

	if currentStamina <= 0 then
		humanoid.Jump = false
	end

	applyStaminaBarVisuals()
end)

applyStaminaBarVisuals()
