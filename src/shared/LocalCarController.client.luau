local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local scriptCarValue = script:WaitForChild("Car")

local DEFAULT_SPEED = 60
local DEFAULT_TURN_SPEED = 2.4
local DEFAULT_ACCEL = 22
local DEFAULT_BRAKE = 30
local DEFAULT_STEER_RESPONSE = 10
local DEFAULT_SLIP_DAMPING = 6

local currentCar = nil
local currentChassis = nil
local currentDriveSeat = nil
local currentConfigurations = nil

local function getNumberValue(container, name, defaultValue)
	if not container then
		return defaultValue
	end
	local valueObject = container:FindFirstChild(name)
	if valueObject and valueObject:IsA("NumberValue") then
		return valueObject.Value
	end
	return defaultValue
end

local function getSeatInput(seat)
	local throttle = 0
	local steer = 0
	if seat:IsA("VehicleSeat") then
		throttle = seat.ThrottleFloat
		steer = -seat.SteerFloat
	else
		throttle = seat.Throttle
		steer = -seat.Steer
	end
	return math.clamp(throttle, -1, 1), math.clamp(steer, -1, 1)
end

local function clearCarState()
	currentCar = nil
	currentChassis = nil
	currentDriveSeat = nil
	currentConfigurations = nil
end

local function refreshCarState()
	local model = scriptCarValue.Value
	if model == currentCar then
		return
	end

	clearCarState()
	if not (model and model:IsA("Model")) then
		return
	end

	local configurations = model:FindFirstChild("Configurations", true)
	local chassis = model:FindFirstChild("Chassis", true)
	local driveSeat = model:FindFirstChild("DriveSeat", true)
	if not configurations or not chassis or not driveSeat then
		return
	end
	if not chassis:IsA("BasePart") then
		return
	end
	if not (driveSeat:IsA("VehicleSeat") or driveSeat:IsA("Seat")) then
		return
	end

	currentCar = model
	currentChassis = chassis
	currentDriveSeat = driveSeat
	currentConfigurations = configurations
end

scriptCarValue:GetPropertyChangedSignal("Value"):Connect(refreshCarState)
refreshCarState()

RunService.Heartbeat:Connect(function(dt)
	refreshCarState()
	if not (currentCar and currentCar.Parent and currentChassis and currentDriveSeat and currentConfigurations) then
		return
	end

	local character = localPlayer.Character
	local occupant = currentDriveSeat.Occupant
	if not (character and occupant and occupant.Parent == character) then
		return
	end

	local throttle, steer = getSeatInput(currentDriveSeat)
	local topSpeed = math.max(1, getNumberValue(currentConfigurations, "Speed", DEFAULT_SPEED))
	local turnSpeed = math.max(0, getNumberValue(currentConfigurations, "TurnSpeed", DEFAULT_TURN_SPEED))
	local accelRate = math.max(0, getNumberValue(currentConfigurations, "Acceleration", DEFAULT_ACCEL))
	local brakeRate = math.max(0, getNumberValue(currentConfigurations, "Braking", DEFAULT_BRAKE))
	local steerResponse = math.max(0, getNumberValue(currentConfigurations, "SteerResponse", DEFAULT_STEER_RESPONSE))
	local slipDamping = math.max(0, getNumberValue(currentConfigurations, "SlipDamping", DEFAULT_SLIP_DAMPING))
	local step = math.max(1 / 240, tonumber(dt) or (1 / 60))
	local driveDirection = throttle < -0.05 and -1 or 1

	local cf = currentChassis.CFrame
	local forward = cf.LookVector
	local right = cf.RightVector
	local steerAngle = steer * 0.45 * driveDirection
	local steerDir = (forward * math.cos(steerAngle) + right * math.sin(steerAngle)).Unit

	local targetPlanar = steerDir * (throttle * topSpeed)
	local currentLinear = currentChassis.AssemblyLinearVelocity
	local planarVel = Vector3.new(currentLinear.X, 0, currentLinear.Z)
	local response = throttle == 0 and brakeRate or accelRate
	local alpha = math.clamp(response * step, 0, 1)
	local slipFactor = math.clamp(1 - (slipDamping * step), 0.15, 1)
	local newPlanar = planarVel:Lerp(targetPlanar, alpha) * slipFactor
	currentChassis.AssemblyLinearVelocity = Vector3.new(newPlanar.X, currentLinear.Y, newPlanar.Z)

	local currentAngular = currentChassis.AssemblyAngularVelocity
	local angDamp = math.clamp(1 - (6 * step), 0.2, 1)
	local yawRate = currentAngular.Y * angDamp
	if math.abs(throttle) > 0.05 then
		local targetYawRate = steer * turnSpeed * math.abs(throttle) * driveDirection
		local yawAlpha = math.clamp(steerResponse * step, 0, 1)
		yawRate = yawRate + ((targetYawRate - yawRate) * yawAlpha)
	end
	currentChassis.AssemblyAngularVelocity = Vector3.new(currentAngular.X * angDamp, yawRate, currentAngular.Z * angDamp)
end)