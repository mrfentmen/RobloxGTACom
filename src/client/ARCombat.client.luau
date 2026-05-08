local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

local ACTION_BY_CATEGORY = {
	pistol = "ShootPistol",
	glock = "ShootPistol",
	deserteagle = "ShootPistol",
	revolver = "ShootPistol",
	m1911 = "ShootPistol",
	silencedpistol = "ShootPistol",

	uzi = "ShootAR",
	mp5 = "ShootAR",
	tec9 = "ShootAR",
	m4a1 = "ShootAR",
	ak47 = "ShootAR",
	scarl = "ShootAR",
	ar = "ShootAR",

	pump = "ShootShotgun",
	tactical = "ShootShotgun",
	doublebarrel = "ShootShotgun",
	shotgun = "ShootShotgun",

	sniper = "ShootSniper",
	grenade = "ThrowGrenade",
	molotov = "ThrowGrenade",
	brick = "ThrowGrenade",
	rpg = "ThrowGrenade",
}

local AUTO_FIRE_CATEGORIES = {
	uzi = true,
	mp5 = true,
	tec9 = true,
	m4a1 = true,
	ak47 = true,
	scarl = true,
	ar = true,
}

local LOCAL_FIRE_COOLDOWN = {
	pistol = 0.21,
	glock = 0.21,
	deserteagle = 0.36,
	revolver = 0.31,
	m1911 = 0.23,
	silencedpistol = 0.26,
	uzi = 0.13,
	mp5 = 0.13,
	tec9 = 0.14,
	m4a1 = 0.10,
	ak47 = 0.11,
	scarl = 0.12,
	ar = 0.10,
	pump = 0.91,
	tactical = 0.76,
	doublebarrel = 1.01,
	shotgun = 0.76,
	sniper = 1.61,
	grenade = 1.25,
	molotov = 1.85,
	brick = 0.85,
	rpg = 2.05,
}

local isTriggerHeld = false
local nextShotAt = 0
local debugFolder
local debugLine
local debugTarget
local getEquippedToolAndCategory

local function isExplosiveCategory(category)
	return category == "grenade"
		or category == "molotov"
		or category == "brick"
		or category == "rpg"
end

local function normalizeItemId(raw)
	if typeof(raw) ~= "string" then
		return nil
	end

	local compact = select(1, string.gsub(raw, "^%s*(.-)%s*$", "%1"))
	local trimmed = string.lower(compact)
	if trimmed == "" then
		return nil
	end

	local aliases = {
		["desert eagle"] = "deserteagle",
		["desert_eagle"] = "deserteagle",
		["desert-eagle"] = "deserteagle",
		["silenced pistol"] = "silencedpistol",
		["silenced_pistol"] = "silencedpistol",
		["silenced-pistol"] = "silencedpistol",
		["ak-47"] = "ak47",
		["scar-l"] = "scarl",
		["double barrel"] = "doublebarrel",
		["double-barrel"] = "doublebarrel",
	}

	return aliases[trimmed] or trimmed
end

local function inferCategoryFromText(raw)
	local normalized = normalizeItemId(raw)
	if not normalized then
		return nil
	end

	if ACTION_BY_CATEGORY[normalized] then
		return normalized
	end

	if string.find(normalized, "desert", 1, true) and string.find(normalized, "eagle", 1, true) then
		return "deserteagle"
	end
	if string.find(normalized, "silenced", 1, true) and string.find(normalized, "pistol", 1, true) then
		return "silencedpistol"
	end
	if string.find(normalized, "revolver", 1, true) then
		return "revolver"
	end
	if string.find(normalized, "1911", 1, true) then
		return "m1911"
	end
	if string.find(normalized, "glock", 1, true) then
		return "glock"
	end

	if string.find(normalized, "shotgun", 1, true) then
		if string.find(normalized, "double", 1, true) then
			return "doublebarrel"
		end
		if string.find(normalized, "pump", 1, true) then
			return "pump"
		end
		if string.find(normalized, "tactical", 1, true) then
			return "tactical"
		end
		return "shotgun"
	end

	if string.find(normalized, "sniper", 1, true) then
		return "sniper"
	end

	if string.find(normalized, "grenade", 1, true) then
		return "grenade"
	end
	if string.find(normalized, "molotov", 1, true) then
		return "molotov"
	end
	if string.find(normalized, "brick", 1, true) then
		return "brick"
	end
	if string.find(normalized, "rpg", 1, true) then
		return "rpg"
	end

	return nil
end

local function inferToolCategory(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	return inferCategoryFromText(tool:GetAttribute("WeaponCategory"))
		or inferCategoryFromText(tool:GetAttribute("ItemId"))
		or inferCategoryFromText(tool:GetAttribute("InventoryItemId"))
		or inferCategoryFromText(tool.Name)
end

local function getMuzzleScore(name)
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

local function getToolMuzzleOrigin(tool)
	if not tool then
		return nil
	end

	local priorityNames = {
		muzzleattachment = 1,
		muzzle = 2,
		barreltip = 3,
		firepoint = 4,
		muzzleeffect = 5,
		muzzleflash = 6,
	}

	local bestPriority = math.huge
	local explicitPosition = nil
	for _, descendant in ipairs(tool:GetDescendants()) do
		local lowered = string.lower(descendant.Name)
		local priority = priorityNames[lowered]
		if priority then
			local position = nil
			if descendant:IsA("Attachment") then
				position = descendant.WorldPosition
			elseif descendant:IsA("BasePart") then
				position = descendant.Position + (descendant.CFrame.LookVector * ((descendant.Size.Z * 0.5) + 0.15))
			elseif descendant:IsA("ParticleEmitter") then
				local parentObj = descendant.Parent
				if parentObj and parentObj:IsA("Attachment") then
					position = parentObj.WorldPosition
				elseif parentObj and parentObj:IsA("BasePart") then
					position = parentObj.Position + (parentObj.CFrame.LookVector * ((parentObj.Size.Z * 0.5) + 0.15))
				end
			end

			if position and priority < bestPriority then
				bestPriority = priority
				explicitPosition = position
			end
		end
	end
	if explicitPosition then
		return explicitPosition
	end

	local bestAttachment = nil
	local bestAttachmentScore = -1
	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("Attachment") then
			local score = getMuzzleScore(descendant.Name)
			if score > bestAttachmentScore then
				bestAttachmentScore = score
				bestAttachment = descendant
			end
		end
	end
	if bestAttachment and bestAttachmentScore >= 100 then
		return bestAttachment.WorldPosition
	end

	local bestPart = nil
	local bestPartScore = -1
	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("BasePart") then
			local score = getMuzzleScore(descendant.Name)
			if score > bestPartScore then
				bestPartScore = score
				bestPart = descendant
			end
		end
	end
	if bestPart and bestPartScore >= 100 then
		return bestPart.Position + (bestPart.CFrame.LookVector * ((bestPart.Size.Z * 0.5) + 0.15))
	end

	local handle = tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return handle.Position + (handle.CFrame.LookVector * ((handle.Size.Z * 0.5) + 0.35))
	end

	return nil
end

local function ensureDebugVisuals()
	if debugFolder and debugFolder.Parent then
		return
	end

	debugFolder = Instance.new("Folder")
	debugFolder.Name = "GunAimDebug"
	debugFolder.Parent = Workspace

	debugLine = Instance.new("Part")
	debugLine.Name = "AimLine"
	debugLine.Anchored = true
	debugLine.CanCollide = false
	debugLine.CanTouch = false
	debugLine.CanQuery = false
	debugLine.Material = Enum.Material.Neon
	debugLine.Color = Color3.fromRGB(255, 235, 120)
	debugLine.Size = Vector3.new(0.08, 0.08, 1)
	debugLine.Transparency = 0.15
	debugLine.Parent = debugFolder

	debugTarget = Instance.new("Part")
	debugTarget.Name = "AimTarget"
	debugTarget.Anchored = true
	debugTarget.CanCollide = false
	debugTarget.CanTouch = false
	debugTarget.CanQuery = false
	debugTarget.Shape = Enum.PartType.Ball
	debugTarget.Material = Enum.Material.Neon
	debugTarget.Color = Color3.fromRGB(255, 90, 90)
	debugTarget.Size = Vector3.new(0.22, 0.22, 0.22)
	debugTarget.Transparency = 0.05
	debugTarget.Parent = debugFolder
end

local function setDebugVisible(visible)
	if not debugLine or not debugTarget then
		return
	end
	debugLine.Transparency = visible and 0.15 or 1
	debugTarget.Transparency = visible and 0.05 or 1
end

local function getCameraAimTarget(maxDistance)
	local camera = Workspace.CurrentCamera
	local character = localPlayer.Character
	if not camera or not character then
		return nil
	end

	local rayOrigin
	local direction
	if mouse and mouse.UnitRay and mouse.UnitRay.Direction.Magnitude > 0.001 then
		rayOrigin = mouse.UnitRay.Origin
		direction = mouse.UnitRay.Direction.Unit
	else
		rayOrigin = camera.CFrame.Position
		direction = camera.CFrame.LookVector
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character }

	local rayResult = Workspace:Raycast(rayOrigin, direction * maxDistance, rayParams)
	if rayResult then
		return rayResult.Position
	end

	return rayOrigin + (direction * maxDistance)
end

local function updateDebugVisuals()
	ensureDebugVisuals()

	local tool, category = getEquippedToolAndCategory()
	if not tool or not category then
		setDebugVisible(false)
		return
	end

	local muzzleOrigin = getToolMuzzleOrigin(tool)
	local aimTarget = getCameraAimTarget(900)
	if not muzzleOrigin or not aimTarget then
		setDebugVisible(false)
		return
	end

	local offset = aimTarget - muzzleOrigin
	local distance = offset.Magnitude
	if distance <= 0.01 then
		setDebugVisible(false)
		return
	end

	debugLine.Size = Vector3.new(0.08, 0.08, distance)
	debugLine.CFrame = CFrame.lookAt(muzzleOrigin, aimTarget) * CFrame.new(0, 0, -(distance * 0.5))
	debugTarget.Position = aimTarget
	setDebugVisible(true)
end

getEquippedToolAndCategory = function()
	local character = localPlayer.Character
	if not character then
		return nil, nil
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local category = inferToolCategory(child)

			if category and ACTION_BY_CATEGORY[category] then
				return child, category
			end
		end
	end

	return nil, nil
end

local function applyToolActivationMode(tool)
	if not tool or not tool:IsA("Tool") then
		return
	end

	local category = inferToolCategory(tool)

	if category and ACTION_BY_CATEGORY[category] then
		tool.ManualActivationOnly = true
	end
end

local function getAimRay(maxDistance)
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil, nil, nil
	end

	if mouse and mouse.UnitRay and mouse.UnitRay.Direction.Magnitude > 0.001 then
		local origin = mouse.UnitRay.Origin
		local direction = mouse.UnitRay.Direction.Unit
		return origin, origin + (direction * maxDistance), direction
	end

	local origin = camera.CFrame.Position
	local direction = camera.CFrame.LookVector
	return origin, origin + (direction * maxDistance), direction
end

local function tryFireOnce()
	if localPlayer:GetAttribute("IsDowned") == true then
		return
	end

	local _, category = getEquippedToolAndCategory()
	if not category then
		return
	end

	local now = os.clock()
	if now < nextShotAt then
		return
	end

	nextShotAt = now + (LOCAL_FIRE_COOLDOWN[category] or 0.2)
	local action = ACTION_BY_CATEGORY[category]
	if not action then
		return
	end

	if action == "ThrowGrenade" then
		local aimOrigin, aimPosition, aimDirection = getAimRay(300)
		actionRemote:FireServer({
			action = action,
			aimOrigin = aimOrigin,
			aimPosition = aimPosition,
			aimDirection = aimDirection,
		})
		return
	end

	if action == "ShootShotgun" then
		local aimOrigin, aimPosition, aimDirection = getAimRay(300)
		actionRemote:FireServer({
			action = action,
			aimOrigin = aimOrigin,
			aimPosition = aimPosition,
			aimDirection = aimDirection,
		})
		return
	end

	local aimOrigin, aimPosition, aimDirection = getAimRay(900)
	actionRemote:FireServer({
		action = action,
		aimOrigin = aimOrigin,
		aimPosition = aimPosition,
		aimDirection = aimDirection,
	})
end

task.spawn(function()
	while true do
		if isTriggerHeld then
			tryFireOnce()
		end
		task.wait(0.03)
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end

	if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonX then
		local _, category = getEquippedToolAndCategory()
		if not category or isExplosiveCategory(category) then
			return
		end
		actionRemote:FireServer({ action = "ReloadWeapon" })
		return
	end

	local isShootInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if not isShootInput then
		return
	end

	local _, category = getEquippedToolAndCategory()
	if not category then
		return
	end

	if AUTO_FIRE_CATEGORIES[category] then
		isTriggerHeld = true
		tryFireOnce()
		return
	end

	tryFireOnce()
end)

UserInputService.InputEnded:Connect(function(input)
	local isShootInput = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
		or input.KeyCode == Enum.KeyCode.ButtonR2
	if isShootInput then
		isTriggerHeld = false
	end
end)

localPlayer.CharacterAdded:Connect(function()
	isTriggerHeld = false
	nextShotAt = 0
end)

local function bindToolActivationModeForCharacter(character)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			applyToolActivationMode(child)
		end
	end

	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			applyToolActivationMode(child)
		end
	end)
end

if localPlayer.Character then
	bindToolActivationModeForCharacter(localPlayer.Character)
end

localPlayer.CharacterAdded:Connect(function(character)
	bindToolActivationModeForCharacter(character)
end)

local backpack = localPlayer:FindFirstChildOfClass("Backpack")
if backpack then
	for _, child in ipairs(backpack:GetChildren()) do
		if child:IsA("Tool") then
			applyToolActivationMode(child)
		end
	end

	backpack.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			applyToolActivationMode(child)
		end
	end)
end

-- Crosshair: poll at a lower rate to avoid scanning equipped tools every frame.
local GUN_CURSOR_ICON = "rbxassetid://251497633"
local CURSOR_UPDATE_INTERVAL = 0.1
local cursorUpdateElapsed = CURSOR_UPDATE_INTERVAL
RunService.Heartbeat:Connect(function(deltaTime)
	cursorUpdateElapsed += deltaTime
	if cursorUpdateElapsed < CURSOR_UPDATE_INTERVAL then
		return
	end
	cursorUpdateElapsed = 0

	local _, category = getEquippedToolAndCategory()
	if category then
		if mouse.Icon ~= GUN_CURSOR_ICON then
			mouse.Icon = GUN_CURSOR_ICON
		end
	else
		if mouse.Icon ~= "" then
			mouse.Icon = ""
		end
	end
end)
