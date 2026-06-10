local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DownedRemotes = require(ReplicatedStorage.Shared.DownedRemotes)

local DownedService = {}

local NORMAL_WALK_SPEED = 16
local NORMAL_JUMP_POWER = 50
local REVIVE_HEALTH = 40
local AUTO_REVIVE_ENABLED = true
local AUTO_REVIVE_SECONDS = 20
local OFFICIAL_DEATH_ANIMATION_SECONDS = 1.5
local REVIVE_HOLD_SECONDS = 4
local CARRY_HOLD_SECONDS = 0.4
local SELF_KILL_HOLD_SECONDS = 1.0
local STOMP_MAX_DISTANCE = 8
local STOMP_ALIGN_DISTANCE = 4
local STOMP_ANIMATION_SECONDS = 0.7
local STOMP_REQUEST_COOLDOWN = 0.2
local DOWNED_GROUND_BUFFER = 2.8
local DOWNED_HARD_FALLBACK_Y = -120
local LIMB_GROUND_MARGIN = 0.12
local LIMB_LIFT_MIN_THRESHOLD = 0.35
local LIMB_LIFT_MAX_STEP = 1.0
local DOWNED_RECOVER_HEALTH_RATIO = 0.30

local ATTR_IS_DOWNED = "IsDowned"
local ATTR_ANIMATION_STATE = "DownedAnimationState"
local ATTR_PENDING_HOSPITAL_RESPAWN = "PendingHospitalRespawn"
local ATTR_FORCE_OFFICIAL_DEATH = "ForceOfficialDeath"

local ANIMATION_STATE_NORMAL = "normal"
local ANIMATION_STATE_DOWNED = "downed"
local ANIMATION_STATE_CARRIED = "carried"
local ANIMATION_STATE_STOMP = "stomp"
local ANIMATION_STATE_OFFICIAL_DEAD = "official_dead"

local states = {}
local activeToken = {}
local carryByTarget = {}
local carryByCarrier = {}
local carryWeldByTarget = {}
local pendingHospitalRespawn = {}
local stompRequestUntil = {}
local remotes: any = {}
local getState
local tryStomp = nil
local triggerOfficialDeath = nil
local maintainDownedStability = nil
local performReviveTarget = nil
local toggleCarryTarget = nil

local function getSnapshot(player)
	local state = getState(player)
	if not state.isDowned then
		return {
			isDowned = false,
			autoReviveRemaining = -1,
			officialDeathRemaining = 0,
		}
	end

	local elapsed = math.max(0, os.clock() - (state.downedStartedAt or os.clock()))
	local autoRemaining = -1
	if AUTO_REVIVE_ENABLED then
		autoRemaining = math.max(0, AUTO_REVIVE_SECONDS - elapsed)
	end

	return {
		isDowned = true,
		autoReviveRemaining = autoRemaining,
		officialDeathRemaining = -1,
	}
end

local function pushSnapshot(player)
	if not remotes.updated then
		return
	end
	remotes.updated:FireClient(player, getSnapshot(player))
end

local function runTimerBroadcast(player, token)
	task.spawn(function()
		while activeToken[player.UserId] == token do
			local state = getState(player)
			if not state.isDowned then
				break
			end
			if maintainDownedStability then
				maintainDownedStability(player)
			end
			pushSnapshot(player)
			task.wait(0.25)
		end
		pushSnapshot(player)
	end)
end

local function createRemotes()
	local folder = ReplicatedStorage:FindFirstChild(DownedRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = DownedRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local getSnapshotRemote = folder:FindFirstChild(DownedRemotes.GetSnapshot)
	if getSnapshotRemote and not getSnapshotRemote:IsA("RemoteFunction") then
		getSnapshotRemote:Destroy()
		getSnapshotRemote = nil
	end
	if not getSnapshotRemote then
		getSnapshotRemote = Instance.new("RemoteFunction")
		getSnapshotRemote.Name = DownedRemotes.GetSnapshot
		getSnapshotRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(DownedRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = DownedRemotes.Updated
		updatedRemote.Parent = folder
	end

	local actionRemote = folder:FindFirstChild(DownedRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = DownedRemotes.Action
		actionRemote.Parent = folder
	end

	remotes.getSnapshot = getSnapshotRemote
	remotes.updated = updatedRemote
	remotes.action = actionRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return getSnapshot(player)
	end
end

local function getCharacterParts(player)
	local character = player.Character
	if not character then
		return nil, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then
		return nil, nil, nil
	end
	return character, humanoid, root
end

local function setAnimationState(player, animationState)
	player:SetAttribute(ATTR_ANIMATION_STATE, animationState)
end

local function applyAnimationIdDefaults(player)
	player:SetAttribute("DownedAnimId", 0)
	player:SetAttribute("CarriedAnimId", 0)
	player:SetAttribute("StompAnimId", 0)
	player:SetAttribute("OfficialDeathAnimId", 0)
end

getState = function(player)
	local state = states[player.UserId]
	if not state then
		state = {
			isDowned = false,
			hasOfficialDeath = false,
			downedStartedAt = 0,
			prompts = nil,
			connections = {},
			lastStabilityCheck = 0,
		}
		states[player.UserId] = state
	end
	return state
end

local function setMovement(humanoid, walkSpeed, jumpPower)
	humanoid.WalkSpeed = walkSpeed
	humanoid.JumpPower = jumpPower
end

local RAGDOLL_TAG_PREFIX = "DownedRagdoll_"

local function clearRagdollRuntime(character)
	if not character then
		return
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BallSocketConstraint") and string.sub(descendant.Name, 1, #RAGDOLL_TAG_PREFIX) == RAGDOLL_TAG_PREFIX then
			descendant:Destroy()
		elseif descendant:IsA("Attachment") and string.sub(descendant.Name, 1, #RAGDOLL_TAG_PREFIX) == RAGDOLL_TAG_PREFIX then
			descendant:Destroy()
		end
	end
end

local function enforceRagdollCollisions(character)
	if not character then
		return
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			if descendant.Name == "HumanoidRootPart" then
				descendant.CanCollide = false
			else
				descendant.CanCollide = true
			end
		end
	end
end

local function enableRagdollConstraints(character, player)
	if not character then
		return
	end

	clearRagdollRuntime(character)

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("Motor6D") then
			local part0 = descendant.Part0
			local part1 = descendant.Part1
			if part0 and part1 then
				local attachment0 = Instance.new("Attachment")
				attachment0.Name = RAGDOLL_TAG_PREFIX .. descendant.Name .. "_A0"
				attachment0.CFrame = descendant.C0
				attachment0.Parent = part0

				local attachment1 = Instance.new("Attachment")
				attachment1.Name = RAGDOLL_TAG_PREFIX .. descendant.Name .. "_A1"
				attachment1.CFrame = descendant.C1
				attachment1.Parent = part1

				local socket = Instance.new("BallSocketConstraint")
				socket.Name = RAGDOLL_TAG_PREFIX .. descendant.Name
				socket.Attachment0 = attachment0
				socket.Attachment1 = attachment1
				socket.LimitsEnabled = true
				socket.TwistLimitsEnabled = true
				socket.Parent = descendant.Parent
			end

			descendant.Enabled = false
		end
	end

	enforceRagdollCollisions(character)
	-- Roblox can briefly reset character collisions during state transitions;
	-- enforce again to keep limbs from clipping through the floor.
	task.defer(function()
		if character.Parent then
			enforceRagdollCollisions(character)
		end
	end)
	task.delay(0.15, function()
		if character.Parent then
			enforceRagdollCollisions(character)
		end
	end)
end

local function disableRagdollConstraints(player)
	local character = player.Character
	if character then
		clearRagdollRuntime(character)

		for _, motor in ipairs(character:GetDescendants()) do
			if motor:IsA("Motor6D") then
				motor.Enabled = true
			end
		end
	end
end

local function setCharacterNetworkOwnerServer(character)
	if not character then
		return
	end
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") and not descendant.Anchored then
			pcall(function()
				descendant:SetNetworkOwner(nil)
			end)
		end
	end
end

local function setCharacterNetworkOwnershipAuto(character)
	if not character then
		return
	end
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") and not descendant.Anchored then
			pcall(function()
				descendant:SetNetworkOwnershipAuto()
			end)
		end
	end
end

local function setRagdollState(player, enabled)
	local character, humanoid = getCharacterParts(player)
	if not humanoid then
		return
	end
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = true

	if enabled then
		humanoid.AutoRotate = false
		humanoid.PlatformStand = true
		humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
		enableRagdollConstraints(character, player)
		setCharacterNetworkOwnerServer(character)
	else
		disableRagdollConstraints(player)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
		humanoid.PlatformStand = false
		humanoid.AutoRotate = true
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		setCharacterNetworkOwnershipAuto(character)
	end
end

local function findHospitalSpawnPart()
	local fallbackSpawnLocation = nil
	for _, instance in ipairs(Workspace:GetDescendants()) do
		if instance:IsA("SpawnLocation") and not fallbackSpawnLocation then
			fallbackSpawnLocation = instance
		end

		if not instance:IsA("BasePart") then
			continue
		end

		if instance:GetAttribute("IsHospitalSpawn") == true then
			return instance
		end

		local lowerName = string.lower(instance.Name)
		if string.find(lowerName, "hospital", 1, true) then
			return instance
		end
	end

	return fallbackSpawnLocation
end

local function moveCharacterToHospital(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	local hospitalSpawn = findHospitalSpawnPart()
	if not hospitalSpawn then
		return
	end

	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = hospitalSpawn.CFrame + Vector3.new(0, 4, 0)
end

local function isSpaceOccupied(character, centerCFrame)
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { character }
	overlapParams.MaxParts = 20

	local probeSize = Vector3.new(4, 6, 4)
	local parts = Workspace:GetPartBoundsInBox(centerCFrame, probeSize, overlapParams)
	for _, part in ipairs(parts) do
		if part and part:IsA("BasePart") and part.CanCollide then
			return true
		end
	end

	return false
end

local function unstuckCharacterAfterRevive(character)
	if not character then
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	local base = root.CFrame
	local offsets = {
		Vector3.new(0, 0, 0),
		Vector3.new(0, 2.5, 0),
		Vector3.new(0, 5, 0),
		Vector3.new(3, 2.5, 0),
		Vector3.new(-3, 2.5, 0),
		Vector3.new(0, 2.5, 3),
		Vector3.new(0, 2.5, -3),
		Vector3.new(5, 4, 0),
		Vector3.new(-5, 4, 0),
		Vector3.new(0, 4, 5),
		Vector3.new(0, 4, -5),
	}

	for _, offset in ipairs(offsets) do
		local candidate = base + offset
		if not isSpaceOccupied(character, candidate) then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.CFrame = candidate
			return
		end
	end

	-- On revive we keep players local; avoid hospital/spawn fallback teleports.
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = base + Vector3.new(0, 3, 0)
end

local function tryMoveToNearestFreeSpot(character, baseCFrame)
	if not character then
		return false
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end

	local offsets = {
		Vector3.new(0, 0, 0),
		Vector3.new(0, 2.5, 0),
		Vector3.new(0, 5, 0),
		Vector3.new(0, 8, 0),
		Vector3.new(3, 2.5, 0),
		Vector3.new(-3, 2.5, 0),
		Vector3.new(0, 2.5, 3),
		Vector3.new(0, 2.5, -3),
		Vector3.new(6, 3.5, 0),
		Vector3.new(-6, 3.5, 0),
		Vector3.new(0, 3.5, 6),
		Vector3.new(0, 3.5, -6),
		Vector3.new(8, 5, 8),
		Vector3.new(-8, 5, 8),
		Vector3.new(8, 5, -8),
		Vector3.new(-8, 5, -8),
	}

	for _, offset in ipairs(offsets) do
		local candidate = baseCFrame + offset
		if not isSpaceOccupied(character, candidate) then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.CFrame = candidate
			return true
		end
	end

	return false
end

local function maintainLimbGroundClearance(character, root)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character }

	local neededLift = 0
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant.Name ~= "HumanoidRootPart" then
			local rayOrigin = descendant.Position + Vector3.new(0, 2, 0)
			local groundHit = Workspace:Raycast(rayOrigin, Vector3.new(0, -12, 0), rayParams)
			if groundHit then
				local partBottomY = descendant.Position.Y - (descendant.Size.Y * 0.5)
				local targetBottomY = groundHit.Position.Y + LIMB_GROUND_MARGIN
				if partBottomY < targetBottomY then
					neededLift = math.max(neededLift, targetBottomY - partBottomY)
				end
			end
		end
	end

	if neededLift >= LIMB_LIFT_MIN_THRESHOLD then
		local liftStep = math.min(neededLift, LIMB_LIFT_MAX_STEP)
		local orientation = root.CFrame - root.Position
		root.CFrame = CFrame.new(root.Position.X, root.Position.Y + liftStep, root.Position.Z) * orientation
	end
end

maintainDownedStability = function(player)
	local state = getState(player)
	if not state or not state.isDowned then
		return
	end

	local character, humanoid, root = getCharacterParts(player)
	if not character or not humanoid or not root then
		return
	end

	-- Debounce: frequent enough to prevent sink, infrequent enough to avoid jitter.
	local now = os.clock()
	if now - state.lastStabilityCheck < 1.0 then
		return
	end
	state.lastStabilityCheck = now

	if root.Position.Y < DOWNED_HARD_FALLBACK_Y then
		-- Keep downed players near their current location instead of teleporting to spawn.
		local orientation = root.CFrame - root.Position
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.CFrame = CFrame.new(root.Position.X, DOWNED_HARD_FALLBACK_Y + 16, root.Position.Z) * orientation
	end
end

local function dropCarriedTarget(targetPlayer)
	local targetUserId = targetPlayer.UserId
	local carrierUserId = carryByTarget[targetUserId]
	if not carrierUserId then
		return
	end

	local targetState = getState(targetPlayer)

	local carrier = Players:GetPlayerByUserId(carrierUserId)
	carryByTarget[targetUserId] = nil
	carryByCarrier[carrierUserId] = nil

	local weld = carryWeldByTarget[targetUserId]
	carryWeldByTarget[targetUserId] = nil
	if weld then
		weld:Destroy()
	end

	local _, _, targetRoot = getCharacterParts(targetPlayer)
	if targetRoot then
		targetRoot:SetAttribute("CarriedBy", 0)
	end

	if targetState.hasOfficialDeath or targetState.isDowned then
		setRagdollState(targetPlayer, true)
	else
		setRagdollState(targetPlayer, false)
	end

	if carrier then
		local _, carrierHumanoid = getCharacterParts(carrier)
		if carrierHumanoid then
			setMovement(carrierHumanoid, NORMAL_WALK_SPEED, NORMAL_JUMP_POWER)
		end
	end

	if targetState.hasOfficialDeath then
		setAnimationState(targetPlayer, ANIMATION_STATE_OFFICIAL_DEAD)
	elseif targetState.isDowned then
		setAnimationState(targetPlayer, ANIMATION_STATE_DOWNED)
	else
		setAnimationState(targetPlayer, ANIMATION_STATE_NORMAL)
	end
end

performReviveTarget = function(actor, targetPlayer)
	local actorState = getState(actor)
	if actor == targetPlayer then
		return
	end
	if actorState and (actorState.isDowned or actorState.hasOfficialDeath) then
		return
	end

	local targetState = getState(targetPlayer)
	if not targetState.isDowned then
		return
	end

	dropCarriedTarget(targetPlayer)

	local _, targetHumanoid = getCharacterParts(targetPlayer)
	if not targetHumanoid then
		return
	end

	targetState.isDowned = false
	targetState.downedStartedAt = 0
	activeToken[targetPlayer.UserId] = (activeToken[targetPlayer.UserId] or 0) + 1
	targetPlayer:SetAttribute(ATTR_IS_DOWNED, false)
	setAnimationState(targetPlayer, ANIMATION_STATE_NORMAL)
	setRagdollState(targetPlayer, false)
	targetHumanoid.Health = math.min(targetHumanoid.MaxHealth, REVIVE_HEALTH)
	setMovement(targetHumanoid, NORMAL_WALK_SPEED, NORMAL_JUMP_POWER)
	unstuckCharacterAfterRevive(targetPlayer.Character)
	setPromptState(targetPlayer)
	pushSnapshot(targetPlayer)
end

toggleCarryTarget = function(actor, targetPlayer)
	local actorState = getState(actor)
	if actorState and (actorState.isDowned or actorState.hasOfficialDeath) then
		return
	end

	if actor == targetPlayer then
		return
	end

	local targetState = getState(targetPlayer)
	if not targetState.isDowned then
		return
	end

	local _, actorHumanoid, actorRoot = getCharacterParts(actor)
	local _, targetHumanoid, targetRoot = getCharacterParts(targetPlayer)
	if not actorHumanoid or not actorRoot or not targetHumanoid or not targetRoot then
		return
	end
	if actorHumanoid.Health <= 0 then
		return
	end

	if carryByTarget[targetPlayer.UserId] == actor.UserId then
		dropCarriedTarget(targetPlayer)
		setPromptState(targetPlayer)
		return
	end

	if carryByTarget[targetPlayer.UserId] then
		return
	end

	if carryByCarrier[actor.UserId] then
		return
	end

	carryByTarget[targetPlayer.UserId] = actor.UserId
	carryByCarrier[actor.UserId] = targetPlayer.UserId

	targetRoot.CFrame = actorRoot.CFrame * CFrame.new(0, 0, -2)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = actorRoot
	weld.Part1 = targetRoot
	weld.Parent = targetRoot
	carryWeldByTarget[targetPlayer.UserId] = weld

	targetHumanoid.PlatformStand = true
	targetRoot:SetAttribute("CarriedBy", actor.UserId)
	setAnimationState(targetPlayer, ANIMATION_STATE_CARRIED)
	setMovement(actorHumanoid, 10, NORMAL_JUMP_POWER)
	setPromptState(targetPlayer)
end

local function setPromptState(targetPlayer)
	local state = getState(targetPlayer)
	if not state.prompts then
		return
	end

	local revivePrompt = state.prompts.revivePrompt
	local carryPrompt = state.prompts.carryPrompt
	local stompPrompt = state.prompts.stompPrompt
	local selfKillPrompt = state.prompts.selfKillPrompt

	local isDowned = state.isDowned
	local isBeingCarried = carryByTarget[targetPlayer.UserId] ~= nil
	revivePrompt.Enabled = isDowned and not isBeingCarried
	carryPrompt.Enabled = isDowned
	stompPrompt.Enabled = isDowned and not isBeingCarried
	if selfKillPrompt then
		selfKillPrompt.Enabled = isDowned
	end

	if isBeingCarried then
		carryPrompt.ActionText = "Drop"
	else
		carryPrompt.ActionText = "Carry"
	end
end

local function createPrompts(targetPlayer, root)
	local state = getState(targetPlayer)
	if state.prompts then
		state.prompts.revivePrompt.Parent = root
		state.prompts.carryPrompt.Parent = root
		state.prompts.stompPrompt.Parent = root
		if state.prompts.selfKillPrompt then
			state.prompts.selfKillPrompt.Parent = root
		end
		return
	end

	local revivePrompt = Instance.new("ProximityPrompt")
	revivePrompt.Name = "RevivePrompt"
	revivePrompt.ActionText = "Revive"
	revivePrompt.ObjectText = targetPlayer.Name
	revivePrompt.HoldDuration = REVIVE_HOLD_SECONDS
	revivePrompt.MaxActivationDistance = 10
	revivePrompt.Style = Enum.ProximityPromptStyle.Custom
	revivePrompt.KeyboardKeyCode = Enum.KeyCode.R
	revivePrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	revivePrompt.RequiresLineOfSight = false
	revivePrompt.Enabled = false
	revivePrompt.Parent = root

	local carryPrompt = Instance.new("ProximityPrompt")
	carryPrompt.Name = "CarryPrompt"
	carryPrompt.ActionText = "Carry"
	carryPrompt.ObjectText = targetPlayer.Name
	carryPrompt.HoldDuration = CARRY_HOLD_SECONDS
	carryPrompt.MaxActivationDistance = 10
	carryPrompt.Style = Enum.ProximityPromptStyle.Custom
	carryPrompt.KeyboardKeyCode = Enum.KeyCode.E
	carryPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	carryPrompt.RequiresLineOfSight = false
	carryPrompt.Enabled = false
	carryPrompt.Parent = root

	local stompPrompt = Instance.new("ProximityPrompt")
	stompPrompt.Name = "StompPrompt"
	stompPrompt.ActionText = "Stomp"
	stompPrompt.ObjectText = targetPlayer.Name
	stompPrompt.HoldDuration = 0
	stompPrompt.MaxActivationDistance = STOMP_MAX_DISTANCE
	stompPrompt.Style = Enum.ProximityPromptStyle.Custom
	stompPrompt.KeyboardKeyCode = Enum.KeyCode.T
	stompPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	stompPrompt.RequiresLineOfSight = false
	stompPrompt.Enabled = false
	stompPrompt.Parent = root

	local selfKillPrompt = Instance.new("ProximityPrompt")
	selfKillPrompt.Name = "SelfKillPrompt"
	selfKillPrompt.ActionText = "Give Up"
	selfKillPrompt.ObjectText = targetPlayer.Name
	selfKillPrompt.HoldDuration = SELF_KILL_HOLD_SECONDS
	selfKillPrompt.MaxActivationDistance = 10
	selfKillPrompt.KeyboardKeyCode = Enum.KeyCode.K
	selfKillPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	selfKillPrompt.RequiresLineOfSight = false
	selfKillPrompt.Enabled = false
	selfKillPrompt.Parent = root

	stompPrompt.Triggered:Connect(function(actor)
		tryStomp(actor, targetPlayer)
	end)

	selfKillPrompt.Triggered:Connect(function(actor)
		if actor ~= targetPlayer then
			return
		end

		local targetState = getState(targetPlayer)
		if not targetState.isDowned or targetState.hasOfficialDeath then
			return
		end

		targetPlayer:SetAttribute(ATTR_FORCE_OFFICIAL_DEATH, true)
		triggerOfficialDeath(targetPlayer, true)
	end)

	revivePrompt.Triggered:Connect(function(actor)
		performReviveTarget(actor, targetPlayer)
	end)

	carryPrompt.Triggered:Connect(function(actor)
		toggleCarryTarget(actor, targetPlayer)
	end)

	state.prompts = {
		revivePrompt = revivePrompt,
		carryPrompt = carryPrompt,
		stompPrompt = stompPrompt,
		selfKillPrompt = selfKillPrompt,
	}

	-- Immediately apply prompt state based on current isDowned status
	setPromptState(targetPlayer)
end

triggerOfficialDeath = function(player, instantFinish)
	local state = getState(player)
	if state.hasOfficialDeath then
		return
	end

	local shouldForce = player:GetAttribute(ATTR_FORCE_OFFICIAL_DEATH) == true
	if not state.isDowned and not shouldForce then
		return
	end

	dropCarriedTarget(player)
	state.isDowned = false
	state.downedStartedAt = 0
	state.hasOfficialDeath = true
	player:SetAttribute(ATTR_FORCE_OFFICIAL_DEATH, false)
	pendingHospitalRespawn[player.UserId] = true
	activeToken[player.UserId] = (activeToken[player.UserId] or 0) + 1
	player:SetAttribute(ATTR_IS_DOWNED, false)
	player:SetAttribute(ATTR_PENDING_HOSPITAL_RESPAWN, true)
	setAnimationState(player, ANIMATION_STATE_OFFICIAL_DEAD)

	local character, humanoid, root = getCharacterParts(player)
	if not character or not humanoid then
		return
	end

	setMovement(humanoid, 0, 0)
	setRagdollState(player, true)
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end

	local finishDelay = instantFinish and 0 or OFFICIAL_DEATH_ANIMATION_SECONDS
	task.delay(finishDelay, function()
		local currentState = getState(player)
		if not currentState.hasOfficialDeath then
			return
		end
		if player.Character ~= character then
			return
		end

		local _, finalHumanoid = getCharacterParts(player)
		if not finalHumanoid then
			return
		end

		-- Re-enable Dead state so humanoid.Died fires, money penalty triggers,
		-- and Roblox auto-respawn kicks in (CharacterAdded -> hospital teleport).
		finalHumanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
		finalHumanoid.Health = 0

		-- Some experiences disable automatic character loading; enforce a respawn
		-- fallback so Give Up always behaves as a full death and returns to spawn flow.
		task.delay(0.25, function()
			if player.Parent ~= Players then
				return
			end
			local latestState = getState(player)
			if not latestState.hasOfficialDeath then
				return
			end
			if player.Character == character then
				player:LoadCharacter()
			end
		end)
	end)

	setPromptState(player)
	pushSnapshot(player)
end

tryStomp = function(actor, targetPlayer)
	local now = os.clock()
	if now < (stompRequestUntil[actor.UserId] or 0) then
		return
	end
	stompRequestUntil[actor.UserId] = now + STOMP_REQUEST_COOLDOWN

	if actor == targetPlayer then
		return
	end

	local actorState = getState(actor)
	if actorState.isDowned or actorState.hasOfficialDeath then
		return
	end

	local targetState = getState(targetPlayer)
	if not targetState.isDowned or targetState.hasOfficialDeath then
		return
	end

	local _, _, actorRoot = getCharacterParts(actor)
	local _, _, targetRoot = getCharacterParts(targetPlayer)
	if not actorRoot or not targetRoot then
		return
	end

	if (actorRoot.Position - targetRoot.Position).Magnitude > STOMP_MAX_DISTANCE then
		return
	end

	local toTargetFlat = Vector3.new(
		targetRoot.Position.X - actorRoot.Position.X,
		0,
		targetRoot.Position.Z - actorRoot.Position.Z
	)
	if toTargetFlat.Magnitude < 0.001 then
		toTargetFlat = Vector3.new(targetRoot.CFrame.LookVector.X, 0, targetRoot.CFrame.LookVector.Z)
	end
	if toTargetFlat.Magnitude > 0.001 then
		local direction = toTargetFlat.Unit
		local alignedActorPos = targetRoot.Position - (direction * STOMP_ALIGN_DISTANCE)
		alignedActorPos = Vector3.new(alignedActorPos.X, actorRoot.Position.Y, alignedActorPos.Z)

		actorRoot.AssemblyLinearVelocity = Vector3.zero
		actorRoot.AssemblyAngularVelocity = Vector3.zero
		targetRoot.AssemblyLinearVelocity = Vector3.zero
		targetRoot.AssemblyAngularVelocity = Vector3.zero
		actorRoot.CFrame = CFrame.lookAt(
			alignedActorPos,
			Vector3.new(targetRoot.Position.X, alignedActorPos.Y, targetRoot.Position.Z)
		)
	end

	setAnimationState(actor, ANIMATION_STATE_STOMP)
	task.delay(STOMP_ANIMATION_SECONDS, function()
		local actorCurrentState = getState(actor)
		if actorCurrentState.isDowned or actorCurrentState.hasOfficialDeath then
			return
		end
		if actor:GetAttribute(ATTR_ANIMATION_STATE) == ANIMATION_STATE_STOMP then
			setAnimationState(actor, ANIMATION_STATE_NORMAL)
		end
	end)

	targetPlayer:SetAttribute(ATTR_FORCE_OFFICIAL_DEATH, true)
	triggerOfficialDeath(targetPlayer, true)
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	if payload.action == "SystemReset" then
		local state = getState(player)
		if state.hasOfficialDeath then
			return
		end
		player:SetAttribute(ATTR_FORCE_OFFICIAL_DEATH, true)
		triggerOfficialDeath(player, true)
		return
	end

	if payload.action == "GiveUp" then
		local state = getState(player)
		if state.isDowned and not state.hasOfficialDeath then
			player:SetAttribute(ATTR_FORCE_OFFICIAL_DEATH, true)
			triggerOfficialDeath(player, true)
		end
		return
	end

	if payload.action ~= "Stomp" and payload.action ~= "ReviveTarget" and payload.action ~= "ToggleCarryTarget" then
		return
	end

	if typeof(payload.targetUserId) ~= "number" then
		return
	end

	local targetPlayer = Players:GetPlayerByUserId(payload.targetUserId)
	if not targetPlayer then
		return
	end
	if targetPlayer == player then
		return
	end

	if payload.action == "Stomp" then
		tryStomp(player, targetPlayer)
		return
	end

	if payload.action == "ReviveTarget" then
		performReviveTarget(player, targetPlayer)
		return
	end

	toggleCarryTarget(player, targetPlayer)
end

local function reviveSelfFromDowned(player)
	local state = getState(player)
	if not state.isDowned then
		return
	end

	dropCarriedTarget(player)
	state.isDowned = false
	state.downedStartedAt = 0
	activeToken[player.UserId] = (activeToken[player.UserId] or 0) + 1
	player:SetAttribute(ATTR_IS_DOWNED, false)
	setAnimationState(player, ANIMATION_STATE_NORMAL)

	local _, humanoid = getCharacterParts(player)
	if not humanoid then
		return
	end

	humanoid.PlatformStand = false
	setRagdollState(player, false)
	humanoid.Health = math.min(humanoid.MaxHealth, REVIVE_HEALTH)
	setMovement(humanoid, NORMAL_WALK_SPEED, NORMAL_JUMP_POWER)
	unstuckCharacterAfterRevive(player.Character)
	setPromptState(player)
	pushSnapshot(player)
end

local function enterDowned(player)
	local state = getState(player)
	if state.isDowned then
		return
	end
	if state.hasOfficialDeath then
		return
	end

	local character, humanoid, root = getCharacterParts(player)
	if not character or not humanoid or not root then
		return
	end

	state.isDowned = true
	state.downedStartedAt = os.clock()
	player:SetAttribute(ATTR_IS_DOWNED, true)
	setAnimationState(player, ANIMATION_STATE_DOWNED)
	humanoid.Health = math.max(1, humanoid.Health)
	setRagdollState(player, true)
	setMovement(humanoid, 0, 0)

	createPrompts(player, root)
	setPromptState(player)

	local token = (activeToken[player.UserId] or 0) + 1
	activeToken[player.UserId] = token
	runTimerBroadcast(player, token)

	if AUTO_REVIVE_ENABLED then
		task.delay(AUTO_REVIVE_SECONDS, function()
			if activeToken[player.UserId] ~= token then
				return
			end
			reviveSelfFromDowned(player)
		end)
	end
end

local function clearState(player)
	local state = states[player.UserId]
	if not state then
		return
	end

	for _, conn in ipairs(state.connections) do
		conn:Disconnect()
	end
	state.connections = {}

	dropCarriedTarget(player)
	local carryingTarget = carryByCarrier[player.UserId]
	if carryingTarget then
		local target = Players:GetPlayerByUserId(carryingTarget)
		if target then
			dropCarriedTarget(target)
		end
	end

	if state.prompts then
		state.prompts.revivePrompt:Destroy()
		state.prompts.carryPrompt:Destroy()
		state.prompts.stompPrompt:Destroy()
		if state.prompts.selfKillPrompt then
			state.prompts.selfKillPrompt:Destroy()
		end
		state.prompts = nil
	end

	states[player.UserId] = nil
	activeToken[player.UserId] = nil
	carryByCarrier[player.UserId] = nil
	carryByTarget[player.UserId] = nil
	carryWeldByTarget[player.UserId] = nil
	pendingHospitalRespawn[player.UserId] = nil
end

local function onCharacter(player, character)
	local state = getState(player)

	-- If the player was downed (or mid-official-death) when Roblox's system
	-- respawn button fired a new character, treat it as an official death so
	-- they land at the hospital instead of re-entering the downed state.
	local wasDownedOnRespawn = (state.isDowned or state.hasOfficialDeath)
		and not pendingHospitalRespawn[player.UserId]

	-- Disconnect all old character listeners before resetting state.
	for _, conn in ipairs(state.connections) do
		conn:Disconnect()
	end
	state.connections = {}

	state.hasOfficialDeath = false
	state.isDowned = false
	state.downedStartedAt = 0
	player:SetAttribute(ATTR_FORCE_OFFICIAL_DEATH, false)
	player:SetAttribute(ATTR_IS_DOWNED, false)
	setAnimationState(player, ANIMATION_STATE_NORMAL)

	if wasDownedOnRespawn then
		pendingHospitalRespawn[player.UserId] = true
		player:SetAttribute(ATTR_PENDING_HOSPITAL_RESPAWN, true)
	end

	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not root then
		return
	end

	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = true
	humanoid.AutoRotate = true
	humanoid.PlatformStand = false
	setMovement(humanoid, NORMAL_WALK_SPEED, NORMAL_JUMP_POWER)

	-- Ensure all body parts have collision enabled and Motor6Ds are enabled
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") then
			part.CanCollide = part.Name ~= "HumanoidRootPart"
		elseif part:IsA("Motor6D") then
			part.Enabled = true
		end
	end
	clearRagdollRuntime(character)

	pushSnapshot(player)

	if pendingHospitalRespawn[player.UserId] then
		pendingHospitalRespawn[player.UserId] = nil
		player:SetAttribute(ATTR_PENDING_HOSPITAL_RESPAWN, false)
		task.defer(function()
			if player.Character ~= character then
				return
			end
			moveCharacterToHospital(character)
		end)
	else
		player:SetAttribute(ATTR_PENDING_HOSPITAL_RESPAWN, false)
	end

	createPrompts(player, root)
	setPromptState(player)

	local healthConn = humanoid.HealthChanged:Connect(function(health)
		local currentState = getState(player)
		if currentState.hasOfficialDeath then
			return
		end
		if currentState.isDowned and health > 0 then
			local threshold = math.max(1, math.floor((humanoid.MaxHealth or 100) * DOWNED_RECOVER_HEALTH_RATIO))
			if health >= threshold then
				reviveSelfFromDowned(player)
				return
			end
		end
		if currentState.isDowned and health <= 0 then
			humanoid.Health = 1
			return
		end
		if health <= 0 and player:GetAttribute(ATTR_FORCE_OFFICIAL_DEATH) == true then
			triggerOfficialDeath(player)
			return
		end
		if health <= 0 and not currentState.isDowned then
			enterDowned(player)
		end
	end)

	local diedConn = humanoid.Died:Connect(function()
		local currentState = getState(player)
		if currentState.hasOfficialDeath or player:GetAttribute(ATTR_FORCE_OFFICIAL_DEATH) == true then
			triggerOfficialDeath(player)
			return
		end

		if not currentState.isDowned then
			enterDowned(player)
		else
			humanoid.Health = math.max(humanoid.Health, 1)
		end
	end)

	local stateConn = humanoid.StateChanged:Connect(function(oldState, newState)
		local currentState = getState(player)
		if currentState.hasOfficialDeath or currentState.isDowned then
			return
		end
		if newState == Enum.HumanoidStateType.Dead then
			if player:GetAttribute(ATTR_FORCE_OFFICIAL_DEATH) == true then
				triggerOfficialDeath(player)
			else
				enterDowned(player)
			end
		end
	end)

	table.insert(state.connections, healthConn)
	table.insert(state.connections, diedConn)
	table.insert(state.connections, stateConn)
end

function DownedService.Init()
	createRemotes()
	Players.PlayerAdded:Connect(function(player)
		getState(player)
		applyAnimationIdDefaults(player)
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end)
		if player.Character then
			onCharacter(player, player.Character)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		clearState(player)
		stompRequestUntil[player.UserId] = nil
	end)

	if remotes.action then
		remotes.action.OnServerEvent:Connect(handleAction)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		getState(player)
		applyAnimationIdDefaults(player)
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end)
		if player.Character then
			onCharacter(player, player.Character)
		end
	end
end

function DownedService.reviveSelf(player)
	return false
end

return DownedService
