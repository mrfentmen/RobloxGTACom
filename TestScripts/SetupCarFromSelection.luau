--[[
	SetupCarFromSelection - Studio Command Bar Script
	Run this in Roblox Studio Command Bar (View > Command Bar).

	What it does for each selected model:
	  1. Ensures required CarService items exist:
	     - Configurations (Folder + NumberValues)
	     - Chassis (BasePart)
	     - DriveSeat (VehicleSeat)
	  2. Adds CollectionService tag "car".
	  3. Welds model parts into one drivable assembly.
	  4. Applies sensible defaults (unanchored assembly, chassis collidable, visuals massless).

	Optional:
	  - Set AUTO_CREATE_THRUSTERS to true to create Thruster parts and WheelWeld objects
	    for wheel visuals (used by CarService thruster animation path).
--]]

local CollectionService = game:GetService("CollectionService")
local Selection = game:GetService("Selection")
local RunService = game:GetService("RunService")

local CAR_TAG = "car"
local AUTO_CREATE_THRUSTERS = false
local USE_TAGGED_MODELS_IF_NO_SELECTION = true
local ENFORCE_MODEL_SANITY_CHECKS = true
local MIN_WHEEL_PARTS = 2
local MAX_TOTAL_PARTS = 250
local SKIP_MODELS_WITH_NOTHING_MISSING = true

local DEFAULT_CONFIG = {
	Height = 1.5,
	Speed = 60,
	TurnSpeed = 3.5,
	Acceleration = 22,
	Braking = 30,
	SteerResponse = 10,
	SlipDamping = 6,
	SuspensionP = 1500,
	SuspensionD = 350,
	GyroP = 4000,
	GyroD = 850,
}

local function ensureNumberValue(parent, name, value)
	local node = parent:FindFirstChild(name)
	if node and node:IsA("NumberValue") then
		node.Value = value
		return node
	end

	if node and not node:IsA("NumberValue") then
		node:Destroy()
	end

	node = Instance.new("NumberValue")
	node.Name = name
	node.Value = value
	node.Parent = parent
	return node
end

local function ensureConfigurations(model)
	local folder = model:FindFirstChild("Configurations", true)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end

	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Configurations"
		folder.Parent = model
	end

	for name, value in pairs(DEFAULT_CONFIG) do
		ensureNumberValue(folder, name, value)
	end

	return folder
end

local function ensureChassis(model)
	local existing = model:FindFirstChild("Chassis", true)
	if existing and existing:IsA("BasePart") then
		existing.Anchored = false
		existing.CanCollide = true
		existing.Massless = false
		existing.Transparency = math.max(existing.Transparency, 0.5)
		return existing
	end

	if existing then
		existing:Destroy()
	end

	local bboxCFrame, bboxSize = model:GetBoundingBox()
	local chassis = Instance.new("Part")
	chassis.Name = "Chassis"
	chassis.Size = Vector3.new(
		math.max(3, bboxSize.X * 0.6),
		math.max(0.8, bboxSize.Y * 0.35),
		math.max(5, bboxSize.Z * 0.6)
	)
	-- Lower the generated chassis so hover suspension targets a realistic ride height.
	local verticalOffset = math.max(1.2, bboxSize.Y * 0.4)
	chassis.CFrame = bboxCFrame * CFrame.new(0, -verticalOffset, 0)
	chassis.Anchored = false
	chassis.CanCollide = true
	chassis.Massless = false
	chassis.Transparency = 1
	chassis.Parent = model
	return chassis
end

local function ensureDriveSeat(model, bboxCFrame, bboxSize)
	local existing = model:FindFirstChild("DriveSeat", true)
	if existing and (existing:IsA("VehicleSeat") or existing:IsA("Seat")) then
		existing.Anchored = false
		existing.CanCollide = false
		existing.Name = "DriveSeat"
		return existing
	end

	if existing then
		existing:Destroy()
	end

	local seat = Instance.new("VehicleSeat")
	seat.Name = "DriveSeat"
	seat.Size = Vector3.new(2, 1, 2)
	seat.CFrame = bboxCFrame * CFrame.new(0, math.max(1.5, bboxSize.Y * 0.15), 0)
	seat.Anchored = false
	seat.CanCollide = false
	seat.Parent = model
	return seat
end

local function hasWeldConstraintBetween(partA, partB)
	for _, child in ipairs(partA:GetChildren()) do
		if child:IsA("WeldConstraint") then
			if (child.Part0 == partA and child.Part1 == partB) or (child.Part0 == partB and child.Part1 == partA) then
				return true
			end
		end
	end
	for _, child in ipairs(partB:GetChildren()) do
		if child:IsA("WeldConstraint") then
			if (child.Part0 == partA and child.Part1 == partB) or (child.Part0 == partB and child.Part1 == partA) then
				return true
			end
		end
	end
	return false
end

local function ensureWeldConstraint(partA, partB)
	if hasWeldConstraintBetween(partA, partB) then
		return
	end
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = partA
	weld.Part1 = partB
	weld.Parent = partA
end

local function detectWheelParts(model)
	local wheels = {}
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			local lower = string.lower(desc.Name)
			if string.find(lower, "flw", 1, true)
				or string.find(lower, "frw", 1, true)
				or string.find(lower, "rlw", 1, true)
				or string.find(lower, "rrw", 1, true)
				or string.find(lower, "wheel", 1, true) then
				table.insert(wheels, desc)
			end
		end
	end
	return wheels
end

local function countBaseParts(model)
	local count = 0
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			count += 1
		end
	end
	return count
end

local function ensureThrusters(model, chassis)
	local wheels = detectWheelParts(model)
	local created = 0

	for _, wheel in ipairs(wheels) do
		local thruster = Instance.new("Part")
		thruster.Name = "Thruster"
		thruster.Size = Vector3.new(0.35, 0.35, 0.35)
		thruster.CFrame = CFrame.new(wheel.Position)
		thruster.Transparency = 1
		thruster.CanCollide = false
		thruster.Massless = true
		thruster.Anchored = false
		thruster.Parent = model

		ensureWeldConstraint(chassis, thruster)

		local wheelWeld = Instance.new("Weld")
		wheelWeld.Name = "WheelWeld"
		wheelWeld.Part0 = thruster
		wheelWeld.Part1 = wheel
		wheelWeld.C0 = thruster.CFrame:Inverse() * wheel.CFrame
		wheelWeld.C1 = CFrame.identity
		wheelWeld.Parent = thruster

		created += 1
	end

	return created
end

local function resolveSelectedModels()
	local seen = {}
	local targets = {}
	for _, instance in ipairs(Selection:Get()) do
		local target = nil
		if instance:IsA("Model") then
			target = instance
		elseif instance:IsA("BasePart") then
			target = instance
		else
			local modelAncestor = instance:FindFirstAncestorOfClass("Model")
			if modelAncestor then
				target = modelAncestor
			end
		end
		if target and not seen[target] then
			seen[target] = true
			table.insert(targets, target)
		end
	end
	return targets
end

local function resolveTaggedModelsInWorkspace()
	local targets = {}
	local seen = {}

	local function hasTaggedModelAncestor(instance)
		local parent = instance.Parent
		while parent do
			if parent:IsA("Model") and CollectionService:HasTag(parent, CAR_TAG) then
				return true
			end
			parent = parent.Parent
		end
		return false
	end

	for _, tagged in ipairs(CollectionService:GetTagged(CAR_TAG)) do
		if tagged:IsDescendantOf(workspace) and not seen[tagged] and not hasTaggedModelAncestor(tagged) then
			if tagged:IsA("Model") or tagged:IsA("BasePart") then
				seen[tagged] = true
				table.insert(targets, tagged)
			end
		end
	end
	return targets
end

local function normalizeTargetToModel(target)
	if target:IsA("Model") then
		if not CollectionService:HasTag(target, CAR_TAG) then
			CollectionService:AddTag(target, CAR_TAG)
		end
		return target, false
	end

	if not target:IsA("BasePart") then
		return nil, false
	end

	local ancestorModel = target:FindFirstAncestorOfClass("Model")
	if ancestorModel then
		if not CollectionService:HasTag(ancestorModel, CAR_TAG) then
			CollectionService:AddTag(ancestorModel, CAR_TAG)
		end
		return ancestorModel, false
	end

	local parent = target.Parent
	if not parent then
		return nil, false
	end

	local container = Instance.new("Model")
	container.Name = string.format("%s_Car", target.Name)
	container.Parent = parent
	target.Parent = container

	CollectionService:AddTag(container, CAR_TAG)
	if CollectionService:HasTag(target, CAR_TAG) then
		CollectionService:RemoveTag(target, CAR_TAG)
	end

	return container, true
end

local function getMissingRequirements(model)
	local missing = {}
	local configurations = model:FindFirstChild("Configurations", true)
	local chassis = model:FindFirstChild("Chassis", true)
	local driveSeat = model:FindFirstChild("DriveSeat", true)

	if not configurations then
		table.insert(missing, "Configurations")
	elseif not configurations:IsA("Folder") then
		table.insert(missing, "Configurations(folder)")
	end

	if not chassis then
		table.insert(missing, "Chassis")
	elseif not chassis:IsA("BasePart") then
		table.insert(missing, "Chassis(BasePart)")
	end

	if not driveSeat then
		table.insert(missing, "DriveSeat")
	elseif not (driveSeat:IsA("VehicleSeat") or driveSeat:IsA("Seat")) then
		table.insert(missing, "DriveSeat(Seat/VehicleSeat)")
	end

	return missing
end

local function setupModel(model)
	local missingBefore = getMissingRequirements(model)
	if SKIP_MODELS_WITH_NOTHING_MISSING and #missingBefore == 0 then
		return {
			model = model,
			configurations = model:FindFirstChild("Configurations", true),
			chassis = model:FindFirstChild("Chassis", true),
			driveSeat = model:FindFirstChild("DriveSeat", true),
			parts = countBaseParts(model),
			welds = 0,
			thrusters = 0,
			missingBefore = missingBefore,
			missingAfter = missingBefore,
			skipped = true,
		}
	end

	if ENFORCE_MODEL_SANITY_CHECKS then
		local totalParts = countBaseParts(model)
		local wheelCount = #detectWheelParts(model)
		if wheelCount < MIN_WHEEL_PARTS then
			error(string.format("Refusing model: only %d wheel-like part(s) found (min %d).", wheelCount, MIN_WHEEL_PARTS))
		end
		if totalParts > MAX_TOTAL_PARTS then
			error(string.format("Refusing model: %d parts exceeds safety max of %d. Adjust MAX_TOTAL_PARTS if intentional.", totalParts, MAX_TOTAL_PARTS))
		end
	end

	local bboxCFrame, bboxSize = model:GetBoundingBox()
	local configurations = ensureConfigurations(model)
	local chassis = ensureChassis(model)
	local driveSeat = ensureDriveSeat(model, bboxCFrame, bboxSize)

	local wheelSet = {}
	if AUTO_CREATE_THRUSTERS then
		for _, wheel in ipairs(detectWheelParts(model)) do
			wheelSet[wheel] = true
		end
	end

	local shouldRebuildAssembly = false
	for _, item in ipairs(missingBefore) do
		if item == "Chassis" or item == "Chassis(BasePart)" or item == "DriveSeat" or item == "DriveSeat(Seat/VehicleSeat)" then
			shouldRebuildAssembly = true
			break
		end
	end

	local basePartCount = 0
	local weldCount = 0
	if shouldRebuildAssembly then
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				basePartCount += 1
				desc.Anchored = false

				if desc ~= chassis and desc ~= driveSeat then
					desc.Massless = true
					desc.CanCollide = false
				end

				if desc ~= chassis and not wheelSet[desc] then
					local hadWeld = hasWeldConstraintBetween(chassis, desc)
					ensureWeldConstraint(chassis, desc)
					if not hadWeld then
						weldCount += 1
					end
				end
			end
		end
	else
		basePartCount = countBaseParts(model)
	end

	chassis.Massless = false
	chassis.CanCollide = true
	driveSeat.CanCollide = false

	pcall(function()
		model.PrimaryPart = chassis
	end)

	CollectionService:AddTag(model, CAR_TAG)

	local thrustersCreated = 0
	if AUTO_CREATE_THRUSTERS then
		thrustersCreated = ensureThrusters(model, chassis)
	end

	local missingAfter = getMissingRequirements(model)

	return {
		model = model,
		configurations = configurations,
		chassis = chassis,
		driveSeat = driveSeat,
		parts = basePartCount,
		welds = weldCount,
		thrusters = thrustersCreated,
		missingBefore = missingBefore,
		missingAfter = missingAfter,
		skipped = false,
	}
end

if not RunService:IsStudio() then
	error("[SetupCarFromSelection] This script is intended for Roblox Studio.")
end

local targets = resolveSelectedModels()
if #targets == 0 and USE_TAGGED_MODELS_IF_NO_SELECTION then
	targets = resolveTaggedModelsInWorkspace()
	if #targets > 0 then
		print(string.format("[SetupCarFromSelection] No selection detected. Using %d model(s) tagged '%s' in Workspace.", #targets, CAR_TAG))
	end
end

if #targets == 0 then
	warn("[SetupCarFromSelection] Select your car model first, or tag the model with 'car' and keep it in Workspace.")
	return
end

local processed = 0
for _, target in ipairs(targets) do
	local model, wrapped = normalizeTargetToModel(target)
	if not model then
		warn(string.format("[SetupCarFromSelection] Skipping unsupported target: %s", target:GetFullName()))
		continue
	end

	local ok, result = pcall(setupModel, model)
	if ok then
		processed += 1
		local beforeText = (#result.missingBefore > 0) and table.concat(result.missingBefore, ", ") or "none"
		local afterText = (#result.missingAfter > 0) and table.concat(result.missingAfter, ", ") or "none"
		if result.skipped then
			print(string.format(
				"[SetupCarFromSelection] %s skipped (nothing missing). missingBefore=[%s] wrappedPartToModel=%s",
				result.model:GetFullName(),
				beforeText,
				tostring(wrapped)
			))
		else
			print(string.format(
				"[SetupCarFromSelection] %s ready. missingBefore=[%s] missingAfter=[%s] parts=%d weldsAdded=%d thrustersAdded=%d wrappedPartToModel=%s",
				result.model:GetFullName(),
				beforeText,
				afterText,
				result.parts,
				result.welds,
				result.thrusters,
				tostring(wrapped)
			))
		end
	else
		warn(string.format("[SetupCarFromSelection] Failed on %s: %s", model:GetFullName(), tostring(result)))
	end
end

print(string.format("[SetupCarFromSelection] Complete. Processed %d/%d selected model(s).", processed, #targets))
