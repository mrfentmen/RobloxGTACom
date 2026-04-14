local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local playerGui = localPlayer:WaitForChild("PlayerGui")
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local feedbackRemote = remoteFolder:WaitForChild(CombatRemotes.Feedback)

local SWING_SOUND_ID = "rbxasset://sounds/electronicpingshort.wav"
local HIT_SOUND_ID = "rbxasset://sounds/uuhhh.mp3"
local HEADSHOT_SOUND_ID = "rbxasset://sounds/impact_water.mp3"
local PISTOL_SHOT_SOUND_ID = "rbxasset://sounds/collide.wav"
local EMPTY_SOUND_ID = "rbxasset://sounds/electronicpingshort.wav"
local SHOTGUN_SHOT_SOUND_ID = "rbxasset://sounds/collide.wav"
local AR_SHOT_SOUND_ID = "rbxasset://sounds/collide.wav"
local SNIPER_SHOT_SOUND_ID = "rbxasset://sounds/collide.wav"
local GRENADE_THROW_SOUND_ID = "rbxasset://sounds/electronicpingshort.wav"
local GRENADE_EXPLODE_SOUND_ID = "rbxasset://sounds/explosion.wav"
local CURSOR_DEFAULT_ICON = "rbxassetid://251497633"
local CURSOR_HIT_ICON = "rbxassetid://70785856"

local CATEGORY_COLORS = {
	fist = Color3.fromRGB(255, 226, 140),
	knife = Color3.fromRGB(208, 218, 228),
	sword = Color3.fromRGB(160, 226, 255),
	blunt = Color3.fromRGB(255, 183, 128),
	pistol = Color3.fromRGB(255, 214, 116),
	glock = Color3.fromRGB(255, 214, 116),
	deserteagle = Color3.fromRGB(255, 214, 116),
	revolver = Color3.fromRGB(255, 214, 116),
	m1911 = Color3.fromRGB(255, 214, 116),
	silencedpistol = Color3.fromRGB(255, 214, 116),
	bullet = Color3.fromRGB(255, 214, 116),
	shotgun = Color3.fromRGB(255, 160, 60),
	ar = Color3.fromRGB(160, 230, 130),
	m4a1 = Color3.fromRGB(160, 230, 130),
	ak47 = Color3.fromRGB(160, 230, 130),
	scarl = Color3.fromRGB(160, 230, 130),
	uzi = Color3.fromRGB(214, 224, 135),
	mp5 = Color3.fromRGB(214, 224, 135),
	tec9 = Color3.fromRGB(214, 224, 135),
	sniper = Color3.fromRGB(120, 200, 255),
	grenade = Color3.fromRGB(137, 186, 95),
	molotov = Color3.fromRGB(240, 120, 30),
	brick = Color3.fromRGB(180, 100, 60),
	rpg = Color3.fromRGB(220, 80, 40),
}

local headshotGui = Instance.new("ScreenGui")
headshotGui.Name = "CombatHeadshotFeed"
headshotGui.ResetOnSpawn = false
headshotGui.DisplayOrder = 35
headshotGui.IgnoreGuiInset = true
headshotGui.Parent = playerGui

local headshotLabel = Instance.new("TextLabel")
headshotLabel.Name = "HeadshotLabel"
headshotLabel.AnchorPoint = Vector2.new(0.5, 0)
headshotLabel.Position = UDim2.fromScale(0.5, 0.18)
headshotLabel.Size = UDim2.fromOffset(300, 48)
headshotLabel.BackgroundColor3 = Color3.fromRGB(120, 22, 22)
headshotLabel.BackgroundTransparency = 1
headshotLabel.BorderSizePixel = 0
headshotLabel.Text = "HEADSHOT"
headshotLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
headshotLabel.TextTransparency = 1
headshotLabel.TextScaled = true
headshotLabel.Font = Enum.Font.Arcade
headshotLabel.Visible = false
headshotLabel.Parent = headshotGui

local headshotCorner = Instance.new("UICorner")
headshotCorner.CornerRadius = UDim.new(0, 8)
headshotCorner.Parent = headshotLabel

local headshotStroke = Instance.new("UIStroke")
headshotStroke.Color = Color3.fromRGB(255, 234, 140)
headshotStroke.Thickness = 2
headshotStroke.Transparency = 1
headshotStroke.Parent = headshotLabel

local headshotToken = 0
local brokenToken = 0
local emptyToken = 0
local reloadToken = 0
local attackAnimationToken = 0
local hitCursorToken = 0
local playARRecoilAnimation
local playSniperRecoilAnimation

local KNIFE_STAB_WINDUP = CFrame.Angles(math.rad(-18), math.rad(8), math.rad(28)) * CFrame.new(0.08, -0.02, -0.08)
local KNIFE_STAB_THRUST = CFrame.Angles(math.rad(42), 0, math.rad(10)) * CFrame.new(0, 0.02, -0.52)
local SWORD_SLASH_WINDUP = CFrame.Angles(math.rad(-34), math.rad(-30), math.rad(72)) * CFrame.new(0.14, 0.02, -0.08)
local SWORD_SLASH_FOLLOW = CFrame.Angles(math.rad(56), math.rad(18), math.rad(-34)) * CFrame.new(-0.16, -0.04, -0.34)
local BLUNT_SWING_WINDUP = CFrame.Angles(math.rad(-52), math.rad(-8), math.rad(48)) * CFrame.new(0.1, 0.04, 0.02)
local BLUNT_SWING_FOLLOW = CFrame.Angles(math.rad(34), math.rad(6), math.rad(-26)) * CFrame.new(-0.06, -0.08, -0.3)

local function getRightShoulderMotor(character)
	if not character then
		return nil
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("Motor6D") then
			if descendant.Name == "Right Shoulder" or descendant.Name == "RightShoulder" then
				return descendant
			end
		end
	end

	return nil
end

local function animateMotorTransform(motor, token, fromTransform, toTransform, duration)
	if not motor or token ~= attackAnimationToken then
		return false
	end

	duration = math.max(duration, 0.01)
	local startAt = os.clock()
	while token == attackAnimationToken and motor.Parent do
		local alpha = math.clamp((os.clock() - startAt) / duration, 0, 1)
		motor.Transform = fromTransform:Lerp(toTransform, alpha)
		if alpha >= 1 then
			return true
		end
		RunService.Heartbeat:Wait()
	end

	return false
end

local function playKnifeStabAnimation(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform

	task.spawn(function()
		local reachedWindup = animateMotorTransform(motor, token, baseTransform, KNIFE_STAB_WINDUP, 0.06)
		if not reachedWindup then
			return
		end

		local reachedThrust = animateMotorTransform(motor, token, KNIFE_STAB_WINDUP, KNIFE_STAB_THRUST, 0.08)
		if not reachedThrust then
			return
		end

		animateMotorTransform(motor, token, KNIFE_STAB_THRUST, CFrame.new(), 0.11)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

playARRecoilAnimation = function(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform
	local kick = CFrame.Angles(math.rad(-10), math.rad(4), math.rad(3)) * CFrame.new(0.01, -0.01, 0.07)

	task.spawn(function()
		local ok = animateMotorTransform(motor, token, baseTransform, kick, 0.03)
		if not ok then return end
		animateMotorTransform(motor, token, kick, CFrame.new(), 0.06)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

playSniperRecoilAnimation = function(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform
	local kick = CFrame.Angles(math.rad(-45), math.rad(14), math.rad(10)) * CFrame.new(0.06, -0.08, 0.38)

	task.spawn(function()
		local ok = animateMotorTransform(motor, token, baseTransform, kick, 0.06)
		if not ok then return end
		animateMotorTransform(motor, token, kick, CFrame.new(), 0.28)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

local function playSwordSlashAnimation(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform

	task.spawn(function()
		local reachedWindup = animateMotorTransform(motor, token, baseTransform, SWORD_SLASH_WINDUP, 0.08)
		if not reachedWindup then
			return
		end

		local reachedFollow = animateMotorTransform(motor, token, SWORD_SLASH_WINDUP, SWORD_SLASH_FOLLOW, 0.1)
		if not reachedFollow then
			return
		end

		animateMotorTransform(motor, token, SWORD_SLASH_FOLLOW, CFrame.new(), 0.13)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

local function playBluntSwingAnimation(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform

	task.spawn(function()
		local reachedWindup = animateMotorTransform(motor, token, baseTransform, BLUNT_SWING_WINDUP, 0.1)
		if not reachedWindup then
			return
		end

		local reachedFollow = animateMotorTransform(motor, token, BLUNT_SWING_WINDUP, BLUNT_SWING_FOLLOW, 0.12)
		if not reachedFollow then
			return
		end

		animateMotorTransform(motor, token, BLUNT_SWING_FOLLOW, CFrame.new(), 0.16)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

local function playPistolRecoilAnimation(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform
	local recoilBack = CFrame.Angles(math.rad(-18), math.rad(10), math.rad(6)) * CFrame.new(0.02, -0.03, 0.14)

	task.spawn(function()
		local reachedKick = animateMotorTransform(motor, token, baseTransform, recoilBack, 0.04)
		if not reachedKick then
			return
		end

		animateMotorTransform(motor, token, recoilBack, CFrame.new(), 0.08)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

local function playShotgunRecoilAnimation(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local character = localPlayer.Character
	local motor = getRightShoulderMotor(character)
	if not motor then
		return
	end

	attackAnimationToken += 1
	local token = attackAnimationToken
	local baseTransform = motor.Transform
	local recoilKick = CFrame.Angles(math.rad(-30), math.rad(12), math.rad(8)) * CFrame.new(0.04, -0.05, 0.22)

	task.spawn(function()
		local reachedKick = animateMotorTransform(motor, token, baseTransform, recoilKick, 0.05)
		if not reachedKick then
			return
		end

		animateMotorTransform(motor, token, recoilKick, CFrame.new(), 0.18)
		if token == attackAnimationToken and motor.Parent then
			motor.Transform = CFrame.new()
		end
	end)
end

local function getColor(category)
	return CATEGORY_COLORS[category] or Color3.fromRGB(255, 255, 255)
end

local function isAutoGunCategory(category)
	return category == "ar"
		or category == "m4a1"
		or category == "ak47"
		or category == "scarl"
		or category == "uzi"
		or category == "mp5"
		or category == "tec9"
end

local function isPistolCategory(category)
	return category == "pistol"
		or category == "glock"
		or category == "deserteagle"
		or category == "revolver"
		or category == "m1911"
		or category == "silencedpistol"
end

local function playSound(soundId, position)
	if typeof(soundId) ~= "string" or soundId == "" then
		return
	end

	local attachmentPart = Instance.new("Part")
	attachmentPart.Anchored = true
	attachmentPart.CanCollide = false
	attachmentPart.CanTouch = false
	attachmentPart.CanQuery = false
	attachmentPart.Size = Vector3.new(0.1, 0.1, 0.1)
	attachmentPart.Transparency = 1
	attachmentPart.Position = position
	attachmentPart.Parent = workspace

	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = 0.35
	sound.RollOffMaxDistance = 60
	sound.PlayOnRemove = true
	sound.Parent = attachmentPart
	sound:Destroy()

	Debris:AddItem(attachmentPart, 0.25)
end

local function createSlashVfx(origin, direction, color)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Size = Vector3.new(0.3, 0.3, 3.2)
	part.Transparency = 0.2
	part.CFrame = CFrame.lookAt(origin, origin + direction) * CFrame.new(0, 0, -1.6)
	part.Parent = workspace

	local tween = TweenService:Create(part, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.1, 0.1, 4),
		Transparency = 1,
	})
	tween:Play()
	Debris:AddItem(part, 0.15)
end

local function createHitVfx(position, color)
	local burst = Instance.new("Part")
	burst.Anchored = true
	burst.CanCollide = false
	burst.CanTouch = false
	burst.CanQuery = false
	burst.Material = Enum.Material.Neon
	burst.Shape = Enum.PartType.Ball
	burst.Color = color
	burst.Size = Vector3.new(0.9, 0.9, 0.9)
	burst.Transparency = 0.15
	burst.Position = position
	burst.Parent = workspace

	local tween = TweenService:Create(burst, TweenInfo.new(0.1, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = Vector3.new(2.8, 2.8, 2.8),
		Transparency = 1,
	})
	tween:Play()
	Debris:AddItem(burst, 0.12)
end

local function scoreMuzzleAttachmentName(name)
	if typeof(name) ~= "string" then
		return -1
	end

	local lowered = string.lower(name)
	if lowered == "muzzleattachment" or lowered == "muzzle" then
		return 1000
	end
	if lowered == "barreltip" or lowered == "barreltipattachment" then
		return 980
	end
	if lowered == "firepoint" or lowered == "firepointattachment" then
		return 960
	end

	local score = 0
	if string.find(lowered, "muzzle", 1, true) then
		score += 400
	end
	if string.find(lowered, "barrel", 1, true) then
		score += 300
	end
	if string.find(lowered, "tip", 1, true) then
		score += 150
	end
	if string.find(lowered, "fire", 1, true) or string.find(lowered, "shoot", 1, true) then
		score += 120
	end
	if string.find(lowered, "grip", 1, true) or string.find(lowered, "root", 1, true) then
		score -= 450
	end

	return score
end

local function getEquippedTool(player)
	local character = player and player.Character
	if not character then
		return nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			return child
		end
	end

	return nil
end

local function findDescendantByNames(root, className, names)
	if not root then
		return nil
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA(className) then
			local lowered = string.lower(descendant.Name)
			for _, candidate in ipairs(names) do
				if lowered == candidate then
					return descendant
				end
			end
		end
	end

	return nil
end

local function getDefaultCursorIcon()
	local tool = getEquippedTool(localPlayer)
	if tool and typeof(tool.TextureId) == "string" and tool.TextureId ~= "" then
		return tool.TextureId
	end
	return CURSOR_DEFAULT_ICON
end

local function playToolSoundForAttacker(attackerUserId, soundNameCandidates, fallbackSoundId, position)
	local attacker = Players:GetPlayerByUserId(attackerUserId or -1)
	local tool = getEquippedTool(attacker)
	if tool then
		local sound = findDescendantByNames(tool, "Sound", soundNameCandidates)
		if sound and typeof(sound.SoundId) == "string" and sound.SoundId ~= "" then
			playSound(sound.SoundId, position)
			return
		end
	end

	playSound(fallbackSoundId, position)
end

local function emitToolMuzzleEffect(tool, origin)
	if not tool then
		return false
	end

	local sourceEmitter = findDescendantByNames(tool, "ParticleEmitter", { "muzzleeffect", "muzzleflash" })
	if not sourceEmitter then
		return false
	end

	local muzzleAttachment = findDescendantByNames(tool, "Attachment", {
		"muzzleattachment",
		"muzzle",
		"barreltip",
		"firepoint",
	})
	if muzzleAttachment then
		local emitter = sourceEmitter:Clone()
		emitter.Parent = muzzleAttachment
		emitter:Emit(8)
		Debris:AddItem(emitter, 0.12)
		return true
	end

	local marker = Instance.new("Part")
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.Size = Vector3.new(0.1, 0.1, 0.1)
	marker.Transparency = 1
	marker.Position = origin
	marker.Parent = workspace

	local emitter = sourceEmitter:Clone()
	emitter.Parent = marker
	emitter:Emit(8)
	Debris:AddItem(marker, 0.15)
	Debris:AddItem(emitter, 0.12)
	return true
end

local function findBestMuzzleAttachment(tool)
	if not tool then
		return nil
	end

	local bestAttachment = nil
	local bestScore = -1
	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("Attachment") then
			local score = scoreMuzzleAttachmentName(descendant.Name)
			if score > bestScore then
				bestScore = score
				bestAttachment = descendant
			end
		end
	end

	if bestAttachment and bestScore >= 0 then
		return bestAttachment
	end

	return nil
end

local function findBestMuzzlePart(tool)
	if not tool then
		return nil
	end

	local bestPart = nil
	local bestScore = -1
	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("BasePart") then
			local score = scoreMuzzleAttachmentName(descendant.Name)
			if score > bestScore then
				bestScore = score
				bestPart = descendant
			end
		end
	end

	if bestPart and bestScore >= 100 then
		return bestPart
	end

	return nil
end

local function getLiveMuzzleOrigin(attackerUserId, fallbackOrigin)
	local player = Players:GetPlayerByUserId(attackerUserId or -1)
	local tool = getEquippedTool(player)
	if not tool then
		return fallbackOrigin
	end

	local muzzleAttachment = findBestMuzzleAttachment(tool)
	if muzzleAttachment then
		return muzzleAttachment.WorldPosition
	end

	local muzzlePart = findBestMuzzlePart(tool)
	if muzzlePart then
		return muzzlePart.Position + (muzzlePart.CFrame.LookVector * ((muzzlePart.Size.Z * 0.5) + 0.15))
	end

	local handle = tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return handle.Position + (handle.CFrame.LookVector * ((handle.Size.Z * 0.5) + 0.35))
	end

	return fallbackOrigin
end

local function createMuzzleFlash(attackerUserId, origin, color)
	local player = Players:GetPlayerByUserId(attackerUserId or -1)
	local tool = getEquippedTool(player)
	if emitToolMuzzleEffect(tool, origin) then
		return
	end

	local muzzleAttachment = findBestMuzzleAttachment(tool)

	if muzzleAttachment then
		local flashEmitter = Instance.new("ParticleEmitter")
		flashEmitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		flashEmitter.LightEmission = 1
		flashEmitter.Lifetime = NumberRange.new(0.03, 0.06)
		flashEmitter.Speed = NumberRange.new(0.1, 0.5)
		flashEmitter.Rate = 0
		flashEmitter.SpreadAngle = Vector2.new(16, 16)
		flashEmitter.Rotation = NumberRange.new(0, 360)
		flashEmitter.RotSpeed = NumberRange.new(-220, 220)
		flashEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.22),
			NumberSequenceKeypoint.new(1, 0),
		})
		flashEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.02),
			NumberSequenceKeypoint.new(1, 1),
		})
		flashEmitter.Color = ColorSequence.new(color, Color3.fromRGB(255, 245, 220))
		flashEmitter.Parent = muzzleAttachment
		flashEmitter:Emit(14)
		Debris:AddItem(flashEmitter, 0.08)
		return
	end

	local flash = Instance.new("Part")
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanTouch = false
	flash.CanQuery = false
	flash.Material = Enum.Material.Neon
	flash.Color = color
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.new(0.4, 0.4, 0.4)
	flash.Transparency = 0.15
	flash.Position = origin
	flash.Parent = workspace

	TweenService:Create(flash, TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(1.2, 1.2, 1.2),
	}):Play()

	Debris:AddItem(flash, 0.08)
end

local function createBulletTracerVfx(origin, endPosition, color, attackerUserId, emitFlash)
	local tracerOrigin = origin
	if typeof(tracerOrigin) ~= "Vector3" then
		tracerOrigin = getLiveMuzzleOrigin(attackerUserId, endPosition)
	end
	local direction = endPosition - tracerOrigin
	local distance = direction.Magnitude
	if distance <= 0.05 then
		return
	end

	local tracer = Instance.new("Part")
	tracer.Anchored = true
	tracer.CanCollide = false
	tracer.CanTouch = false
	tracer.CanQuery = false
	tracer.Material = Enum.Material.Neon
	tracer.Color = color
	tracer.Size = Vector3.new(0.12, 0.12, distance)
	tracer.Transparency = 0.08
	tracer.CFrame = CFrame.lookAt(tracerOrigin, endPosition) * CFrame.new(0, 0, -(distance * 0.5))
	tracer.Parent = workspace

	if emitFlash ~= false then
		createMuzzleFlash(attackerUserId, tracerOrigin, color)
	end

	TweenService:Create(tracer, TweenInfo.new(0.04, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.05, 0.05, distance),
	}):Play()

	Debris:AddItem(tracer, 0.06)
end

local function createExplosionVfx(position, color, radius)
	local blast = Instance.new("Part")
	blast.Anchored = true
	blast.CanCollide = false
	blast.CanTouch = false
	blast.CanQuery = false
	blast.Material = Enum.Material.Neon
	blast.Shape = Enum.PartType.Ball
	blast.Color = color
	blast.Size = Vector3.new(1, 1, 1)
	blast.Transparency = 0.15
	blast.Position = position
	blast.Parent = workspace

	local outer = Instance.new("Part")
	outer.Anchored = true
	outer.CanCollide = false
	outer.CanTouch = false
	outer.CanQuery = false
	outer.Material = Enum.Material.ForceField
	outer.Shape = Enum.PartType.Ball
	outer.Color = Color3.fromRGB(255, 230, 150)
	outer.Size = Vector3.new(1, 1, 1)
	outer.Transparency = 0.2
	outer.Position = position
	outer.Parent = workspace

	local burstRadius = math.max(2, radius or 18)
	TweenService:Create(blast, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(burstRadius * 1.2, burstRadius * 1.2, burstRadius * 1.2),
		Transparency = 1,
	}):Play()
	TweenService:Create(outer, TweenInfo.new(0.16, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
		Size = Vector3.new(burstRadius * 2, burstRadius * 2, burstRadius * 2),
		Transparency = 1,
	}):Play()

	Debris:AddItem(blast, 0.16)
	Debris:AddItem(outer, 0.2)
end

local function doLocalCameraKick(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local defaultFov = camera.FieldOfView
	local outTween = TweenService:Create(camera, TweenInfo.new(0.05, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
		FieldOfView = defaultFov + 2,
	})
	local inTween = TweenService:Create(camera, TweenInfo.new(0.09, Enum.EasingStyle.Sine, Enum.EasingDirection.In), {
		FieldOfView = defaultFov,
	})
	outTween.Completed:Connect(function()
		inTween:Play()
	end)
	outTween:Play()
end

local function showHeadshotPopup(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	headshotToken += 1
	local token = headshotToken

	headshotLabel.Visible = true
	headshotLabel.BackgroundTransparency = 0.25
	headshotLabel.TextTransparency = 0
	headshotStroke.Transparency = 0
	headshotLabel.Position = UDim2.fromScale(0.5, 0.2)

	local inTween = TweenService:Create(headshotLabel, TweenInfo.new(0.08, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.18),
		BackgroundTransparency = 0.18,
	})
	inTween:Play()

	task.delay(0.35, function()
		if token ~= headshotToken then
			return
		end
		local outTween = TweenService:Create(headshotLabel, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
		local strokeTween = TweenService:Create(headshotStroke, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		})
		outTween:Play()
		strokeTween:Play()
		outTween.Completed:Connect(function()
			if token ~= headshotToken then
				return
			end
			headshotLabel.Visible = false
		end)
	end)
end

local function showBrokenPopup(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	brokenToken += 1
	local token = brokenToken

	headshotLabel.Text = "WEAPON BROKEN"
	headshotLabel.BackgroundColor3 = Color3.fromRGB(78, 41, 18)
	headshotLabel.Visible = true
	headshotLabel.BackgroundTransparency = 0.2
	headshotLabel.TextTransparency = 0
	headshotStroke.Transparency = 0
	headshotLabel.Position = UDim2.fromScale(0.5, 0.2)

	local inTween = TweenService:Create(headshotLabel, TweenInfo.new(0.08, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.18),
		BackgroundTransparency = 0.12,
	})
	inTween:Play()

	task.delay(0.55, function()
		if token ~= brokenToken then
			return
		end
		local outTween = TweenService:Create(headshotLabel, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
		local strokeTween = TweenService:Create(headshotStroke, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		})
		outTween:Play()
		strokeTween:Play()
		outTween.Completed:Connect(function()
			if token ~= brokenToken then
				return
			end
			headshotLabel.Visible = false
			headshotLabel.Text = "HEADSHOT"
			headshotLabel.BackgroundColor3 = Color3.fromRGB(120, 22, 22)
		end)
	end)
end

local function showEmptyPopup(attackerUserId)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	emptyToken += 1
	local token = emptyToken

	headshotLabel.Text = "OUT OF AMMO"
	headshotLabel.BackgroundColor3 = Color3.fromRGB(78, 61, 18)
	headshotLabel.Visible = true
	headshotLabel.BackgroundTransparency = 0.2
	headshotLabel.TextTransparency = 0
	headshotStroke.Transparency = 0
	headshotLabel.Position = UDim2.fromScale(0.5, 0.2)

	local inTween = TweenService:Create(headshotLabel, TweenInfo.new(0.08, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.18),
		BackgroundTransparency = 0.12,
	})
	inTween:Play()

	task.delay(0.45, function()
		if token ~= emptyToken then
			return
		end
		local outTween = TweenService:Create(headshotLabel, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
		local strokeTween = TweenService:Create(headshotStroke, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		})
		outTween:Play()
		strokeTween:Play()
		outTween.Completed:Connect(function()
			if token ~= emptyToken then
				return
			end
			headshotLabel.Visible = false
			headshotLabel.Text = "HEADSHOT"
			headshotLabel.BackgroundColor3 = Color3.fromRGB(120, 22, 22)
		end)
	end)
end

local function showReloadPopup(attackerUserId, text, bgColor, holdSeconds)
	if attackerUserId ~= localPlayer.UserId then
		return
	end

	reloadToken += 1
	local token = reloadToken

	headshotLabel.Text = text
	headshotLabel.BackgroundColor3 = bgColor
	headshotLabel.Visible = true
	headshotLabel.BackgroundTransparency = 0.2
	headshotLabel.TextTransparency = 0
	headshotStroke.Transparency = 0
	headshotLabel.Position = UDim2.fromScale(0.5, 0.2)

	local inTween = TweenService:Create(headshotLabel, TweenInfo.new(0.08, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.18),
		BackgroundTransparency = 0.12,
	})
	inTween:Play()

	task.delay(holdSeconds, function()
		if token ~= reloadToken then
			return
		end
		local outTween = TweenService:Create(headshotLabel, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
		local strokeTween = TweenService:Create(headshotStroke, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		})
		outTween:Play()
		strokeTween:Play()
		outTween.Completed:Connect(function()
			if token ~= reloadToken then
				return
			end
			headshotLabel.Visible = false
			headshotLabel.Text = "HEADSHOT"
			headshotLabel.BackgroundColor3 = Color3.fromRGB(120, 22, 22)
		end)
	end)
end

feedbackRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local eventType = payload.eventType
	local category = payload.category
	local color = getColor(category)

	if eventType == "attack" then
		if typeof(payload.origin) ~= "Vector3" or typeof(payload.direction) ~= "Vector3" then
			return
		end
		if isPistolCategory(category) then
			createMuzzleFlash(payload.attackerUserId, payload.origin, color)
			playToolSoundForAttacker(payload.attackerUserId, { "firesound", "shoot", "shootsound" }, PISTOL_SHOT_SOUND_ID, payload.origin)
			doLocalCameraKick(payload.attackerUserId)
			playPistolRecoilAnimation(payload.attackerUserId)
			return
		end
		if isAutoGunCategory(category) then
			createMuzzleFlash(payload.attackerUserId, payload.origin, color)
			playToolSoundForAttacker(payload.attackerUserId, { "firesound", "shoot", "shootsound" }, AR_SHOT_SOUND_ID, payload.origin)
			doLocalCameraKick(payload.attackerUserId)
			playARRecoilAnimation(payload.attackerUserId)
			return
		end
		if category == "sniper" then
			createMuzzleFlash(payload.attackerUserId, payload.origin, color)
			playToolSoundForAttacker(payload.attackerUserId, { "firesound", "shoot", "shootsound" }, SNIPER_SHOT_SOUND_ID, payload.origin)
			doLocalCameraKick(payload.attackerUserId)
			playSniperRecoilAnimation(payload.attackerUserId)
			return
		end
		if category == "shotgun" then
			createMuzzleFlash(payload.attackerUserId, payload.origin, color)
			playToolSoundForAttacker(payload.attackerUserId, { "firesound", "shoot", "shootsound", "shot" }, SHOTGUN_SHOT_SOUND_ID, payload.origin)
			return
		end
		if category == "grenade" or category == "molotov" or category == "brick" or category == "rpg" then
			playToolSoundForAttacker(payload.attackerUserId, { "firesound", "throw", "shoot", "shootsound" }, GRENADE_THROW_SOUND_ID, payload.origin)
			doLocalCameraKick(payload.attackerUserId)
			return
		end
		createSlashVfx(payload.origin, payload.direction, color)
		playSound(SWING_SOUND_ID, payload.origin)
		doLocalCameraKick(payload.attackerUserId)
		if category == "knife" then
			playKnifeStabAnimation(payload.attackerUserId)
		elseif category == "sword" then
			playSwordSlashAnimation(payload.attackerUserId)
		elseif category == "blunt" then
			playBluntSwingAnimation(payload.attackerUserId)
		end
		return
	end

	if eventType == "hit" then
		if typeof(payload.hitPosition) ~= "Vector3" then
			return
		end
		local isHeadshot = payload.isHeadshot == true
		if isHeadshot then
			createHitVfx(payload.hitPosition, Color3.fromRGB(255, 75, 75))
			createHitVfx(payload.hitPosition, color)
			playToolSoundForAttacker(payload.attackerUserId, { "headshotsound", "headshot", "hitsound", "impact" }, HEADSHOT_SOUND_ID, payload.hitPosition)
			showHeadshotPopup(payload.attackerUserId)
		else
			createHitVfx(payload.hitPosition, color)
			playToolSoundForAttacker(payload.attackerUserId, { "hitsound", "impact", "hit", "hitmarker" }, HIT_SOUND_ID, payload.hitPosition)
		end

		if payload.attackerUserId == localPlayer.UserId then
			hitCursorToken += 1
			local token = hitCursorToken
			mouse.Icon = CURSOR_HIT_ICON

			local localTool = getEquippedTool(localPlayer)
			if localTool then
				local hitmarkSound = findDescendantByNames(localTool, "Sound", { "hitmark", "hitmarker" })
				if hitmarkSound then
					hitmarkSound:Play()
				end
			end

			task.delay(0.08, function()
				if token ~= hitCursorToken then
					return
				end
				mouse.Icon = getDefaultCursorIcon()
			end)
		end
	end

	if eventType == "weaponBroken" then
		showBrokenPopup(payload.attackerUserId)
		return
	end

	if eventType == "weaponEmpty" then
		playSound(EMPTY_SOUND_ID, workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position or Vector3.zero)
		showEmptyPopup(payload.attackerUserId)
		return
	end

	if eventType == "reloadStart" then
		showReloadPopup(payload.attackerUserId, "RELOADING", Color3.fromRGB(38, 74, 112), 0.3)
		return
	end

	if eventType == "reloadComplete" then
		showReloadPopup(payload.attackerUserId, "RELOADED", Color3.fromRGB(32, 96, 58), 0.25)
		return
	end

	if eventType == "explosion" then
		if typeof(payload.position) ~= "Vector3" then
			return
		end
		createExplosionVfx(payload.position, color, payload.radius)
		playSound(GRENADE_EXPLODE_SOUND_ID, payload.position)
		return
	end
end)
