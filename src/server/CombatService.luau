local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryService = require(script.Parent.InventoryService)
local ShieldService = require(script.Parent.ShieldService)

local CombatService = {}

local WEAPON_PROFILES = {
	fist = { damage = 10, range = 6.5, cooldown = 0.22, coneDot = 0.25, lunge = 14, knockback = 36, knockUp = 10 },
	knife = { damage = 20, range = 7, cooldown = 0.28, coneDot = 0.2, lunge = 16, knockback = 44, knockUp = 12 },
	sword = { damage = 32, range = 9, cooldown = 0.34, coneDot = 0.1, lunge = 18, knockback = 54, knockUp = 16 },
	blunt = { damage = 20, range = 8, cooldown = 0.31, coneDot = 0.15, lunge = 15, knockback = 58, knockUp = 18 },
	sandal = { damage = 12, range = 6.5, cooldown = 0.25, coneDot = 0.25, lunge = 12, knockback = 30, knockUp = 8 },
	pistol = { damage = 18, range = 240, cooldown = 0.2, ammoItemId = "pistolammo", knockback = 10, knockUp = 3, magazineSize = 12, reloadTime = 1.35 },
	glock = { damage = 18, range = 240, cooldown = 0.2, ammoItemId = "pistolammo", knockback = 10, knockUp = 3, magazineSize = 17, reloadTime = 1.3 },
	deserteagle = { damage = 40, range = 240, cooldown = 0.35, ammoItemId = "pistolammo", knockback = 20, knockUp = 5, magazineSize = 7, reloadTime = 1.65 },
	revolver = { damage = 35, range = 240, cooldown = 0.3, ammoItemId = "pistolammo", knockback = 18, knockUp = 5, magazineSize = 6, reloadTime = 1.8 },
	m1911 = { damage = 25, range = 240, cooldown = 0.22, ammoItemId = "pistolammo", knockback = 12, knockUp = 3, magazineSize = 8, reloadTime = 1.45 },
	silencedpistol = { damage = 20, range = 220, cooldown = 0.25, ammoItemId = "pistolammo", knockback = 8, knockUp = 2, magazineSize = 15, reloadTime = 1.4 },
	uzi = { damage = 12, range = 200, cooldown = 0.12, ammoItemId = "smgammo", knockback = 6, knockUp = 2, magazineSize = 25, reloadTime = 1.7 },
	mp5 = { damage = 15, range = 220, cooldown = 0.12, ammoItemId = "smgammo", knockback = 7, knockUp = 2, magazineSize = 30, reloadTime = 1.85 },
	tec9 = { damage = 14, range = 210, cooldown = 0.13, ammoItemId = "smgammo", knockback = 6, knockUp = 2, magazineSize = 20, reloadTime = 1.6 },
	pump = { damage = 50, pellets = 8, spread = 0.14, range = 90, cooldown = 0.9, ammoItemId = "shotgunammo", knockback = 28, knockUp = 8, magazineSize = 6, reloadTime = 2.1 },
	tactical = { damage = 35, pellets = 8, spread = 0.14, range = 90, cooldown = 0.75, ammoItemId = "shotgunammo", knockback = 22, knockUp = 6, magazineSize = 8, reloadTime = 2.0 },
	doublebarrel = { damage = 50, pellets = 8, spread = 0.2, range = 85, cooldown = 1.0, ammoItemId = "shotgunammo", knockback = 30, knockUp = 8, magazineSize = 2, reloadTime = 1.75 },
	m4a1 = { damage = 18, range = 300, cooldown = 0.09, ammoItemId = "rifleammo", knockback = 8, knockUp = 2, magazineSize = 30, reloadTime = 2.0 },
	ak47 = { damage = 20, range = 310, cooldown = 0.1, ammoItemId = "rifleammo", knockback = 9, knockUp = 2, magazineSize = 30, reloadTime = 2.2 },
	scarl = { damage = 25, range = 320, cooldown = 0.11, ammoItemId = "rifleammo", knockback = 11, knockUp = 3, magazineSize = 20, reloadTime = 2.05 },
	ar = { damage = 18, range = 300, cooldown = 0.09, ammoItemId = "arammo", knockback = 8, knockUp = 2, magazineSize = 30, reloadTime = 2.0 },
	sniper = { damage = 90, range = 800, cooldown = 1.6, ammoItemId = "sniperAmmo", knockback = 40, knockUp = 8, magazineSize = 5, reloadTime = 2.6 },
	grenade = { maxDamage = 100, radius = 22, cooldown = 1.2, throwSpeed = 88, fuseSeconds = 1.7 },
	molotov = { damagePerSecond = 10, duration = 7, radius = 20, cooldown = 1.8, throwSpeed = 85, fuseSeconds = 0.5 },
	brick = { maxDamage = 30, radius = 15, cooldown = 0.8, throwSpeed = 80, fuseSeconds = 0 },
	rpg = { maxDamage = 100, splashDamage = 70, radius = 25, cooldown = 2.0, throwSpeed = 95, fuseSeconds = 0 },
}

local HEADSHOT_MULTIPLIER_WEAPON = 1.6
local HEADSHOT_MULTIPLIER_BULLET = 1.5

local TARGET_HIT_COOLDOWN = 0.12
local BLOCK_MAX_HITS = 4
local BLOCK_COOLDOWN_SECONDS = 5

local lastAttackAt = {}
local lastHitAt = {}
local toolConnections = {}
local blockStateByUserId = {}
local remotes: any = {}
local consumeWeaponDurability

local function emitFeedback(payload)
	if not remotes.feedback then
		return
	end
	remotes.feedback:FireAllClients(payload)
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

local function isAliveAndActive(player)
	local _, humanoid = getCharacterParts(player)
	if not humanoid then
		return false
	end
	if humanoid.Health <= 0 then
		return false
	end
	if player:GetAttribute("IsDowned") == true then
		return false
	end
	return true
end

local function getBlockState(player)
	local state = blockStateByUserId[player.UserId]
	if not state then
		state = {
			isBlocking = false,
			hitsRemaining = BLOCK_MAX_HITS,
			cooldownUntil = 0,
		}
		blockStateByUserId[player.UserId] = state
	end
	return state
end

local function syncBlockAttributes(player, state)
	local now = os.clock()
	player:SetAttribute("IsBlocking", state.isBlocking == true)
	player:SetAttribute("BlockHitsRemaining", state.hitsRemaining)
	player:SetAttribute("BlockCooldownRemaining", math.max(0, state.cooldownUntil - now))
end

local function stopBlocking(player)
	local state = getBlockState(player)
	state.isBlocking = false
	syncBlockAttributes(player, state)
end

local function setBlocking(player, enabled)
	local state = getBlockState(player)
	local now = os.clock()

	if now >= state.cooldownUntil and state.hitsRemaining <= 0 then
		state.hitsRemaining = BLOCK_MAX_HITS
	end

	if not enabled then
		state.isBlocking = false
		syncBlockAttributes(player, state)
		return
	end

	if not isAliveAndActive(player) then
		state.isBlocking = false
		syncBlockAttributes(player, state)
		return
	end

	if now < state.cooldownUntil then
		state.isBlocking = false
		syncBlockAttributes(player, state)
		return
	end

	if state.hitsRemaining <= 0 then
		state.cooldownUntil = now + BLOCK_COOLDOWN_SECONDS
		state.isBlocking = false
		syncBlockAttributes(player, state)
		return
	end

	state.isBlocking = true
	syncBlockAttributes(player, state)
end

local function consumeBlockHit(targetPlayer)
	local state = getBlockState(targetPlayer)
	local now = os.clock()

	if not state.isBlocking then
		return false
	end

	if now < state.cooldownUntil then
		state.isBlocking = false
		syncBlockAttributes(targetPlayer, state)
		return false
	end

	if state.hitsRemaining <= 0 then
		state.cooldownUntil = now + BLOCK_COOLDOWN_SECONDS
		state.isBlocking = false
		syncBlockAttributes(targetPlayer, state)
		return false
	end

	state.hitsRemaining = math.max(0, state.hitsRemaining - 1)
	if state.hitsRemaining <= 0 then
		state.isBlocking = false
		state.cooldownUntil = now + BLOCK_COOLDOWN_SECONDS
	end

	syncBlockAttributes(targetPlayer, state)
	return true
end

local function isHeadPart(hitPart)
	if not hitPart or not hitPart:IsA("BasePart") then
		return false
	end
	return string.lower(hitPart.Name) == "head"
end

local function calculateDamage(baseDamage, damageClass, hitPart)
	local damage = math.max(1, math.floor(baseDamage))
	local isHeadshot = isHeadPart(hitPart)

	if isHeadshot then
		if damageClass == "bullet" then
			damage = math.max(1, math.floor((baseDamage * HEADSHOT_MULTIPLIER_BULLET) + 0.5))
		elseif damageClass == "weapon" then
			damage = math.max(1, math.floor((baseDamage * HEADSHOT_MULTIPLIER_WEAPON) + 0.5))
		end
	end

	return damage, isHeadshot
end

local function inferWeaponCategoryFromTool(tool)
	local attrCategory = tool:GetAttribute("WeaponCategory")
	if typeof(attrCategory) == "string" then
		local lowered = string.lower(attrCategory)
		if WEAPON_PROFILES[lowered] then
			return lowered
		end
	end

	local attrItemId = tool:GetAttribute("ItemId")
	if typeof(attrItemId) ~= "string" then
		attrItemId = tool:GetAttribute("InventoryItemId")
	end

	local nameSource = typeof(attrItemId) == "string" and attrItemId or tool.Name
	local lowered = string.lower(nameSource)

	if string.find(lowered, "knife", 1, true) then
		return "knife"
	end
	if string.find(lowered, "sword", 1, true) or string.find(lowered, "katana", 1, true) then
		return "sword"
	end
	if string.find(lowered, "sandal", 1, true) then
		return "sandal"
	end
	if string.find(lowered, "bat", 1, true)
		or string.find(lowered, "club", 1, true)
		or string.find(lowered, "pipe", 1, true)
		or string.find(lowered, "crowbar", 1, true)
		or string.find(lowered, "hammer", 1, true)
		or string.find(lowered, "wrench", 1, true) then
		return "blunt"
	end
	if string.find(lowered, "glock", 1, true) then
		return "glock"
	end
	if string.find(lowered, "deserteagle", 1, true) or string.find(lowered, "desert eagle", 1, true) then
		return "deserteagle"
	end
	if string.find(lowered, "revolver", 1, true) then
		return "revolver"
	end
	if string.find(lowered, "m1911", 1, true) or string.find(lowered, "1911", 1, true) then
		return "m1911"
	end
	if string.find(lowered, "silenced", 1, true) and string.find(lowered, "pistol", 1, true) then
		return "silencedpistol"
	end
	if string.find(lowered, "uzi", 1, true) then
		return "uzi"
	end
	if string.find(lowered, "mp5", 1, true) then
		return "mp5"
	end
	if string.find(lowered, "tec-9", 1, true) or string.find(lowered, "tec9", 1, true) then
		return "tec9"
	end
	if string.find(lowered, "pistol", 1, true)
		or string.find(lowered, "handgun", 1, true)
		or string.find(lowered, "sidearm", 1, true) then
		return "pistol"
	end
	if string.find(lowered, "pump", 1, true) then
		return "pump"
	end
	if string.find(lowered, "tactical", 1, true) and not string.find(lowered, "tec", 1, true) then
		return "tactical"
	end
	if (string.find(lowered, "double", 1, true) and string.find(lowered, "barrel", 1, true)) or string.find(lowered, "doublebarrel", 1, true) then
		return "doublebarrel"
	end
	if string.find(lowered, "shotgun", 1, true) then
		return "tactical"
	end
	if string.find(lowered, "m4a1", 1, true) or string.find(lowered, "m4", 1, true) then
		return "m4a1"
	end
	if string.find(lowered, "ak47", 1, true) or string.find(lowered, "ak-47", 1, true) then
		return "ak47"
	end
	if string.find(lowered, "scar-l", 1, true) or string.find(lowered, "scarl", 1, true) or string.find(lowered, "scar", 1, true) then
		return "scarl"
	end
	if lowered == "ar"
		or string.find(lowered, "assault", 1, true)
		or string.find(lowered, "rifle", 1, true) then
		return "ar"
	end
	if string.find(lowered, "molotov", 1, true) or string.find(lowered, "cocktail", 1, true) then
		return "molotov"
	end
	if string.find(lowered, "brick", 1, true) then
		return "brick"
	end
	if string.find(lowered, "rpg", 1, true) or string.find(lowered, "launcher", 1, true) then
		return "rpg"
	end
	if string.find(lowered, "grenade", 1, true) then
		return "grenade"
	end
	if string.find(lowered, "sniper", 1, true) then
		return "sniper"
	end

	return nil
end

local function resolveToolItemId(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	local itemId = tool:GetAttribute("ItemId")
	if typeof(itemId) ~= "string" then
		itemId = tool:GetAttribute("InventoryItemId")
	end
	if typeof(itemId) ~= "string" then
		itemId = string.lower(tool.Name)
	end
	return itemId
end

local function getEquippedWeaponTool(player)
	local character = player.Character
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

local function isGunCategory(category)
	local profile = WEAPON_PROFILES[category]
	return profile ~= nil and typeof(profile.ammoItemId) == "string"
end

local function getMagazineCapacity(category)
	local profile = WEAPON_PROFILES[category]
	if not profile or typeof(profile.magazineSize) ~= "number" then
		return 1
	end
	return math.max(1, math.floor(profile.magazineSize))
end

local function getReloadSeconds(category)
	local profile = WEAPON_PROFILES[category]
	if not profile or typeof(profile.reloadTime) ~= "number" then
		return 1.5
	end
	return math.max(0.15, profile.reloadTime)
end

local function getToolMagazineState(tool, category)
	local capacity = getMagazineCapacity(category)
	if not tool or not tool:IsA("Tool") then
		return 0, capacity
	end

	tool:SetAttribute("MagCapacity", capacity)

	local ammoInMag = tool:GetAttribute("AmmoInMag")
	if typeof(ammoInMag) ~= "number" then
		ammoInMag = capacity
		tool:SetAttribute("AmmoInMag", ammoInMag)
	end

	ammoInMag = math.clamp(math.floor(ammoInMag), 0, capacity)
	tool:SetAttribute("AmmoInMag", ammoInMag)
	return ammoInMag, capacity
end

local function setToolAmmoInMag(tool, amount, category)
	if not tool or not tool:IsA("Tool") then
		return
	end
	local capacity = getMagazineCapacity(category)
	local clamped = math.clamp(math.floor(amount), 0, capacity)
	tool:SetAttribute("MagCapacity", capacity)
	tool:SetAttribute("AmmoInMag", clamped)
end

local function isToolReloading(tool)
	return tool and tool:GetAttribute("IsReloading") == true
end

local function setToolReloading(tool, value)
	if not tool or not tool:IsA("Tool") then
		return
	end
	tool:SetAttribute("IsReloading", value == true)
	if value ~= true then
		tool:SetAttribute("ReloadFinishAt", nil)
	end
end

local function beginToolReload(tool, finishAt)
	if not tool or not tool:IsA("Tool") then
		return
	end
	tool:SetAttribute("IsReloading", true)
	tool:SetAttribute("ReloadFinishAt", finishAt)
end

local function performReload(attacker, tool, category)
	if not isAliveAndActive(attacker) or not tool or not tool:IsA("Tool") then
		return
	end
	if not isGunCategory(category) then
		return
	end
	if isToolReloading(tool) then
		return
	end

	local profile = WEAPON_PROFILES[category]
	local ammoItemId = profile and profile.ammoItemId
	if typeof(ammoItemId) ~= "string" then
		return
	end

	local ammoInMag, capacity = getToolMagazineState(tool, category)
	if ammoInMag >= capacity then
		return
	end

	local reserveAmmo = InventoryService.GetCarriedCount(attacker, ammoItemId)
	if reserveAmmo <= 0 then
		emitFeedback({
			eventType = "weaponEmpty",
			category = category,
			attackerUserId = attacker.UserId,
		})
		return
	end

	local reloadSeconds = getReloadSeconds(category)
	local now = os.clock()
	local finishAt = now + reloadSeconds

	beginToolReload(tool, finishAt)
	lastAttackAt[attacker.UserId] = math.max(lastAttackAt[attacker.UserId] or 0, finishAt)

	emitFeedback({
		eventType = "reloadStart",
		category = category,
		attackerUserId = attacker.UserId,
		duration = reloadSeconds,
	})

	task.delay(reloadSeconds, function()
		if not tool or not tool.Parent then
			return
		end

		local currentTool = getEquippedWeaponTool(attacker)
		if currentTool ~= tool then
			setToolReloading(tool, false)
			return
		end

		if not isGunCategory(category) then
			setToolReloading(tool, false)
			return
		end

		local currentAmmo, maxAmmo = getToolMagazineState(tool, category)
		local needed = math.max(0, maxAmmo - currentAmmo)
		if needed <= 0 then
			setToolReloading(tool, false)
			return
		end

		local reserveNow = InventoryService.GetCarriedCount(attacker, ammoItemId)
		local toLoad = math.min(needed, reserveNow)
		if toLoad > 0 then
			local consumed = InventoryService.TryConsumeCarried(attacker, ammoItemId, toLoad)
			if consumed then
				setToolAmmoInMag(tool, currentAmmo + toLoad, category)
			end
		end

		setToolReloading(tool, false)

		emitFeedback({
			eventType = "reloadComplete",
			category = category,
			attackerUserId = attacker.UserId,
			ammoInMag = tool:GetAttribute("AmmoInMag"),
		})
	end)
end

local function scoreMuzzleName(rawName)
	if typeof(rawName) ~= "string" then
		return -1
	end

	local name = string.lower(rawName)
	local score = 0

	if name == "muzzleattachment" or name == "muzzle" then
		return 1000
	end
	if name == "barreltip" or name == "barreltipattachment" then
		return 980
	end
	if name == "firepoint" or name == "firepointattachment" then
		return 960
	end

	if string.find(name, "muzzle", 1, true) then
		score += 400
	end
	if string.find(name, "barrel", 1, true) then
		score += 300
	end
	if string.find(name, "tip", 1, true) then
		score += 150
	end
	if string.find(name, "fire", 1, true) or string.find(name, "shoot", 1, true) then
		score += 120
	end
	if string.find(name, "origin", 1, true) or string.find(name, "bullet", 1, true) then
		score += 100
	end

	if string.find(name, "grip", 1, true)
		or string.find(name, "root", 1, true)
		or string.find(name, "aim", 1, true)
		or string.find(name, "camera", 1, true) then
		score -= 450
	end

	return score
end

local function getBestMuzzleAttachmentPosition(container)
	if not container then
		return nil
	end

	local bestAttachment = nil
	local bestScore = -1

	for _, descendant in ipairs(container:GetDescendants()) do
		if descendant:IsA("Attachment") then
			local score = scoreMuzzleName(descendant.Name)
			if score > bestScore then
				bestScore = score
				bestAttachment = descendant
			end
		end
	end

	if bestAttachment and bestScore >= 100 then
		return bestAttachment.WorldPosition
	end

	return nil
end

local function getBestMuzzlePart(container)
	if not container then
		return nil
	end

	local bestPart = nil
	local bestScore = -1

	for _, descendant in ipairs(container:GetDescendants()) do
		if descendant:IsA("BasePart") then
			local score = scoreMuzzleName(descendant.Name)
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

local function getExplicitMuzzleOrigin(container)
	if not container then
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
	local bestPosition = nil

	for _, descendant in ipairs(container:GetDescendants()) do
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
				bestPosition = position
			end
		end
	end

	return bestPosition
end

local function getToolMuzzlePosition(tool, root)
	if tool then
		local explicitOrigin = getExplicitMuzzleOrigin(tool)
		if explicitOrigin then
			return explicitOrigin
		end

		local handle = tool:FindFirstChild("Handle")

		if handle and handle:IsA("BasePart") then
			local handleAttachmentOrigin = getBestMuzzleAttachmentPosition(handle)
			if handleAttachmentOrigin then
				return handleAttachmentOrigin
			end
		end

		local toolAttachmentOrigin = getBestMuzzleAttachmentPosition(tool)
		if toolAttachmentOrigin then
			return toolAttachmentOrigin
		end

		local muzzlePart = getBestMuzzlePart(tool)
		if muzzlePart then
			return muzzlePart.Position + (muzzlePart.CFrame.LookVector * ((muzzlePart.Size.Z * 0.5) + 0.15))
		end

		if handle and handle:IsA("BasePart") then
			return handle.Position + (handle.CFrame.LookVector * ((handle.Size.Z * 0.5) + 0.35))
		end

		for _, descendant in ipairs(tool:GetDescendants()) do
			if descendant:IsA("BasePart") then
				return descendant.Position + (descendant.CFrame.LookVector * ((descendant.Size.Z * 0.5) + 0.15))
			end
		end
	end
	return root.Position + (root.CFrame.LookVector * 2)
end

local function resolveAimTargetPoint(attackerCharacter, fallbackOrigin, aimOrigin, aimPosition, aimDirection, maxDistance)
	if typeof(aimOrigin) == "Vector3" and typeof(aimDirection) == "Vector3" and aimDirection.Magnitude > 0.001 then
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { attackerCharacter }

		local unitDirection = aimDirection.Unit
		local rayResult = Workspace:Raycast(aimOrigin, unitDirection * maxDistance, rayParams)
		if rayResult then
			return rayResult.Position
		end

		return aimOrigin + (unitDirection * maxDistance)
	end

	if typeof(aimPosition) == "Vector3" then
		return aimPosition
	end

	return fallbackOrigin
end

local function _performPistolShot(attacker, tool, itemId, aimPosition, aimDirection)
	local profile = WEAPON_PROFILES.pistol
	if not isAliveAndActive(attacker) then
		return
	end
	if isToolReloading(tool) then
		return
	end

	local now = os.clock()
	if now < (lastAttackAt[attacker.UserId] or 0) then
		return
	end

	local ammoInMag = getToolMagazineState(tool, "pistol")
	if ammoInMag <= 0 then
		emitFeedback({
			eventType = "weaponEmpty",
			category = "pistol",
			attackerUserId = attacker.UserId,
		})
		return
	end
	setToolAmmoInMag(tool, ammoInMag - 1, "pistol")

	if not consumeWeaponDurability(attacker, tool, itemId or "") then
		return
	end

	lastAttackAt[attacker.UserId] = now + profile.cooldown

	local attackerCharacter, _, attackerRoot = getCharacterParts(attacker)
	if not attackerCharacter or not attackerRoot then
		return
	end

	local origin = getToolMuzzlePosition(tool, attackerRoot)
	local shootDirection = attackerRoot.CFrame.LookVector
	local usedAimDirection = false
	if typeof(aimDirection) == "Vector3" and aimDirection.Magnitude > 0.001 then
		shootDirection = aimDirection.Unit
		usedAimDirection = true
	elseif typeof(aimPosition) == "Vector3" then
		local desired = aimPosition - origin
		if desired.Magnitude > 0.01 then
			shootDirection = desired.Unit
		end
	end

	local flatFacing = attackerRoot.CFrame.LookVector
	if not usedAimDirection and flatFacing:Dot(shootDirection) < -0.2 then
		shootDirection = flatFacing
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { attackerCharacter }

	local rayResult = Workspace:Raycast(origin, shootDirection * profile.range, rayParams)
	local endPosition = origin + (shootDirection * profile.range)
	if rayResult then
		endPosition = rayResult.Position
	end

	emitFeedback({
		eventType = "attack",
		category = "pistol",
		attackerUserId = attacker.UserId,
		origin = origin,
		direction = shootDirection,
		endPosition = endPosition,
	})

	if not rayResult then
		return
	end

	local hitInstance = rayResult.Instance
	local targetCharacter = hitInstance and hitInstance:FindFirstAncestorOfClass("Model")
	local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
	if not targetHumanoid then
		return
	end
	if targetCharacter == attackerCharacter then
		return
	end

	local dealtDamage, wasHeadshot = CombatService.ApplyDamage(attacker, targetHumanoid, profile.damage, hitInstance, "bullet")
	if dealtDamage <= 0 then
		return
	end

	local targetRoot = targetCharacter:FindFirstChild("HumanoidRootPart")
	if not targetRoot or not targetRoot:IsA("BasePart") then
		return
	end

	local knockDirection = (targetRoot.Position - attackerRoot.Position)
	if knockDirection.Magnitude > 0.001 then
		knockDirection = knockDirection.Unit
	else
		knockDirection = shootDirection
	end
	local knockScale = wasHeadshot and 1.15 or 1
	targetRoot.AssemblyLinearVelocity += Vector3.new(knockDirection.X, 0, knockDirection.Z) * ((profile.knockback or 0) * knockScale)
	targetRoot.AssemblyLinearVelocity += Vector3.new(0, (profile.knockUp or 0) * knockScale, 0)
end

local function performShotgunShot(attacker, tool, itemId, aimOrigin, aimPosition, aimDirection)
	local weaponType = inferWeaponCategoryFromTool(tool)
	if not weaponType or not WEAPON_PROFILES[weaponType] then
		return
	end
	local profile = WEAPON_PROFILES[weaponType]
	if not isAliveAndActive(attacker) then
		return
	end
	if isToolReloading(tool) then
		return
	end

	local now = os.clock()
	if now < (lastAttackAt[attacker.UserId] or 0) then
		return
	end

	local ammoInMag = getToolMagazineState(tool, weaponType)
	if ammoInMag <= 0 then
		emitFeedback({
			eventType = "weaponEmpty",
			category = "shotgun",
			attackerUserId = attacker.UserId,
		})
		return
	end
	setToolAmmoInMag(tool, ammoInMag - 1, weaponType)

	if not consumeWeaponDurability(attacker, tool, itemId or "") then
		return
	end

	lastAttackAt[attacker.UserId] = now + profile.cooldown

	local attackerCharacter, _, attackerRoot = getCharacterParts(attacker)
	if not attackerCharacter or not attackerRoot then
		return
	end

	local origin = getToolMuzzlePosition(tool, attackerRoot)
	local aimTarget = resolveAimTargetPoint(attackerCharacter, origin + (attackerRoot.CFrame.LookVector * profile.range), aimOrigin, aimPosition, aimDirection, profile.range)
	local baseDirection = attackerRoot.CFrame.LookVector
	local desired = aimTarget - origin
	if desired.Magnitude > 0.01 then
		baseDirection = desired.Unit
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { attackerCharacter }

	local spreadAngle = profile.spread or 0.14
	local pellets = profile.pellets or 8
	local aimBasis = CFrame.lookAt(Vector3.zero, baseDirection)
	local rightVec = aimBasis.RightVector
	local upVec = aimBasis.UpVector

	local hitDamageByChar = {}
	local hitPartByChar = {}

	emitFeedback({
		eventType = "attack",
		category = "shotgun",
		attackerUserId = attacker.UserId,
		origin = origin,
		direction = baseDirection,
		pellets = pellets,
		spread = spreadAngle,
	})

	for _ = 1, pellets do
		local offsetX = (math.random() * 2 - 1) * spreadAngle
		local offsetY = (math.random() * 2 - 1) * spreadAngle
		local shootDirection = (baseDirection + rightVec * offsetX + upVec * offsetY)
		if shootDirection.Magnitude > 0.001 then
			shootDirection = shootDirection.Unit
		end

		local rayResult = Workspace:Raycast(origin, shootDirection * profile.range, rayParams)
		if rayResult then
			local hitInstance = rayResult.Instance
			local targetCharacter = hitInstance and hitInstance:FindFirstAncestorOfClass("Model")
			local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
			if targetHumanoid and targetCharacter ~= attackerCharacter then
				if not hitDamageByChar[targetCharacter] then
					hitDamageByChar[targetCharacter] = { humanoid = targetHumanoid, pellets = 0, hitPart = hitInstance }
					hitPartByChar[targetCharacter] = hitInstance
				end
				hitDamageByChar[targetCharacter].pellets += 1
			end
		end
	end

	for targetCharacter, data in pairs(hitDamageByChar) do
		local targetPlayer = Players:GetPlayerFromCharacter(targetCharacter)
		if targetPlayer and not isAliveAndActive(targetPlayer) then
			continue
		end

		local totalDamage = profile.damage * data.pellets
		local dealtDamage, wasHeadshot = CombatService.ApplyDamage(attacker, data.humanoid, totalDamage, data.hitPart, "bullet")
		if dealtDamage <= 0 then
			continue
		end

		local targetRoot = targetCharacter:FindFirstChild("HumanoidRootPart")
		if targetRoot and targetRoot:IsA("BasePart") then
			local knockDir = (targetRoot.Position - attackerRoot.Position)
			if knockDir.Magnitude > 0.001 then
				knockDir = knockDir.Unit
			else
				knockDir = baseDirection
			end
			local knockScale = wasHeadshot and 1.15 or 1
			targetRoot.AssemblyLinearVelocity += Vector3.new(knockDir.X, 0, knockDir.Z) * ((profile.knockback or 0) * knockScale)
			targetRoot.AssemblyLinearVelocity += Vector3.new(0, (profile.knockUp or 0) * knockScale, 0)
		end
	end
end

local function performHitscanShot(attacker, tool, itemId, aimOrigin, aimPosition, aimDirection, category)
	local profile = WEAPON_PROFILES[category]
	if not profile or not isAliveAndActive(attacker) then
		return
	end
	if isToolReloading(tool) then
		return
	end

	local now = os.clock()
	if now < (lastAttackAt[attacker.UserId] or 0) then
		return
	end

	local ammoInMag = getToolMagazineState(tool, category)
	if ammoInMag <= 0 then
		emitFeedback({
			eventType = "weaponEmpty",
			category = category,
			attackerUserId = attacker.UserId,
		})
		return
	end
	setToolAmmoInMag(tool, ammoInMag - 1, category)

	if not consumeWeaponDurability(attacker, tool, itemId or "") then
		return
	end

	lastAttackAt[attacker.UserId] = now + profile.cooldown

	local attackerCharacter, _, attackerRoot = getCharacterParts(attacker)
	if not attackerCharacter or not attackerRoot then
		return
	end

	local origin = getToolMuzzlePosition(tool, attackerRoot)
	local aimTarget = resolveAimTargetPoint(attackerCharacter, origin + (attackerRoot.CFrame.LookVector * profile.range), aimOrigin, aimPosition, aimDirection, profile.range)
	local shootDirection = attackerRoot.CFrame.LookVector
	local desired = aimTarget - origin
	if desired.Magnitude > 0.01 then
		shootDirection = desired.Unit
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { attackerCharacter }

	local rayResult = Workspace:Raycast(origin, shootDirection * profile.range, rayParams)
	local endPosition = origin + (shootDirection * profile.range)
	if rayResult then
		endPosition = rayResult.Position
	end

	emitFeedback({
		eventType = "attack",
		category = category,
		attackerUserId = attacker.UserId,
		origin = origin,
		direction = shootDirection,
		endPosition = endPosition,
	})

	if not rayResult then
		return
	end

	local hitInstance = rayResult.Instance
	local targetCharacter = hitInstance and hitInstance:FindFirstAncestorOfClass("Model")
	local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
	if not targetHumanoid or targetCharacter == attackerCharacter then
		if targetCharacter ~= attackerCharacter then
			emitFeedback({
				eventType = "hit",
				category = category,
				attackerUserId = attacker.UserId,
				hitPosition = endPosition,
				isHeadshot = false,
			})
		end
		return
	end

	local dealtDamage, wasHeadshot = CombatService.ApplyDamage(attacker, targetHumanoid, profile.damage, hitInstance, "bullet")
	if dealtDamage <= 0 then
		return
	end

	local targetRoot = targetCharacter:FindFirstChild("HumanoidRootPart")
	if targetRoot and targetRoot:IsA("BasePart") then
		local knockDir = (targetRoot.Position - attackerRoot.Position)
		if knockDir.Magnitude > 0.001 then
			knockDir = knockDir.Unit
		else
			knockDir = shootDirection
		end
		local knockScale = wasHeadshot and 1.15 or 1
		targetRoot.AssemblyLinearVelocity += Vector3.new(knockDir.X, 0, knockDir.Z) * ((profile.knockback or 0) * knockScale)
		targetRoot.AssemblyLinearVelocity += Vector3.new(0, (profile.knockUp or 0) * knockScale, 0)
	end
end

local function performARShot(attacker, tool, itemId, aimOrigin, aimPosition, aimDirection, category)
	performHitscanShot(attacker, tool, itemId, aimOrigin, aimPosition, aimDirection, category)
end

local function performSniperShot(attacker, tool, itemId, aimOrigin, aimPosition, aimDirection)
	performHitscanShot(attacker, tool, itemId, aimOrigin, aimPosition, aimDirection, "sniper")
end

local function performGrenadeThrow(attacker, tool, itemId, aimPosition, explosiveCategory)
	local category = explosiveCategory or "grenade"
	local profile = WEAPON_PROFILES[category]
	if not profile or not isAliveAndActive(attacker) then
		return
	end

	local now = os.clock()
	if now < (lastAttackAt[attacker.UserId] or 0) then
		return
	end

	local consumeItemId = category
	if category == "rpg" then
		consumeItemId = "explosiveammo"
	end

	if not InventoryService.TryConsumeCarried(attacker, consumeItemId, 1) then
		emitFeedback({
			eventType = "weaponEmpty",
			category = category,
			attackerUserId = attacker.UserId,
		})
		return
	end

	lastAttackAt[attacker.UserId] = now + profile.cooldown

	local attackerCharacter, _, attackerRoot = getCharacterParts(attacker)
	if not attackerCharacter or not attackerRoot then
		return
	end

	local origin = getToolMuzzlePosition(tool, attackerRoot)
	local throwDirection = attackerRoot.CFrame.LookVector
	if typeof(aimPosition) == "Vector3" then
		local desired = aimPosition - origin
		if desired.Magnitude > 0.05 then
			throwDirection = desired.Unit
		end
	end
	if attackerRoot.CFrame.LookVector:Dot(throwDirection) < -0.25 then
		throwDirection = attackerRoot.CFrame.LookVector
	end

	emitFeedback({
		eventType = "attack",
		category = category,
		attackerUserId = attacker.UserId,
		origin = origin,
		direction = throwDirection,
	})

	local grenadePart = Instance.new("Part")
	grenadePart.Name = "ThrownGrenade"
	if category == "brick" then
		grenadePart.Shape = Enum.PartType.Block
		grenadePart.Size = Vector3.new(0.85, 0.4, 0.45)
		grenadePart.Material = Enum.Material.SmoothPlastic
		grenadePart.Color = Color3.fromRGB(160, 90, 60)
	else
		grenadePart.Shape = Enum.PartType.Ball
		grenadePart.Size = Vector3.new(0.9, 0.9, 0.9)
		grenadePart.Material = Enum.Material.Metal
		grenadePart.Color = Color3.fromRGB(76, 118, 74)
	end
	grenadePart.Position = origin
	grenadePart.CanCollide = true
	grenadePart.CanTouch = true
	grenadePart.CanQuery = true
	grenadePart.TopSurface = Enum.SurfaceType.Smooth
	grenadePart.BottomSurface = Enum.SurfaceType.Smooth
	grenadePart.Parent = Workspace
	grenadePart:SetNetworkOwner(nil)

	grenadePart.AssemblyLinearVelocity = (throwDirection * profile.throwSpeed) + Vector3.new(0, 38, 0)
	grenadePart.AssemblyAngularVelocity = Vector3.new(
		(math.random() * 8) - 4,
		(math.random() * 8) - 4,
		(math.random() * 8) - 4
	)

	-- Brick uses touch-based impact damage instead of a fuse timer
	if category == "brick" then
		Debris:AddItem(grenadePart, 6)
		local hitOnce = false
		grenadePart.Touched:Connect(function(otherPart)
			if hitOnce then return end
			if not otherPart or not otherPart.Parent then return end
			if not grenadePart or not grenadePart.Parent then return end
			if otherPart:IsDescendantOf(attackerCharacter) then return end

			hitOnce = true
			local hitPos = grenadePart.Position
			grenadePart:Destroy()

			local targetHumanoid = otherPart.Parent:FindFirstChildOfClass("Humanoid")
			if targetHumanoid and targetHumanoid.Health > 0 then
				local targetRoot = otherPart.Parent:FindFirstChild("HumanoidRootPart") or otherPart
				CombatService.ApplyDamage(attacker, targetHumanoid, profile.maxDamage, targetRoot, "brick")
			end
			emitFeedback({
				eventType = "hit",
				category = "brick",
				attackerUserId = attacker.UserId,
				hitPosition = hitPos,
				isHeadshot = false,
			})
		end)
		return
	end

	-- RPG detonates on contact after a brief arming period
	if category == "rpg" then
		Debris:AddItem(grenadePart, 10)
		local armed = false
		task.delay(0.25, function()
			armed = true
		end)
		local hitOnce = false
		grenadePart.Touched:Connect(function(otherPart)
			if hitOnce then return end
			if not armed then return end
			if not otherPart or not otherPart.Parent then return end
			if not grenadePart or not grenadePart.Parent then return end
			if otherPart:IsDescendantOf(attackerCharacter) then return end

			hitOnce = true
			local explosionPos = grenadePart.Position
			grenadePart:Destroy()

			emitFeedback({
				eventType = "explosion",
				category = "rpg",
				attackerUserId = attacker.UserId,
				position = explosionPos,
				radius = profile.radius,
			})

			for _, targetPlayer in ipairs(Players:GetPlayers()) do
				if isAliveAndActive(targetPlayer) then
					local targetCharacter, targetHumanoid, targetRoot = getCharacterParts(targetPlayer)
					if targetCharacter and targetHumanoid and targetRoot then
						local offset = targetRoot.Position - explosionPos
						local distance = offset.Magnitude
						if distance <= profile.radius then
							local falloff = 1 - math.clamp(distance / profile.radius, 0, 1)
							local maxDmg = (targetPlayer == attacker) and (profile.splashDamage or profile.maxDamage) or profile.maxDamage
							local damage = math.max(1, math.floor(maxDmg * falloff))
							local dealtDamage = CombatService.ApplyDamage(attacker, targetHumanoid, damage, targetRoot, "explosion")
							if dealtDamage and dealtDamage > 0 then
								local pushDir = offset.Magnitude > 0.001 and offset.Unit or Vector3.new(0, 1, 0)
								targetRoot.AssemblyLinearVelocity += Vector3.new(pushDir.X, 0, pushDir.Z) * (70 * falloff)
								targetRoot.AssemblyLinearVelocity += Vector3.new(0, 35 * falloff, 0)
							end
						end
					end
				end
			end
		end)
		return
	end

	Debris:AddItem(grenadePart, profile.fuseSeconds + 3)

	task.delay(profile.fuseSeconds, function()
		if not grenadePart or not grenadePart.Parent then
			return
		end

		local explosionPos = grenadePart.Position
		grenadePart:Destroy()

		emitFeedback({
			eventType = "explosion",
			category = category,
			attackerUserId = attacker.UserId,
			position = explosionPos,
			radius = profile.radius,
		})

		for _, targetPlayer in ipairs(Players:GetPlayers()) do
			if targetPlayer ~= attacker and isAliveAndActive(targetPlayer) then
				local targetCharacter, targetHumanoid, targetRoot = getCharacterParts(targetPlayer)
				if targetCharacter and targetHumanoid and targetRoot then
					local offset = targetRoot.Position - explosionPos
					local distance = offset.Magnitude
					if distance <= profile.radius then
						local falloff = 1 - math.clamp(distance / profile.radius, 0, 1)
						local damage = math.max(1, math.floor(profile.maxDamage * falloff))
						local dealtDamage = CombatService.ApplyDamage(attacker, targetHumanoid, damage, targetRoot, "explosion")
						if dealtDamage and dealtDamage > 0 then
							local pushDir = offset.Magnitude > 0.001 and offset.Unit or Vector3.new(0, 1, 0)
							targetRoot.AssemblyLinearVelocity += Vector3.new(pushDir.X, 0, pushDir.Z) * (58 * falloff)
							targetRoot.AssemblyLinearVelocity += Vector3.new(0, 30 * falloff, 0)
						end
					end
				end
			end
		end
	end)
end

local function getToolDurabilityState(tool, itemId)
	if not tool or not InventoryConfig.isWeaponItem(itemId) then
		return nil
	end

	local maxDurability = tool:GetAttribute("MaxDurability")
	if typeof(maxDurability) ~= "number" or maxDurability <= 0 then
		maxDurability = InventoryConfig.getWeaponMaxDurability(itemId)
	end
	maxDurability = math.max(1, math.floor(maxDurability))

	local durability = tool:GetAttribute("Durability")
	if typeof(durability) ~= "number" then
		durability = maxDurability
	end
	durability = math.clamp(math.floor(durability), 0, maxDurability)

	return durability, maxDurability
end

local function applyToolDurability(tool, itemId, durability, maxDurability)
	if not tool or not InventoryConfig.isWeaponItem(itemId) then
		return
	end

	local maxDur = math.max(1, math.floor(maxDurability))
	local currentDur = math.clamp(math.floor(durability), 0, maxDur)
	tool:SetAttribute("MaxDurability", maxDur)
	tool:SetAttribute("Durability", currentDur)
	tool:SetAttribute("BaseValue", InventoryConfig.getWeaponBaseValue(itemId))
	tool:SetAttribute("CurrentValue", InventoryConfig.getWeaponValueForDurability(itemId, currentDur, maxDur))
	tool:SetAttribute("Broken", currentDur <= 0)
end

consumeWeaponDurability = function(player, tool, itemId)
	if not tool then
		return true
	end

	local durability, maxDurability = getToolDurabilityState(tool, itemId)
	if not durability then
		return true
	end

	if durability <= 0 then
		emitFeedback({
			eventType = "weaponBroken",
			attackerUserId = player.UserId,
			category = inferWeaponCategoryFromTool(tool),
		})
		return false
	end

	local nextDurability = math.max(0, durability - 1)
	applyToolDurability(tool, itemId, nextDurability, maxDurability)
	if nextDurability <= 0 then
		emitFeedback({
			eventType = "weaponBroken",
			attackerUserId = player.UserId,
			category = inferWeaponCategoryFromTool(tool),
		})
	end

	return true
end

local function canHitCandidate(attackerCharacter, attackerRoot, targetPlayer, profile)
	if not isAliveAndActive(targetPlayer) then
		return false, math.huge, nil
	end

	local targetCharacter, _, targetRoot = getCharacterParts(targetPlayer)
	if not targetCharacter or not targetRoot then
		return false, math.huge, nil
	end

	local offset = targetRoot.Position - attackerRoot.Position
	local distance = offset.Magnitude
	if distance <= 0 or distance > profile.range then
		return false, math.huge, nil
	end

	local direction = offset.Unit
	local facingDot = attackerRoot.CFrame.LookVector:Dot(direction)
	if facingDot < profile.coneDot then
		return false, math.huge, nil
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { attackerCharacter }

	local result = Workspace:Raycast(attackerRoot.Position, direction * distance, rayParams)
	if result and not result.Instance:IsDescendantOf(targetCharacter) then
		return false, math.huge, nil
	end

	local hitPart = result and result.Instance or targetRoot

	-- Try a separate raycast toward the target's head to enable melee headshots.
	-- The root-to-root ray almost never hits the Head part, so without this
	-- check headshots are impossible in melee.
	local targetHead = targetCharacter:FindFirstChild("Head")
	if targetHead and targetHead:IsA("BasePart") then
		local headOffset = targetHead.Position - attackerRoot.Position
		if headOffset.Magnitude <= (profile.range * 1.2) then
			local headResult = Workspace:Raycast(attackerRoot.Position, headOffset, rayParams)
			if headResult and headResult.Instance == targetHead then
				hitPart = targetHead
			end
		end
	end

	return true, distance, hitPart
end

local function hitAnyObject(attackerCharacter, attackerRoot, profile)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { attackerCharacter }
	local result = Workspace:Raycast(attackerRoot.Position, attackerRoot.CFrame.LookVector * profile.range, rayParams)
	return result ~= nil
end

local function findTargetPlayer(attacker, profile)
	local attackerCharacter, _, attackerRoot = getCharacterParts(attacker)
	if not attackerCharacter or not attackerRoot then
		return nil
	end

	local bestTarget = nil
	local bestDistance = math.huge
	local bestHitPart = nil
	for _, candidate in ipairs(Players:GetPlayers()) do
		if candidate ~= attacker then
			local ok, distance, hitPart = canHitCandidate(attackerCharacter, attackerRoot, candidate, profile)
			if ok and distance < bestDistance then
				bestTarget = candidate
				bestDistance = distance
				bestHitPart = hitPart
			end
		end
	end

	return bestTarget, bestHitPart
end

function CombatService.ApplyDamage(attacker, targetHumanoid, baseDamage, hitPart, damageClass)
	if not targetHumanoid or not targetHumanoid:IsA("Humanoid") then
		return 0, false
	end
	if targetHumanoid.Health <= 0 then
		return 0, false
	end

	local targetCharacter = targetHumanoid.Parent
	local targetPlayer = targetCharacter and Players:GetPlayerFromCharacter(targetCharacter)
	-- Safe Mode boost: invulnerable + cannot damage others.
	if (attacker and attacker:IsA("Player") and attacker:GetAttribute("SafeMode") == true)
		or (targetPlayer and targetPlayer:GetAttribute("SafeMode") == true) then
		return 0, false
	end
	if targetPlayer and not isAliveAndActive(targetPlayer) then
		stopBlocking(targetPlayer)
		return 0, false
	end
	if targetPlayer and damageClass == "fist" and consumeBlockHit(targetPlayer) then
		emitFeedback({
			eventType = "block",
			attackerUserId = attacker and attacker.UserId or 0,
			targetUserId = targetPlayer.UserId,
			hitPosition = hitPart and hitPart.Position or targetCharacter:GetPivot().Position,
		})
		return 0, false
	end

	local finalDamage, isHeadshot = calculateDamage(baseDamage, damageClass, hitPart)
	local damageAfterShield = finalDamage
	local absorbedByShield = 0
	if targetPlayer then
		damageAfterShield, absorbedByShield = ShieldService.AbsorbDamage(targetPlayer, finalDamage)
	end

	if damageAfterShield > 0 then
		targetHumanoid:TakeDamage(damageAfterShield)
	end

	if targetPlayer then
		emitFeedback({
			eventType = "hit",
			category = damageClass == "bullet" and "bullet" or "weapon",
			attackerUserId = attacker and attacker.UserId or 0,
			targetUserId = targetPlayer.UserId,
			hitPosition = hitPart and hitPart.Position or targetCharacter:GetPivot().Position,
			damage = damageAfterShield,
			absorbedByShield = absorbedByShield,
			isHeadshot = isHeadshot,
		})
	end

	return damageAfterShield, isHeadshot
end

local function performAttack(attacker, category, tool, itemId)
	if not WEAPON_PROFILES[category] then
		return
	end
	if not isAliveAndActive(attacker) then
		return
	end

	local now = os.clock()
	local profile = WEAPON_PROFILES[category]
	if now < (lastAttackAt[attacker.UserId] or 0) then
		return
	end
	lastAttackAt[attacker.UserId] = now + profile.cooldown

	local attackerCharacter, _, attackerRoot = getCharacterParts(attacker)
	if not attackerCharacter or not attackerRoot then
		return
	end

	local attackDirection = attackerRoot.CFrame.LookVector
	if profile.lunge and profile.lunge > 0 then
		attackerRoot.AssemblyLinearVelocity += Vector3.new(attackDirection.X, 0, attackDirection.Z) * profile.lunge
	end

	emitFeedback({
		eventType = "attack",
		category = category,
		attackerUserId = attacker.UserId,
		origin = attackerRoot.Position,
		direction = attackDirection,
	})

	local targetPlayer, hitPart = findTargetPlayer(attacker, profile)
	if not targetPlayer then
		-- Still consume durability if the swing hit any world object
		if category ~= "fist" and hitAnyObject(attackerCharacter, attackerRoot, profile) then
			consumeWeaponDurability(attacker, tool, itemId or "")
		end
		return
	end

	local pairKey = string.format("%d:%d", attacker.UserId, targetPlayer.UserId)
	if now < (lastHitAt[pairKey] or 0) then
		return
	end
	lastHitAt[pairKey] = now + TARGET_HIT_COOLDOWN

	if category ~= "fist" then
		if not consumeWeaponDurability(attacker, tool, itemId or "") then
			return
		end
	end

	local _, targetHumanoid, targetRoot = getCharacterParts(targetPlayer)
	if not targetHumanoid or not targetRoot then
		return
	end

	local damageClass = category == "fist" and "fist" or "weapon"
	local dealtDamage, wasHeadshot = CombatService.ApplyDamage(attacker, targetHumanoid, profile.damage, hitPart, damageClass)
	if dealtDamage <= 0 then
		return
	end

	local knockDirection = targetRoot.Position - attackerRoot.Position
	if knockDirection.Magnitude > 0.001 then
		knockDirection = knockDirection.Unit
	else
		knockDirection = attackDirection
	end
	local knockbackScale = wasHeadshot and 1.2 or 1
	targetRoot.AssemblyLinearVelocity += Vector3.new(knockDirection.X, 0, knockDirection.Z) * ((profile.knockback or 0) * knockbackScale)
	targetRoot.AssemblyLinearVelocity += Vector3.new(0, (profile.knockUp or 0) * knockbackScale, 0)
end

local RANGED_GUN_CATEGORIES = {
	pistol = true, glock = true, deserteagle = true, revolver = true, m1911 = true, silencedpistol = true,
	uzi = true, mp5 = true, tec9 = true,
	pump = true, tactical = true, doublebarrel = true,
	m4a1 = true, ak47 = true, scarl = true, ar = true,
	sniper = true,
}

local function hasClearMuzzleAttachment(tool)
	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("Attachment") and scoreMuzzleName(descendant.Name) >= 100 then
			return true
		end
	end
	return false
end

local function ensureMuzzleAttachment(tool)
	local category = inferWeaponCategoryFromTool(tool)
	if not category or not RANGED_GUN_CATEGORIES[category] then
		return
	end

	if hasClearMuzzleAttachment(tool) then
		return
	end

	local handle = tool:FindFirstChild("Handle")
	if not handle or not handle:IsA("BasePart") then
		return
	end

	-- Place at the barrel tip: the front face of Handle along its LookVector (-Z in local space)
	local attachment = Instance.new("Attachment")
	attachment.Name = "MuzzleAttachment"
	attachment.CFrame = CFrame.new(0, 0, -(handle.Size.Z * 0.5 + 0.35))
	attachment.Parent = handle
end

local function bindTool(player, tool)
	if not tool or not tool:IsA("Tool") then
		return
	end

	ensureMuzzleAttachment(tool)
	local category = inferWeaponCategoryFromTool(tool)
	if category and isGunCategory(category) then
		getToolMagazineState(tool, category)
		setToolReloading(tool, false)
	end

	local playerConnections = toolConnections[player.UserId]
	if not playerConnections then
		playerConnections = {}
		toolConnections[player.UserId] = playerConnections
	end
	if playerConnections[tool] then
		return
	end

	playerConnections[tool] = tool.Activated:Connect(function()
		local category = inferWeaponCategoryFromTool(tool)
		if not category then
			return
		end
		if isGunCategory(category) then
			return
		end
		if category == "grenade" or category == "molotov" or category == "brick" or category == "rpg" then
			return
		end
		local itemId = resolveToolItemId(tool)
		performAttack(player, category, tool, itemId)
	end)

	tool.Destroying:Connect(function()
		local conn = playerConnections[tool]
		if conn then
			conn:Disconnect()
			playerConnections[tool] = nil
		end
	end)
end

local function bindCharacter(player, character)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			bindTool(player, child)
		end
	end

	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			bindTool(player, child)
		end
	end)
end

local function clearPlayer(player)
	local playerConnections = toolConnections[player.UserId]
	if playerConnections then
		for tool, conn in pairs(playerConnections) do
			if conn then
				conn:Disconnect()
			end
			playerConnections[tool] = nil
		end
		toolConnections[player.UserId] = nil
	end
	lastAttackAt[player.UserId] = nil
	blockStateByUserId[player.UserId] = nil
end

local function isPistolCategory(category)
	return category == "pistol"
		or category == "glock"
		or category == "deserteagle"
		or category == "revolver"
		or category == "m1911"
		or category == "silencedpistol"
end

local function isExplosiveCategory(category)
	return category == "grenade"
		or category == "molotov"
		or category == "brick"
		or category == "rpg"
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end
	if payload.action == "Punch" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local _, _, root = getCharacterParts(player)
		if not root then
			return
		end
		if player.Character and player.Character:FindFirstChildOfClass("Tool") then
			return
		end

		performAttack(player, "fist", nil, nil)
		return
	end

	if payload.action == "ShootPistol" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local tool = getEquippedWeaponTool(player)
		if not tool then
			return
		end
		local category = inferWeaponCategoryFromTool(tool)
		if not isPistolCategory(category) then
			return
		end
		performHitscanShot(player, tool, resolveToolItemId(tool), payload.aimOrigin, payload.aimPosition, payload.aimDirection, category)
		return
	end

	if payload.action == "ShootShotgun" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local tool = getEquippedWeaponTool(player)
		if not tool then
			return
		end
		local weaponType = inferWeaponCategoryFromTool(tool)
		if weaponType ~= "pump" and weaponType ~= "tactical" and weaponType ~= "doublebarrel" then
			return
		end
		performShotgunShot(player, tool, resolveToolItemId(tool), payload.aimOrigin, payload.aimPosition, payload.aimDirection)
		return
	end

	if payload.action == "ShootAR" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local tool = getEquippedWeaponTool(player)
		if not tool then
			return
		end
		local category = inferWeaponCategoryFromTool(tool)
		if category ~= "ar" and category ~= "m4a1" and category ~= "ak47" and category ~= "scarl" and category ~= "uzi" and category ~= "mp5" and category ~= "tec9" then
			return
		end
		performARShot(player, tool, resolveToolItemId(tool), payload.aimOrigin, payload.aimPosition, payload.aimDirection, category)
		return
	end

	if payload.action == "ShootSniper" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local tool = getEquippedWeaponTool(player)
		if not tool then
			return
		end
		if inferWeaponCategoryFromTool(tool) ~= "sniper" then
			return
		end
		performSniperShot(player, tool, resolveToolItemId(tool), payload.aimOrigin, payload.aimPosition, payload.aimDirection)
		return
	end

	if payload.action == "ReloadWeapon" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local tool = getEquippedWeaponTool(player)
		if not tool then
			return
		end
		local category = inferWeaponCategoryFromTool(tool)
		if not category or not isGunCategory(category) then
			return
		end
		performReload(player, tool, category)
		return
	end

	if payload.action == "ThrowGrenade" then
		if player:GetAttribute("IsBlocking") == true then
			return
		end
		local tool = getEquippedWeaponTool(player)
		if not tool then
			return
		end
		local category = inferWeaponCategoryFromTool(tool)
		if not isExplosiveCategory(category) then
			return
		end
		performGrenadeThrow(player, tool, resolveToolItemId(tool), payload.aimPosition, category)
		return
	end

	if payload.action == "BlockStart" then
		setBlocking(player, true)
		return
	end

	if payload.action == "BlockStop" then
		setBlocking(player, false)
		return
	end
end

local function createRemotes()
	local folder = ReplicatedStorage:FindFirstChild(CombatRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = CombatRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local actionRemote = folder:FindFirstChild(CombatRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = CombatRemotes.Action
		actionRemote.Parent = folder
	end

	local feedbackRemote = folder:FindFirstChild(CombatRemotes.Feedback)
	if feedbackRemote and not feedbackRemote:IsA("RemoteEvent") then
		feedbackRemote:Destroy()
		feedbackRemote = nil
	end
	if not feedbackRemote then
		feedbackRemote = Instance.new("RemoteEvent")
		feedbackRemote.Name = CombatRemotes.Feedback
		feedbackRemote.Parent = folder
	end

	remotes.action = actionRemote
	remotes.feedback = feedbackRemote
	remotes.action.OnServerEvent:Connect(handleAction)
end

function CombatService.Init()
	createRemotes()

	Players.PlayerAdded:Connect(function(player)
		local state = getBlockState(player)
		syncBlockAttributes(player, state)
		player.CharacterAdded:Connect(function(character)
			local charState = getBlockState(player)
			charState.isBlocking = false
			if os.clock() >= charState.cooldownUntil and charState.hitsRemaining <= 0 then
				charState.hitsRemaining = BLOCK_MAX_HITS
			end
			syncBlockAttributes(player, charState)
			bindCharacter(player, character)
		end)
		if player.Character then
			bindCharacter(player, player.Character)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		clearPlayer(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		local state = getBlockState(player)
		syncBlockAttributes(player, state)
		player.CharacterAdded:Connect(function(character)
			local charState = getBlockState(player)
			charState.isBlocking = false
			if os.clock() >= charState.cooldownUntil and charState.hitsRemaining <= 0 then
				charState.hitsRemaining = BLOCK_MAX_HITS
			end
			syncBlockAttributes(player, charState)
			bindCharacter(player, character)
		end)
		if player.Character then
			bindCharacter(player, player.Character)
		end
	end
end

return CombatService
