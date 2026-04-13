-- Pistol Gun Script with Ammo Management
-- Place this in a Tool named "Pistol" with the standard gun setup

local Tool = script:FindFirstAncestorOfClass("Tool")
if not Tool then
	return
end

local Handle = Tool:FindFirstChild("Handle")
if not Handle then
	warn("[PistolGun] Missing Handle in tool " .. Tool:GetFullName())
	return
end

-- Prevent the Roblox default Animate script from playing the "ToolLunge" (punch) animation
-- on click. The pistol handles all input via Mouse.Button1Down directly.
Tool.ManualActivationOnly = true

local Player = game.Players.LocalPlayer
local Mouse = Player:GetMouse()
local Camera = Workspace.CurrentCamera
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Character = Player.Character or Player.CharacterAdded:Wait()
local Humanoid = Character:WaitForChild("Humanoid")
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local VisualizeBullet = script.Parent:WaitForChild("VisualizeBullet")
local Module = require(Tool:WaitForChild("Setting"))
local WEAPON_ITEM_ID = (Tool:GetAttribute("ItemId") or Tool:GetAttribute("InventoryItemId") or "pistol")
local function hasAmmoRemotes(container)
	return container
		and container:FindFirstChild("UseAmmo")
		and container:FindFirstChild("ChangeAmmoAndClip")
end

local function resolveRemoteContainer()
	local preferred = {
		Tool:FindFirstChild("GunScript_Server"),
		Tool:FindFirstChild("PistolGunServer"),
	}

	for _, candidate in ipairs(preferred) do
		if candidate and candidate:IsA("Script") and hasAmmoRemotes(candidate) then
			return candidate
		end
	end

	for _, child in ipairs(Tool:GetChildren()) do
		if child:IsA("Script") and hasAmmoRemotes(child) then
			return child
		end
	end

	return nil
end

local GunScript_Server = resolveRemoteContainer()
local function resolveInflictTarget()
	if GunScript_Server and GunScript_Server:FindFirstChild("InflictTarget") then
		return GunScript_Server:FindFirstChild("InflictTarget")
	end
	if Tool:FindFirstChild("GunScript_Server") and Tool.GunScript_Server:FindFirstChild("InflictTarget") then
		return Tool.GunScript_Server.InflictTarget
	end
	for _, child in ipairs(Tool:GetChildren()) do
		if child:IsA("Script") and child:FindFirstChild("InflictTarget") then
			return child:FindFirstChild("InflictTarget")
		end
	end
	return nil
end

local function resolveAmmoRemotes()
	if GunScript_Server then
		local useAmmo = GunScript_Server:FindFirstChild("UseAmmo")
		local changeAmmo = GunScript_Server:FindFirstChild("ChangeAmmoAndClip")
		local getAmmoState = GunScript_Server:FindFirstChild("GetAmmoState")
		local getWeaponDurability = GunScript_Server:FindFirstChild("GetWeaponDurability")
		local consumeWeaponDurability = GunScript_Server:FindFirstChild("ConsumeWeaponDurability")
		if useAmmo and changeAmmo then
			return useAmmo, changeAmmo, getAmmoState, getWeaponDurability, consumeWeaponDurability
		end
	end

	local folder = ReplicatedStorage:FindFirstChild("PistolAmmoRemotes")
	if folder then
		local useAmmo = folder:FindFirstChild("UseAmmo")
		local changeAmmo = folder:FindFirstChild("ChangeAmmoAndClip")
		local getAmmoState = folder:FindFirstChild("GetAmmoState")
		local getWeaponDurability = folder:FindFirstChild("GetWeaponDurability")
		local consumeWeaponDurability = folder:FindFirstChild("ConsumeWeaponDurability")
		if useAmmo and changeAmmo then
			return useAmmo, changeAmmo, getAmmoState, getWeaponDurability, consumeWeaponDurability
		end
	end

	return nil, nil, nil, nil, nil
end

local InflictTarget = resolveInflictTarget()
if not InflictTarget then
	warn("[PistolGun] Could not find InflictTarget remote in " .. Tool:GetFullName() .. "; continuing without damage remote")
end

local UseAmmo, ChangeAmmoAndClip, GetAmmoState, GetWeaponDurability, ConsumeWeaponDurability = resolveAmmoRemotes()
if not UseAmmo or not ChangeAmmoAndClip then
	warn("[PistolGun] Could not find ammo remotes (UseAmmo/ChangeAmmoAndClip) in tool or ReplicatedStorage.PistolAmmoRemotes")
	return
end

local inventoryRemoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local InventoryUpdated = inventoryRemoteFolder:WaitForChild(InventoryRemotes.Updated)

local GUI
local GUIOriginalParent
local LoggedGUIPath = false

local function resolveGUI()
	if GUI and GUI.Parent then
		return GUI
	end

	GUI = script:FindFirstChild("GunGUI")
	if not GUI then
		local legacyLocal = Tool:FindFirstChild("GunScript_Local")
		if legacyLocal then
			GUI = legacyLocal:FindFirstChild("GunGUI")
		end
	end

	if not GUI then
		for _, tagged in ipairs(CollectionService:GetTagged("AmmoHud")) do
			if tagged:IsA("ScreenGui") then
				GUI = tagged
				break
			end
		end
	end

	if not GUI then
		for _, descendant in ipairs(Tool:GetDescendants()) do
			if descendant:IsA("ScreenGui") and descendant:GetAttribute("AmmoHud") == true then
				GUI = descendant
				break
			end
		end
	end

	if not GUI then
		for _, descendant in ipairs(Tool:GetDescendants()) do
			if descendant.Name == "GunGUI" and descendant:IsA("ScreenGui") then
				GUI = descendant
				break
			end
		end
	end

	if not GUI then
		for _, descendant in ipairs(Player.PlayerGui:GetDescendants()) do
			if descendant:IsA("ScreenGui") and (descendant:GetAttribute("AmmoHud") == true or descendant.Name == "GunGUI") then
				GUI = descendant
				break
			end
		end
	end

	if GUI and not GUIOriginalParent then
		GUIOriginalParent = GUI.Parent
	end

	if GUI and not LoggedGUIPath then
		LoggedGUIPath = true
		print("[PistolGun] Using HUD: " .. GUI:GetFullName())
	end

	return GUI
end

local FireAnim
local IdleAnim
local ReloadAnim
local Grip2
local Handle2
local HandleToFire = Handle

-- Ammo type for this gun
local AMMO_TYPE = "pistolammo"
local MAX_AMMO_PER_SHOT = 1

local function ensureAnimationTrack(animationName, animationId)
	if animationId == nil then
		return nil
	end

	local animObj = Tool:FindFirstChild(animationName)
	if not animObj then
		animObj = Instance.new("Animation")
		animObj.Name = animationName
		animObj.Parent = Tool
	end

	animObj.AnimationId = "rbxassetid://" .. tostring(animationId)
	return Humanoid:LoadAnimation(animObj)
end

IdleAnim = ensureAnimationTrack("IdleAnim", Module.IdleAnimationID)
FireAnim = ensureAnimationTrack("FireAnim", Module.FireAnimationID)
ReloadAnim = ensureAnimationTrack("ReloadAnim", Module.ReloadAnimationID)

local Equipped = false
local Enabled = true
local Down = false
local Reloading = false
local ClipAmmo = 0  -- Ammo currently in magazine
local InventoryAmmo = 0  -- Reserve ammo in inventory
local HasAmmo = false
local LastAmmoSyncAt = 0

local PiercedHumanoid = {}

local function syncInventoryAmmo(force)
	if not GetAmmoState then
		return false
	end

	local now = tick()
	if not force and (now - LastAmmoSyncAt) < 0.25 then
		return false
	end
	LastAmmoSyncAt = now

	local ok, currentAmmo = pcall(function()
		return GetAmmoState:InvokeServer(AMMO_TYPE)
	end)
	if not ok or type(currentAmmo) ~= "number" then
		return false
	end

	local changed = (currentAmmo ~= InventoryAmmo)
	InventoryAmmo = currentAmmo
	HasAmmo = currentAmmo > 0

	if changed or force then
		UpdateGUI()
	end

	return changed
end

local function applyInventorySnapshot(snapshot)
	if type(snapshot) ~= "table" then
		return
	end

	local carried = snapshot.carried
	if type(carried) ~= "table" then
		return
	end

	local nextAmmo = tonumber(carried[AMMO_TYPE]) or 0
	if nextAmmo == InventoryAmmo then
		return
	end

	InventoryAmmo = nextAmmo
	HasAmmo = nextAmmo > 0
	if Equipped then
		UpdateGUI()
	end
end

local function syncWeaponDurability()
	if not GetWeaponDurability or not GetWeaponDurability:IsA("RemoteFunction") then
		return
	end

	local ok, payload = pcall(function()
		return GetWeaponDurability:InvokeServer(WEAPON_ITEM_ID)
	end)
	if not ok or type(payload) ~= "table" then
		return
	end

	if type(payload.maxDurability) == "number" then
		Tool:SetAttribute("MaxDurability", payload.maxDurability)
	end
	if type(payload.durability) == "number" then
		Tool:SetAttribute("Durability", payload.durability)
	end
	if type(payload.broken) == "boolean" then
		Tool:SetAttribute("Broken", payload.broken)
	end
end

local function findFirstDescendantByName(root, targetName)
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == targetName then
			return descendant
		end
	end
	return nil
end

local function resolveEffect(name)
	local direct = script:FindFirstChild(name)
	if direct then
		return direct
	end

	local legacyLocal = Tool:FindFirstChild("GunScript_Local")
	if legacyLocal then
		local legacyEffect = legacyLocal:FindFirstChild(name)
		if legacyEffect then
			return legacyEffect
		end
	end

	return findFirstDescendantByName(Tool, name)
end

local function fireLocalBulletVisualizer(shootingHandle, endPos, muzzleEffect, hitEffect, hitSoundId, visualizerEnabled)
	local bulletVisualizer = Tool:FindFirstChild("BulletVisualizerScript")
	if not bulletVisualizer then
		return
	end

	local visualize = bulletVisualizer:FindFirstChild("Visualize")
	if not visualize then
		return
	end

	if visualize:IsA("BindableEvent") then
		visualize:Fire(nil,
			shootingHandle,
			Module.MuzzleOffset,
			endPos,
			muzzleEffect,
			hitEffect,
			hitSoundId,
			{Module.ExplosiveEnabled, Module.BlastRadius, Module.BlastPressure},
			{Module.BulletSpeed, Module.BulletSize, Module.BulletColor, Module.BulletTransparency, Module.BulletMaterial, Module.FadeTime},
			false,
			visualizerEnabled)
	elseif visualize:IsA("RemoteEvent") then
		visualize:FireServer(shootingHandle,
			Module.MuzzleOffset,
			endPos,
			muzzleEffect,
			hitEffect,
			hitSoundId,
			{Module.ExplosiveEnabled, Module.BlastRadius, Module.BlastPressure},
			{Module.BulletSpeed, Module.BulletSize, Module.BulletColor, Module.BulletTransparency, Module.BulletMaterial, Module.FadeTime},
			false,
			visualizerEnabled)
	end
end

local function triggerCasingEject()
	local model = Tool:FindFirstChild("Model")
	if not model then
		return
	end

	local casing = model:FindFirstChild("casing")
	if casing and casing:IsA("RemoteEvent") then
		casing:FireServer()
	end
end

local function triggerMuzzleFlash()
	local flashRoot = Tool:FindFirstChild("Flash")
	if not flashRoot then
		return
	end

	for _, obj in ipairs(flashRoot:GetDescendants()) do
		if obj:IsA("ParticleEmitter") then
			obj:Emit(1)
		elseif obj:IsA("PointLight") or obj:IsA("SpotLight") then
			obj.Enabled = true
			task.delay(0.05, function()
				if obj and obj.Parent then
					obj.Enabled = false
				end
			end)
		end
	end
end

local function playFallbackHitEffect(hitPos, hitEffect)
	if not hitPos then
		return
	end

	local marker = Instance.new("Part")
	marker.Size = Vector3.new(0.2, 0.2, 0.2)
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.Transparency = 1
	marker.CFrame = CFrame.new(hitPos)
	marker.Parent = Workspace

	if hitEffect and hitEffect:IsA("ParticleEmitter") then
		local emitter = hitEffect:Clone()
		emitter.Parent = marker
		emitter:Emit(5)
	end

	Debris:AddItem(marker, 0.2)
end

function wait(TimeToWait)
	if TimeToWait ~= nil then
		local TotalTime = 0
		TotalTime = TotalTime + game:GetService("RunService").Heartbeat:wait()
		while TotalTime < TimeToWait do
			TotalTime = TotalTime + game:GetService("RunService").Heartbeat:wait()
		end
	else
		game:GetService("RunService").Heartbeat:wait()
	end
end

function RayCast(Start, Direction, Range, Ignore)
	local Hit, EndPos = game.Workspace:FindPartOnRay(Ray.new(Start, Direction * Range), Ignore)
	if Hit then
		if (Hit.Transparency > 0.75
			or Hit.Name == "Handle"
			or Hit.Name == "Effect"
			or Hit.Name == "Bullet"
			or Hit.Name == "Laser"
			or string.lower(Hit.Name) == "water"
			or Hit.Name == "Rail"
			or Hit.Name == "Arrow"
			or (Hit.Parent:FindFirstChild("Humanoid") and Hit.Parent.Humanoid.Health == 0)
			or (Hit.Parent:FindFirstChild("Humanoid") and PiercedHumanoid[Hit.Parent.Humanoid])) then
			Hit, EndPos = RayCast(EndPos + (Direction * .01), Direction, Range - ((Start - EndPos).magnitude), Ignore)
		end
	end
	return Hit, EndPos
end

function ShakeCamera()
	if Module.CameraShakingEnabled then
		local Intensity = Module.Intensity
		for i = 1, 10 do
			local cam_rot = Camera.CoordinateFrame - Camera.CoordinateFrame.p
			local cam_scroll = (Camera.CoordinateFrame.p - Camera.Focus.p).magnitude
			local ncf = CFrame.new(Camera.Focus.p) * cam_rot * CFrame.fromEulerAnglesXYZ((-Intensity + (math.random() * (Intensity * 2))) / 100, (-Intensity + (math.random() * (Intensity * 2))) / 100, 0)
			Camera.CFrame = ncf * CFrame.new(0, 0, cam_scroll)
			wait()
		end
	end
end

function Fire(ShootingHandle)
	local PierceAvailable = Module.Piercing
	PiercedHumanoid = {}
	if FireAnim then FireAnim:Play(nil, nil, Module.FireAnimationSpeed) end
	if not ShootingHandle.FireSound.Playing or not ShootingHandle.FireSound.Looped then
		ShootingHandle.FireSound:Play()
	end
	triggerMuzzleFlash()
	triggerCasingEject()
	
	local rootPart = Character:FindFirstChild("HumanoidRootPart") or Character:FindFirstChild("Torso")
	if not rootPart then
		warn("[PistolGun] Missing root part for firing")
		return
	end

	local Start = (rootPart.CFrame * CFrame.new(0, 1.5, 0)).p
	local Spread = Module.Spread
	local Direction = (CFrame.new(Start, Mouse.Hit.p) * CFrame.Angles(math.rad(-Spread + (math.random() * (Spread * 2))), math.rad(-Spread + (math.random() * (Spread * 2))), 0)).lookVector
	local muzzleEffect = resolveEffect("MuzzleEffect")
	local hitEffect = resolveEffect("HitEffect")
	local hitSoundId = Module.HitSoundIDs and #Module.HitSoundIDs > 0 and Module.HitSoundIDs[math.random(1, #Module.HitSoundIDs)] or 0
	
	while PierceAvailable >= 0 do
		local Hit, EndPos = RayCast(Start, Direction, 5000, Character)
		
		if Hit and Hit.Parent then
			local TargetHumanoid = Hit.Parent:FindFirstChild("Humanoid")
			local TargetTorso = Hit.Parent:FindFirstChild("HumanoidRootPart")
			
			if TargetHumanoid and TargetHumanoid.Health > 0 and TargetTorso then
				if InflictTarget then
					InflictTarget:FireServer(TargetHumanoid,
						TargetTorso,
						(Hit.Name == "Head" and Module.HeadshotEnabled) and Module.BaseDamage * Module.HeadshotDamageMultiplier or Module.BaseDamage,
						Direction,
						Module.Knockback,
						Module.Lifesteal,
						Module.FlamingBullet)
					PiercedHumanoid[TargetHumanoid] = true
				end
			end
		end
		
		PierceAvailable = Hit and (PierceAvailable - 1) or -1
		local visualizerEnabled = PierceAvailable == -1 and Module.VisualizerEnabled or false

		fireLocalBulletVisualizer(ShootingHandle, EndPos, muzzleEffect, hitEffect, hitSoundId, visualizerEnabled)

		if VisualizeBullet then
			VisualizeBullet:FireServer(ShootingHandle,
			Module.MuzzleOffset,
			EndPos,
			muzzleEffect,
			hitEffect,
			hitSoundId,
			{Module.ExplosiveEnabled, Module.BlastRadius, Module.BlastPressure},
			{Module.BulletSpeed, Module.BulletSize, Module.BulletColor, Module.BulletTransparency, Module.BulletMaterial, Module.FadeTime},
			true,
			visualizerEnabled)
		else
			warn("[PistolGun] VisualizeBullet remote missing")
		end

		if Hit then
			playFallbackHitEffect(EndPos, hitEffect)
		end
		
		Start = EndPos + (Direction * 0.01)
	end
end

function Reload()
	syncInventoryAmmo(true)

	if not Equipped or Reloading or InventoryAmmo <= 0 then
		if InventoryAmmo <= 0 then
			print("[PistolGun] Cannot reload - no ammo in inventory")
		end
		return
	end
	
	-- Check if clip is already full
	if ClipAmmo >= Module.AmmoPerClip then
		print("[PistolGun] Clip already full")
		return
	end
	
	Reloading = true
	print("[PistolGun] Starting reload...")
	
	if ReloadAnim then
		ReloadAnim:Play(nil, nil, 1 / (Module.ReloadTime or 2))
	end
	
	-- How much ammo to add to clip
	local amountNeeded = Module.AmmoPerClip - ClipAmmo
	
	-- Get the Reload remote from the same place as UseAmmo
	local GunScript_Server = resolveRemoteContainer()
	if GunScript_Server then
		ReloadAmmo = GunScript_Server:FindFirstChild("ReloadAmmo")
	end
	
	if not ReloadAmmo then
		local folder = ReplicatedStorage:FindFirstChild("PistolAmmoRemotes")
		if folder then
			ReloadAmmo = folder:FindFirstChild("ReloadAmmo")
		end
	end
	
	if ReloadAmmo and ReloadAmmo:IsA("RemoteFunction") then
		local ammoLoaded = ReloadAmmo:InvokeServer(AMMO_TYPE, amountNeeded)
		
		-- Refill clip locally
		ClipAmmo = ClipAmmo + ammoLoaded
		syncInventoryAmmo(true)
		
		print("[PistolGun] ✓ Reload complete. ClipAmmo=" .. ClipAmmo .. ", InventoryAmmo=" .. InventoryAmmo)
	else
		print("[PistolGun] ReloadAmmo remote not found")
	end
	
	task.wait(Module.ReloadTime or 2)
	Reloading = false
	UpdateGUI()
end

function UpdateGUI()
	resolveGUI()
	if not GUI or not GUI:FindFirstChild("Frame") or not GUI.Frame:FindFirstChild("Ammo") then
		return
	end

	-- Display clip/reserve format (e.g., "8/30")
	GUI.Frame.Ammo.Fill:TweenSizeAndPosition(UDim2.new(math.max(ClipAmmo / Module.AmmoPerClip, 0), 0, 1, 0), UDim2.new(0, 0, 0, 0), Enum.EasingDirection.Out, Enum.EasingStyle.Quint, 0.25, true)
	GUI.Frame.Ammo.Current.Text = tostring(ClipAmmo)
	GUI.Frame.Ammo.Max.Text = tostring(InventoryAmmo)

	GUI.Frame.Ammo.Current.Visible = not Reloading
	GUI.Frame.Ammo.Max.Visible = not Reloading
	GUI.Frame.Ammo.Frame.Visible = not Reloading
	GUI.Frame.Ammo.Reloading.Visible = Reloading
	
	if GUI.Frame:FindFirstChild("Clips") then
		GUI.Frame.Clips.Visible = false
	end

	GUI.Frame.Size = UDim2.new(0, 250, 0, 55)
	GUI.Frame.Position = UDim2.new(1, -260, 1, -65)
end

Mouse.Button1Down:connect(function()
	Down = true
	if Equipped and Enabled and Down and not Reloading and Humanoid.Health > 0 then
		syncInventoryAmmo(false)
		syncWeaponDurability()

		if Tool:GetAttribute("Broken") == true then
			print("[PistolGun] Cannot fire - weapon is broken")
			return
		end

		-- Check if we need to reload
		if ClipAmmo <= 0 then
			if InventoryAmmo > 0 then
				print("[PistolGun] Clip empty - reloading")
				Reload()
				return
			else
				print("[PistolGun] Cannot fire - no ammo in clip or inventory")
				return
			end
		end
		
		Enabled = false

		if ConsumeWeaponDurability and ConsumeWeaponDurability:IsA("RemoteFunction") then
			local ok, durabilityResult = pcall(function()
				return ConsumeWeaponDurability:InvokeServer(WEAPON_ITEM_ID, 1)
			end)

			if not ok or type(durabilityResult) ~= "table" or durabilityResult.success ~= true then
				if type(durabilityResult) == "table" and durabilityResult.broken == true then
					Tool:SetAttribute("Broken", true)
				end
				print("[PistolGun] Cannot fire - durability depleted")
				Enabled = true
				syncWeaponDurability()
				return
			end

			if type(durabilityResult.maxDurability) == "number" then
				Tool:SetAttribute("MaxDurability", durabilityResult.maxDurability)
			end
			if type(durabilityResult.durability) == "number" then
				Tool:SetAttribute("Durability", durabilityResult.durability)
			end
			if type(durabilityResult.broken) == "boolean" then
				Tool:SetAttribute("Broken", durabilityResult.broken)
			end
		end
		
		-- Fire without server ammo check (clip-based system)
		print("[PistolGun] Firing - ClipAmmo=" .. ClipAmmo .. ", InventoryAmmo=" .. InventoryAmmo)
		task.spawn(ShakeCamera)
		Fire(HandleToFire)
		
		-- Decrement clip ammo only
		ClipAmmo = ClipAmmo - 1
		UpdateGUI()
		
		print("[PistolGun] ✓ Fire successful. ClipAmmo=" .. ClipAmmo)
		
		-- Auto-reload if clip is now empty but inventory has ammo
		if ClipAmmo == 0 and InventoryAmmo > 0 then
			print("[PistolGun] Clip empty - auto-reload next")
		end
		
		Enabled = true
	elseif Equipped and ClipAmmo <= 0 and InventoryAmmo <= 0 then
		print("[PistolGun] Cannot fire - no ammo in inventory or clip")
	end
end)

Mouse.Button1Up:connect(function()
	Down = false
end)

ChangeAmmoAndClip.OnClientEvent:connect(function(AmmoLeft, HasInventoryAmmo)
	InventoryAmmo = AmmoLeft
	HasAmmo = HasInventoryAmmo
	UpdateGUI()
end)

Tool.Equipped:connect(function(TempMouse)
	for _, child in ipairs(Tool:GetChildren()) do
		if child:IsA("LocalScript") and child ~= script then
			child.Disabled = true
		end
	end

	Equipped = true
	ClipAmmo = 0  -- Start with empty clip
	InventoryAmmo = 0
	HasAmmo = false
	syncInventoryAmmo(true)
	syncWeaponDurability()
	
	UpdateGUI()
	print("[PistolGun] Tool equipped. ClipAmmo=" .. ClipAmmo .. ", InventoryAmmo=" .. InventoryAmmo .. ", HasAmmo=" .. tostring(HasAmmo))
	resolveGUI()
	if not GUI then
		local fromPlayerGui = Player.PlayerGui:FindFirstChild("GunGUI")
		if fromPlayerGui and fromPlayerGui:IsA("ScreenGui") then
			GUI = fromPlayerGui
			if not GUIOriginalParent then
				GUIOriginalParent = fromPlayerGui.Parent
			end
		end
	end
	if not GUI then
		warn("[PistolGun] GunGUI not found on equip; HUD updates skipped")
	end
	if GUI and Module.AmmoPerClip ~= math.huge then
		GUI.Parent = Player.PlayerGui
	end
	TempMouse.Icon = "rbxassetid://" .. Module.MouseIconID
	if IdleAnim then
		IdleAnim:Play(nil, nil, Module.IdleAnimationSpeed or 1)
	end
	
	TempMouse.KeyDown:connect(function(Key)
		if string.lower(Key) == "r" then
			if Equipped and not Reloading and InventoryAmmo > 0 then
				Reload()
			end
		end
	end)
end)

Tool.Unequipped:connect(function()
	Equipped = false
	if IdleAnim then
		IdleAnim:Stop()
	end
	if GUI then
		GUI.Parent = GUIOriginalParent or script
	end
end)

Humanoid.Died:connect(function()
	Equipped = false
	if IdleAnim then
		IdleAnim:Stop()
	end
	if GUI then
		GUI.Parent = GUIOriginalParent or script
	end
end)

InventoryUpdated.OnClientEvent:Connect(function(snapshot)
	applyInventorySnapshot(snapshot)
end)
