-- ──────────────────────────────────────────────────────────────────────────────
-- PhoneMap client
--
-- Standalone minimap module extracted from Cellphone.
-- Owns all ViewportFrame minimap state and RenderStepped camera updates.
--
-- Communication with Cellphone:
--   PlayerGui.MapEnsureInit  (BindableFunction)
--       Invoked by the phone with a tagged MapGUI instance to initialise
--       its ViewportFrame the first time the map app opens.
--       Returns nothing; safe to call multiple times on the same instance.
--
-- No server-side component is needed — the minimap reads workspace directly.
-- ──────────────────────────────────────────────────────────────────────────────
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TAG_MAP_GUI = "MapGUI"

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

-- ── State ─────────────────────────────────────────────────────────────────────
-- CULL_RADIUS: parts in the WorldModel beyond this distance from the player are
-- hidden every CULL_INTERVAL seconds, keeping the viewport render count low.
local CULL_RADIUS   = 150   -- studs
local CULL_INTERVAL = 0.12  -- seconds between incremental cull batches
local CULL_MOVE_THRESHOLD = 6 -- studs; skip updates when player is almost stationary
local CULL_BATCH_SIZE = 260 -- parts per cull batch
local CULL_TIME_BUDGET = 0.0018 -- max cull work per tick (seconds)
local MAP_UPDATE_RATE = 30 -- minimap camera/arrow updates per second
local INITIAL_CULL_SEED_BATCH_SIZE = 350 -- parts per background seed batch
local INITIAL_CULL_SEED_TIME_BUDGET = 0.0022 -- max seed work per step (seconds)
local INITIAL_CULL_SEED_MAX_SECONDS = 2.0 -- stop seeding after this and let runtime cull finish
local MINIMAP_MAX_PART_EXTENT = 350 -- skip oversized helper slabs
local MINIMAP_MAX_PART_VOLUME = 8_000_000 -- skip giant utility/boundary geometry
local PREWARM_DEBUG_INTERVAL = 10 -- seconds
local PREWARM_OVERLAY_REFRESH_INTERVAL = 0.25 -- seconds
local PREWARM_SOURCE_RETRY_INTERVAL = 5 -- seconds
local PREWARM_SOURCE_RETRY_MAX_ATTEMPTS = 24 -- 2 minutes total
local PREWARM_CLONE_BATCH_SIZE = 40 -- parts cloned before yielding
local PREWARM_CLONE_TIME_BUDGET = 0.0016 -- seconds per clone burst
local PHONEMAP_VERBOSE_LOGS = false

-- Pre-warmed state: clone starts at script init so it's ready before the map opens.
-- Key = mapFrame (ViewportFrame), so the same WorldModel is reused if the tagged
-- GUI changes identity after a respawn.
local prewarmWorldModel: Instance? = nil
local prewarmParts: {BasePart}? = nil
local prewarmReady = false
local prewarmWaitReason = "source lookup not started"
local prewarmCallbacks: {(parts: {BasePart}) -> ()} = {}
local pendingMapGuis: {Instance} = {}
local loadingOverlays = setmetatable({}, { __mode = "k" })
local trackedMapGuiVisibility = setmetatable({}, { __mode = "k" })
local cacheScreenGui: ScreenGui? = nil
local cacheViewportFrame: ViewportFrame? = nil
local sharedMapState = nil
local activeMapGui: Instance? = nil
local lastCullPlayerPos: Vector3? = nil
local lastMapUpdateAt = 0
local cullCursor = 1
local prewarmProgress = {
	startedAt = 0,
	processed = 0,
	total = 0,
	running = false,
}
local CULL_RADIUS_SQ = CULL_RADIUS * CULL_RADIUS
local CULL_MOVE_THRESHOLD_SQ = CULL_MOVE_THRESHOLD * CULL_MOVE_THRESHOLD
local MAP_UPDATE_INTERVAL = 1 / MAP_UPDATE_RATE

-- ── Helpers ───────────────────────────────────────────────────────────────────
local function findFirstDescendantByName(root: Instance?, childName: string): Instance?
	if not root then
		return nil
	end
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == childName then
			return descendant
		end
	end
	return nil
end

local function verbosePrint(...)
	if PHONEMAP_VERBOSE_LOGS then
		print(...)
	end
end

local function verboseWarn(...)
	if PHONEMAP_VERBOSE_LOGS then
		warn(...)
	end
end

local function isFadeGhostInstance(instance: Instance?): boolean
	local cursor = instance
	while cursor do
		if string.match(cursor.Name, "_FadeGhost$") then
			return true
		end
		if cursor:GetAttribute("NoGuiAnimations") == true then
			return true
		end
		cursor = cursor.Parent
	end
	return false
end

local function formatSeconds(seconds: number): string
	if seconds < 0 then
		return "unknown"
	end
	if seconds < 1 then
		return "<1s"
	end
	if seconds < 60 then
		return string.format("%.1fs", seconds)
	end
	local minutes = math.floor(seconds / 60)
	local rem = seconds % 60
	return string.format("%dm %.0fs", minutes, rem)
end

local function getPrewarmStatusText(): string
	local processed = prewarmProgress.processed
	local total = prewarmProgress.total
	local elapsed = prewarmProgress.startedAt > 0 and (os.clock() - prewarmProgress.startedAt) or 0
	local dots = string.rep(".", math.floor(os.clock() * 2) % 4)
	local eta = -1
	if processed > 0 and total > processed then
		eta = (elapsed / processed) * (total - processed)
	elseif total > 0 and processed >= total then
		eta = 0
	end
	local pct = total > 0 and (processed / total) * 100 or 0
	local countdownText = "Countdown: calculating..."
	if eta >= 0 then
		countdownText = string.format("Countdown: %ds remaining", math.max(0, math.ceil(eta)))
	end
	if total <= 0 then
		return string.format(
			"Loading map%s\\nThis can take up to ~20s on large maps\\n%s\\nElapsed %s\\nWaiting: %s",
			dots,
			countdownText,
			formatSeconds(elapsed),
			prewarmWaitReason
		)
	end
	return string.format(
		"Loading map%s %d/%d (%.1f%%)\\nPlease wait, game is still running\\n%s\\nElapsed %s | ETA %s",
		dots,
		processed,
		total,
		pct,
		countdownText,
		formatSeconds(elapsed),
		formatSeconds(eta)
	)
end

-- ── Map source ──────────────────────────────────────────────────────────────
-- Prefer ReplicatedStorage.MinimapAssets (lightweight flat-colour geometry).
-- Falls back to workspace.MapFolder (full game geometry).
local function countBaseParts(root: Instance?): number
	if not root then return 0 end
	local count = 0
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("BasePart") then
			count += 1
		end
	end
	return count
end

local function resolveMapSource(): (Instance?, string, string)
	local assets = ReplicatedStorage:FindFirstChild("MinimapAssets")
	local assetsCount = countBaseParts(assets)
	if assets and assetsCount > 0 then
		return assets, string.format("ReplicatedStorage.MinimapAssets (%d parts)", assetsCount), "ok"
	end

	local mapFolder = workspace:FindFirstChild("MapFolder")
	local mapCount = countBaseParts(mapFolder)
	if mapFolder and mapCount > 0 then
		if assets and assetsCount == 0 then
			verboseWarn("[PhoneMap] MinimapAssets exists but has 0 BaseParts. Falling back to workspace.MapFolder.")
		end
		return mapFolder, string.format("workspace.MapFolder (%d parts)", mapCount), "ok"
	end

	if assets and assetsCount == 0 then
		verboseWarn("[PhoneMap] MinimapAssets exists but has 0 BaseParts.")
	end
	local reason = string.format(
		"No usable source yet (MinimapAssets parts=%d, MapFolder parts=%d)",
		assetsCount,
		mapCount
	)
	return nil, "none", reason
end

-- ── Map cloning ───────────────────────────────────────────────────────────────
local function shouldClonePartForMinimap(sourcePart: BasePart): boolean
	local size = sourcePart.Size
	if size.X > MINIMAP_MAX_PART_EXTENT or size.Y > MINIMAP_MAX_PART_EXTENT or size.Z > MINIMAP_MAX_PART_EXTENT then
		return false
	end
	local volume = size.X * size.Y * size.Z
	if volume > MINIMAP_MAX_PART_VOLUME then
		return false
	end
	local lowerName = string.lower(sourcePart.Name)
	if string.find(lowerName, "boundary", 1, true)
		or string.find(lowerName, "trigger", 1, true)
		or string.find(lowerName, "hitbox", 1, true)
		or string.find(lowerName, "blocker", 1, true)
		or string.find(lowerName, "kill", 1, true)
	then
		return false
	end
	return true
end

local function cloneMapIntoWorldModel(
	worldModel: Instance,
	source: Instance,
	sourceLabel: string,
	onReady: ((parts: {BasePart}) -> ())?,
	onProgress: ((processed: number, total: number, elapsed: number) -> ())?
)
	if not worldModel then return end
	worldModel:ClearAllChildren()
	task.spawn(function()
		local startedAt = os.clock()
		verbosePrint("[PhoneMap][Prewarm] Source:", sourceLabel)
		-- Minimap projection pass: clone only BaseParts as anchored, non-collidable
		-- proxy parts. This avoids expensive deep model cloning spikes.
		local baseParts = {}
		local skippedParts = 0
		for _, desc in ipairs(source:GetDescendants()) do
			if desc:IsA("BasePart") and shouldClonePartForMinimap(desc) then
				table.insert(baseParts, desc)
			elseif desc:IsA("BasePart") then
				skippedParts += 1
			end
		end
		local total = #baseParts
		verbosePrint(string.format("[PhoneMap][Prewarm] BaseParts queued: %d (skipped: %d)", total, skippedParts))
		if total == 0 then
			verboseWarn("[PhoneMap][Prewarm] Source resolved but yielded 0 BaseParts; minimap will remain empty.")
		end
		if onProgress then onProgress(0, total, 0) end
		local chunkStart = os.clock()
		local chunkCount = 0
		for i, sourcePart in ipairs(baseParts) do
			if not worldModel then return end  -- only bail if the instance itself was destroyed
			local ok, clone = pcall(function()
				local p = Instance.new("Part")
				p.Name = sourcePart.Name
				p.Anchored = true
				p.CanCollide = false
				p.CanTouch = false
				p.CanQuery = false
				p.Locked = true
				p.Size = sourcePart.Size
				p.CFrame = sourcePart.CFrame
				p.Color = sourcePart.Color
				p.Material = sourcePart.Material
				p.Transparency = sourcePart.Transparency
				p:SetAttribute("BaseTransparency", sourcePart.Transparency)
				p.Reflectance = sourcePart.Reflectance
				p.CastShadow = false
				return p
			end)
			if ok and clone then
				clone.Parent = worldModel
			end
			if onProgress and (i == 1 or i == total or i % 25 == 0) then
				onProgress(i, total, os.clock() - startedAt)
			end
			chunkCount += 1
			if chunkCount >= PREWARM_CLONE_BATCH_SIZE or (os.clock() - chunkStart) >= PREWARM_CLONE_TIME_BUDGET then
				task.wait()
				chunkStart = os.clock()
				chunkCount = 0
			end
		end
		-- Build a flat BasePart list used by the culling loop
		if onReady then
			local parts = {}
			for _, desc in ipairs(worldModel:GetDescendants()) do
				if desc:IsA("BasePart") then
					table.insert(parts, desc)
				end
			end
			print(string.format("[PhoneMap] Minimap loaded — %d parts (filtered %d)", #parts, skippedParts))
			onReady(parts)
		end
	end)
end

-- ── Viewport resolution ───────────────────────────────────────────────────────
local function resolveTaggedMapViewport(mapGui: Instance): ViewportFrame?
	if not mapGui then return nil end
	if mapGui:IsA("ViewportFrame") then return mapGui :: ViewportFrame end
	local mapFrame = findFirstDescendantByName(mapGui, "MapFrame")
	if mapFrame and mapFrame:IsA("ViewportFrame") then return mapFrame :: ViewportFrame end
	local fallbackViewport: ViewportFrame? = nil
	for _, descendant in ipairs(mapGui:GetDescendants()) do
		if descendant:IsA("ViewportFrame") then
			fallbackViewport = descendant
			break
		end
	end
	if fallbackViewport then return fallbackViewport end
	return nil
end

local function resolvePlayerArrow(mapGui: Instance?, mapFrame: Instance?): GuiObject?
	local searchRoots = {}
	if mapGui then table.insert(searchRoots, mapGui) end
	if mapFrame and mapFrame.Parent and mapFrame.Parent ~= mapGui then
		table.insert(searchRoots, mapFrame.Parent)
	end
	for _, root in ipairs(searchRoots) do
		if root and root.Name == "PlayerArrow" and root:IsA("GuiObject") then
			return root :: GuiObject
		end
		local arrow = findFirstDescendantByName(root, "PlayerArrow")
		if arrow and arrow:IsA("GuiObject") then return arrow :: GuiObject end
	end
	return nil
end

local function setLoadingOverlay(mapGui: Instance, mapFrame: ViewportFrame, visible: boolean)
	local overlay = loadingOverlays[mapGui]
	if visible then
		mapFrame.Visible = false
		if not overlay then
			overlay = Instance.new("TextLabel")
			overlay.Name = "MapLoadingOverlay"
			overlay.BackgroundColor3 = Color3.fromRGB(12, 12, 18)
			overlay.BackgroundTransparency = 0.2
			overlay.BorderSizePixel = 0
			overlay.TextColor3 = Color3.fromRGB(240, 240, 245)
			overlay.TextStrokeTransparency = 0.7
			overlay.TextScaled = true
			overlay.TextWrapped = true
			overlay.Font = Enum.Font.GothamBold
			overlay.ZIndex = (mapFrame.ZIndex or 1) + 10
			overlay.AnchorPoint = mapFrame.AnchorPoint
			overlay.Position = mapFrame.Position
			overlay.Size = mapFrame.Size
			overlay.Parent = (mapFrame.Parent and mapFrame.Parent:IsA("GuiObject")) and mapFrame.Parent or mapFrame
			loadingOverlays[mapGui] = overlay
		end
		-- Keep overlay aligned if map frame changes layout.
		overlay.ZIndex = (mapFrame.ZIndex or 1) + 10
		overlay.AnchorPoint = mapFrame.AnchorPoint
		overlay.Position = mapFrame.Position
		overlay.Size = mapFrame.Size
		overlay.Text = getPrewarmStatusText()
		overlay.Visible = true
	else
		mapFrame.Visible = true
		if overlay then overlay.Visible = false end
	end
end

local function refreshPendingLoadingOverlays()
	for i = #pendingMapGuis, 1, -1 do
		local mapGui = pendingMapGuis[i]
		if not mapGui or not mapGui.Parent or isFadeGhostInstance(mapGui) then
			table.remove(pendingMapGuis, i)
		else
			local mapFrame = resolveTaggedMapViewport(mapGui)
			if mapFrame then
				setLoadingOverlay(mapGui, mapFrame, true)
			end
		end
	end
end

-- renderStepped connection — only active while at least one map GUI is visible
local renderConnection: RBXScriptConnection? = nil
local visibleMapCount = 0
local ensureMiniMapForGui

local function getHumanoidRootPart(): BasePart?
	local character = localPlayer.Character
	if not character then return nil end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function updateMiniMaps()
	local now = os.clock()
	if now - lastMapUpdateAt < MAP_UPDATE_INTERVAL then
		return
	end
	lastMapUpdateAt = now

	local rootPart = getHumanoidRootPart()
	if not rootPart then return end
	local state = sharedMapState
	if not state or not activeMapGui or not activeMapGui.Parent then return end
	if not state.camera or not state.camera.Parent then
		activeMapGui = nil
		return
	end
	state.camera.CFrame = CFrame.new(
		rootPart.Position + Vector3.new(0, 5000, 0),
		rootPart.Position
	)
	if state.playerArrow and state.playerArrow:IsA("GuiObject") then
		state.playerArrow.Rotation = -rootPart.Orientation.Y - 180
	end
end

local function refreshMapVisibilityTracking()
	local liveVisibleCount = 0
	for mapGui, isVisible in pairs(trackedMapGuiVisibility) do
		if mapGui and mapGui.Parent and isVisible and not isFadeGhostInstance(mapGui) then
			liveVisibleCount += 1
		end
	end
	visibleMapCount = liveVisibleCount
	if visibleMapCount > 0 and not renderConnection then
		renderConnection = RunService.RenderStepped:Connect(updateMiniMaps)
	elseif visibleMapCount <= 0 and renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
end

local function isMapGuiCurrentlyVisible(instance: Instance): boolean
	if instance:IsA("GuiObject") then
		return instance.Visible
	end
	if instance:IsA("ScreenGui") then
		return instance.Enabled
	end
	return false
end

local function getCacheViewportFrame(): ViewportFrame
	if cacheViewportFrame and cacheViewportFrame.Parent then
		return cacheViewportFrame
	end
	local screenGui = cacheScreenGui
	if not (screenGui and screenGui.Parent) then
		screenGui = Instance.new("ScreenGui")
		screenGui.Name = "PhoneMapCacheGui"
		screenGui.ResetOnSpawn = false
		screenGui.IgnoreGuiInset = true
		screenGui.Enabled = false
		screenGui.DisplayOrder = -1000
		screenGui.Parent = playerGui
		cacheScreenGui = screenGui
	end
	local viewport = screenGui:FindFirstChild("CacheViewport")
	if not (viewport and viewport:IsA("ViewportFrame")) then
		viewport = Instance.new("ViewportFrame")
		viewport.Name = "CacheViewport"
		viewport.BackgroundTransparency = 1
		viewport.BorderSizePixel = 0
		viewport.Visible = false
		viewport.Size = UDim2.fromOffset(1, 1)
		viewport.Position = UDim2.fromOffset(-1000, -1000)
		viewport.Parent = screenGui
	end
	cacheViewportFrame = viewport
	return viewport
end

local function detachMapStateToCache(state)
	if not state then return end
	local cacheViewport = getCacheViewportFrame()
	if state.mapFrame and state.mapFrame.CurrentCamera == state.camera then
		state.mapFrame.CurrentCamera = nil
	end
	if state.camera then
		state.camera.Parent = cacheViewport
		cacheViewport.CurrentCamera = state.camera
	end
	if state.worldModel then
		state.worldModel.Parent = cacheViewport
	end
end

local function suspendMapRendering(state)
	if not state then return end
	if state.mapFrame and state.mapFrame.CurrentCamera == state.camera then
		state.mapFrame.CurrentCamera = nil
	end
end

local function attachMapStateToFrame(state, mapFrame: ViewportFrame)
	if not state then return end
	if state.mapFrame == mapFrame
		and state.worldModel and state.worldModel.Parent == mapFrame
		and state.camera and state.camera.Parent == mapFrame
	then
		mapFrame.CurrentCamera = state.camera
		return
	end
	state.mapFrame = mapFrame
	if state.worldModel then
		state.worldModel.Parent = mapFrame
	end
	if state.camera then
		state.camera.Parent = mapFrame
		mapFrame.CurrentCamera = state.camera
	end
end

local function attachMapStateToFrameDeferred(state, mapGui: Instance, mapFrame: ViewportFrame)
	if not state then return end
	setLoadingOverlay(mapGui, mapFrame, true)
	task.defer(function()
		if not (state and mapGui and mapGui.Parent and mapFrame and mapFrame.Parent) then
			return
		end
		attachMapStateToFrame(state, mapFrame)
		if activeMapGui == mapGui and isMapGuiCurrentlyVisible(mapGui) then
			setLoadingOverlay(mapGui, mapFrame, false)
		end
	end)
end

local function attachPrewarmedWorld(mapGui: Instance, mapFrame: ViewportFrame)
	if not prewarmWorldModel or not prewarmReady then return end
	local state = sharedMapState
	if not state then
		local camera = Instance.new("Camera")
		camera.Name        = "MiniMapCamera"
		camera.CameraType  = Enum.CameraType.Scriptable
		camera.FieldOfView = 1
		state = {
			mapFrame    = mapFrame,
			playerArrow = resolvePlayerArrow(mapGui, mapFrame),
			worldModel  = prewarmWorldModel,
			camera      = camera,
			parts       = prewarmParts,
		}
		sharedMapState = state
	else
		state.playerArrow = resolvePlayerArrow(mapGui, mapFrame)
		state.parts = prewarmParts
	end
	activeMapGui = mapGui
	attachMapStateToFrame(state, mapFrame)
	setLoadingOverlay(mapGui, mapFrame, false)
end

ensureMiniMapForGui = function(mapGui: Instance?)
	if not mapGui then return end
	if isFadeGhostInstance(mapGui) then return end
	local mapFrame = resolveTaggedMapViewport(mapGui)
	if not mapFrame then
		warn(string.format("[PhoneMap] No ViewportFrame found under tagged MapGUI %s", mapGui:GetFullName()))
		return
	end
	local existingState = sharedMapState
	if existingState then
		if not prewarmReady then
			setLoadingOverlay(mapGui, mapFrame, true)
			table.insert(pendingMapGuis, mapGui)
			return
		end
		existingState.playerArrow = resolvePlayerArrow(mapGui, mapFrame)
		existingState.parts = prewarmParts
		activeMapGui = mapGui
		if existingState.mapFrame == mapFrame
			and existingState.worldModel and existingState.worldModel.Parent == mapFrame
			and existingState.camera and existingState.camera.Parent == mapFrame
		then
			attachMapStateToFrame(existingState, mapFrame)
			setLoadingOverlay(mapGui, mapFrame, false)
		else
			attachMapStateToFrameDeferred(existingState, mapGui, mapFrame)
		end
		return
	end
	if prewarmReady then
		attachPrewarmedWorld(mapGui, mapFrame)
		return
	end
	-- Prewarm not done yet — show loading and defer viewport attach until ready.
	setLoadingOverlay(mapGui, mapFrame, true)
	table.insert(pendingMapGuis, mapGui)
end

-- Observe MapGUI visibility changes to connect/disconnect RenderStepped.
-- Handles both instances that arrive after startup AND any already tagged at startup.
local function watchMapGuiVisibility(instance: Instance)
	if not instance:IsDescendantOf(playerGui) then return end
	if isFadeGhostInstance(instance) then return end
	local function updateVisibilityState()
		if isFadeGhostInstance(instance) then
			trackedMapGuiVisibility[instance] = nil
			refreshMapVisibilityTracking()
			return
		end
		local isVisible = isMapGuiCurrentlyVisible(instance)
		trackedMapGuiVisibility[instance] = isVisible
		local state = sharedMapState
		if isVisible then
			ensureMiniMapForGui(instance)
		elseif state and activeMapGui == instance then
			activeMapGui = nil
			suspendMapRendering(state)
		end
		refreshMapVisibilityTracking()
	end
	if instance:IsA("GuiObject") then
		instance:GetPropertyChangedSignal("Visible"):Connect(function()
			updateVisibilityState()
		end)
	elseif instance:IsA("ScreenGui") then
		instance:GetPropertyChangedSignal("Enabled"):Connect(function()
			updateVisibilityState()
		end)
	end
	instance.Destroying:Connect(function()
		if sharedMapState and activeMapGui == instance then
			activeMapGui = nil
			local state = sharedMapState
			task.defer(function()
				if state then
					detachMapStateToCache(state)
				end
			end)
		end
		trackedMapGuiVisibility[instance] = nil
		refreshMapVisibilityTracking()
	end)
	updateVisibilityState()
	if prewarmReady then
		task.defer(function()
			if instance and instance.Parent and isMapGuiCurrentlyVisible(instance) and not isFadeGhostInstance(instance) then
				ensureMiniMapForGui(instance)
			end
		end)
	end
end
for _, existing in ipairs(CollectionService:GetTagged(TAG_MAP_GUI)) do
	watchMapGuiVisibility(existing)
end
CollectionService:GetInstanceAddedSignal(TAG_MAP_GUI):Connect(watchMapGuiVisibility)

-- Distance culling: hides WorldModel parts outside the player's visible radius.
-- Runs on a timer rather than every frame so it costs almost nothing on low-end devices.
local function cullPartsToRadius(state, playerPos: Vector3)
	local parts = state.parts
	if not parts then return end
	local partCount = #parts
	if partCount == 0 then return end
	if cullCursor > partCount then
		cullCursor = 1
	end
	local processed = 0
	local startedAt = os.clock()
	while processed < CULL_BATCH_SIZE and partCount > 0 and (os.clock() - startedAt) < CULL_TIME_BUDGET do
		local part = parts[cullCursor]
		cullCursor += 1
		if cullCursor > partCount then
			cullCursor = 1
		end
		processed += 1
		if part and part.Parent then
			local baseTransparency = tonumber(part:GetAttribute("BaseTransparency"))
			if baseTransparency == nil then
				baseTransparency = part.Transparency
				part:SetAttribute("BaseTransparency", baseTransparency)
			end
			local offset = part.Position - playerPos
			local distSq = offset.X * offset.X + offset.Y * offset.Y + offset.Z * offset.Z
			local targetTransparency = distSq > CULL_RADIUS_SQ and 1 or baseTransparency
			if part.Transparency ~= targetTransparency then
				part.Transparency = targetTransparency
			end
		end
	end
end

task.spawn(function()
	while true do
		task.wait(CULL_INTERVAL)
		if visibleMapCount <= 0 then
			lastCullPlayerPos = nil
			cullCursor = 1
			continue
		end  -- skip entirely when map is closed
		local rootPart = getHumanoidRootPart()
		if not rootPart then continue end
		local playerPos = rootPart.Position
		if lastCullPlayerPos then
			local moved = playerPos - lastCullPlayerPos
			local movedSq = moved.X * moved.X + moved.Y * moved.Y + moved.Z * moved.Z
			if movedSq < CULL_MOVE_THRESHOLD_SQ then
				continue
			end
		end
		if sharedMapState then cullPartsToRadius(sharedMapState, playerPos) end
		lastCullPlayerPos = playerPos
	end
end)

-- ── BindableFunction: Cellphone calls this to init a MapGUI viewport ──────────
local ensureInitFn    = Instance.new("BindableFunction")
ensureInitFn.Name     = "MapEnsureInit"
ensureInitFn.OnInvoke = function(mapGui: Instance?)
	ensureMiniMapForGui(mapGui)
end
ensureInitFn.Parent = playerGui

-- ── Pre-warm: start cloning NOW in the background ────────────────────────────
-- By the time the player opens the map, the WorldModel will already be built.
task.spawn(function()
	prewarmProgress.startedAt = os.clock()
	prewarmProgress.processed = 0
	prewarmProgress.total = 0
	prewarmProgress.running = true
	prewarmWaitReason = "resolving source"
	print("[PhoneMap][Prewarm] Started")

	task.spawn(function()
		local lastDebugLogAt = 0
		while prewarmProgress.running and not prewarmReady do
			task.wait(PREWARM_OVERLAY_REFRESH_INTERVAL)
			if not prewarmProgress.running or prewarmReady then break end
			refreshPendingLoadingOverlays()
			local elapsed = os.clock() - prewarmProgress.startedAt
			local processed = prewarmProgress.processed
			local total = prewarmProgress.total
			local percent = total > 0 and (processed / total) * 100 or 0
			local eta = -1
			if processed > 0 and total > processed then
				eta = (elapsed / processed) * (total - processed)
			elseif total > 0 and processed >= total then
				eta = 0
			end
			if PHONEMAP_VERBOSE_LOGS and (elapsed - lastDebugLogAt) >= PREWARM_DEBUG_INTERVAL then
				lastDebugLogAt = elapsed
				print(string.format(
					"[PhoneMap][Prewarm] %d/%d (%.1f%%) elapsed %s, eta %s, wait=%s",
					processed,
					total,
					percent,
					formatSeconds(elapsed),
					formatSeconds(eta),
					prewarmWaitReason
				))
			end
		end
	end)

	local worldModel = Instance.new("WorldModel")
	worldModel.Name = "MiniMapWorld_Prewarm"
	prewarmWorldModel = worldModel

	local source: Instance? = nil
	local sourceLabel = "none"
	for attempt = 1, PREWARM_SOURCE_RETRY_MAX_ATTEMPTS do
		source, sourceLabel, prewarmWaitReason = resolveMapSource()
		if source then
			break
		end
		if PHONEMAP_VERBOSE_LOGS then
			warn(string.format("[PhoneMap][Prewarm] Waiting for source (attempt %d/%d): %s", attempt, PREWARM_SOURCE_RETRY_MAX_ATTEMPTS, prewarmWaitReason))
		end
		refreshPendingLoadingOverlays()
		task.wait(PREWARM_SOURCE_RETRY_INTERVAL)
	end

	if not source then
		prewarmProgress.running = false
		prewarmWaitReason = "failed: no map source available"
		warn("[PhoneMap][Prewarm] Failed to start: no usable source after retries. Add BaseParts under ReplicatedStorage.MinimapAssets or workspace.MapFolder.")
		refreshPendingLoadingOverlays()
		return
	end

	prewarmWaitReason = "building"
	cloneMapIntoWorldModel(worldModel, source, sourceLabel, function(parts)
		prewarmParts = parts
		prewarmWaitReason = "seeding nearby visibility"
		prewarmProgress.total = #parts
		local seedStart = os.clock()
		local rootPart = getHumanoidRootPart()
		if rootPart and #parts > 0 then
			local playerPos = rootPart.Position
			local seedIndex = 1
			while seedIndex <= #parts and (os.clock() - seedStart) < INITIAL_CULL_SEED_MAX_SECONDS do
				local stepStart = os.clock()
				local processed = 0
				while seedIndex <= #parts
					and processed < INITIAL_CULL_SEED_BATCH_SIZE
					and (os.clock() - stepStart) < INITIAL_CULL_SEED_TIME_BUDGET
				do
					local part = parts[seedIndex]
					seedIndex += 1
					processed += 1
					if part and part.Parent then
						local baseTransparency = tonumber(part:GetAttribute("BaseTransparency"))
						if baseTransparency == nil then
							baseTransparency = part.Transparency
							part:SetAttribute("BaseTransparency", baseTransparency)
						end
						local offset = part.Position - playerPos
						local distSq = offset.X * offset.X + offset.Y * offset.Y + offset.Z * offset.Z
						local targetTransparency = distSq > CULL_RADIUS_SQ and 1 or baseTransparency
						if part.Transparency ~= targetTransparency then
							part.Transparency = targetTransparency
						end
					end
				end
				prewarmProgress.processed = seedIndex - 1
				refreshPendingLoadingOverlays()
				task.wait()
			end
			if PHONEMAP_VERBOSE_LOGS then
				print(string.format("[PhoneMap][Prewarm] Seed pass prepared %d/%d parts", prewarmProgress.processed, #parts))
			end
		end
		prewarmReady = true
		prewarmProgress.running = false
		prewarmWaitReason = "ready"
		for _, tagged in ipairs(CollectionService:GetTagged(TAG_MAP_GUI)) do
			if tagged:IsDescendantOf(playerGui) and not isFadeGhostInstance(tagged) and isMapGuiCurrentlyVisible(tagged) then
				ensureMiniMapForGui(tagged)
			end
		end
		-- Attach to any GUI that opened before prewarm finished.
		for i = #pendingMapGuis, 1, -1 do
			local mapGui = pendingMapGuis[i]
			if mapGui and mapGui.Parent and not isFadeGhostInstance(mapGui) and isMapGuiCurrentlyVisible(mapGui) then
				local mapFrame = resolveTaggedMapViewport(mapGui)
				if mapFrame then
					attachPrewarmedWorld(mapGui, mapFrame)
				end
			end
			table.remove(pendingMapGuis, i)
		end

		-- Backward compatibility for any queued callbacks.
		for _, cb in ipairs(prewarmCallbacks) do cb(parts) end
		table.clear(prewarmCallbacks)
		print(string.format(
			"[PhoneMap][Prewarm] Ready in %s",
			formatSeconds(os.clock() - prewarmProgress.startedAt)
		))

		-- StreamingEnabled: workspace parts may arrive after initial clone.
		-- Watch the source for new BaseParts and add proxy clones on the fly.
		verbosePrint(string.format("[PhoneMap] Map source: %s | Streaming watcher %s", sourceLabel, source and source:IsDescendantOf(workspace) and "ACTIVE" or "inactive"))
		if source and source:IsDescendantOf(workspace) then
			source.DescendantAdded:Connect(function(desc)
				if not desc:IsA("BasePart") then return end
				if not shouldClonePartForMinimap(desc) then return end
				local ok, clone = pcall(function()
					local p = Instance.new("Part")
					p.Name        = desc.Name
					p.Anchored    = true
					p.CanCollide  = false
					p.CanTouch    = false
					p.CanQuery    = false
					p.Locked      = true
					p.Size        = desc.Size
					p.CFrame      = desc.CFrame
					p.Color       = desc.Color
					p.Material    = desc.Material
					p.Transparency = desc.Transparency
					p:SetAttribute("BaseTransparency", desc.Transparency)
					p.Reflectance = desc.Reflectance
					p.CastShadow  = false
					return p
				end)
				if ok and clone then
					clone.Parent = worldModel
					if prewarmParts then
						table.insert(prewarmParts, clone)
					end
				end
			end)
			verbosePrint("[PhoneMap] Streaming watcher active on", source:GetFullName())
		end
	end, function(processed, total)
		prewarmProgress.processed = processed
		prewarmProgress.total = total
		refreshPendingLoadingOverlays()
	end)
end)

verbosePrint("[PhoneMap] Script started")
print("[PhoneMap] Ready — MapEnsureInit registered in PlayerGui")
