-- PhoneMap client (viewport minimap with world-space reference)
--
-- Setup in Studio (recommended):
-- 1) Create a Part named MinimapReferencePlane in Workspace.
-- 2) Align it over the city so it matches your map image in world space.
-- 3) Set the part Size.X and Size.Z to map coverage area.
-- 4) Optional: set Attribute MinimapImageId on the part (rbxassetid://...).
--
-- The minimap uses this part transform for accurate world->map alignment.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TAG_MAP_GUI = "MapGUI"
local REFERENCE_PART_NAME = "MinimapReferencePlane"
local MINI_MARKER_FOLDER_NAMES = { "MiniMapAssets", "MinimapAssets", "Mini" }
local REPLICATED_IMAGE_PATHS = {
	{ "MinimapAssets", "Map" },
	{ "Minimap", "Map" },
}

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- Fallback image if the reference part has no MinimapImageId attribute.
local MAP_IMAGE_ID = "rbxassetid://123499718128468"

-- Fallback bounds if no reference part exists yet.
local FALLBACK_X_MIN = -885
local FALLBACK_X_MAX = 1397
local FALLBACK_Z_MIN = -728
local FALLBACK_Z_MAX = 1162
local DEFAULT_MAP_ZOOM = 1.85

local MAP_UPDATE_INTERVAL = 1 / 20

local PLAYER_DOT_SIZE = 10
local PLAYER_DOT_COLOR = Color3.fromRGB(255, 60, 60)
local PLAYER_DOT_BORDER = Color3.fromRGB(255, 255, 255)

local activeMapGui: Instance? = nil
local sharedMapState = nil
local lastMapUpdateAt = 0
local trackedMapGuiVisibility = setmetatable({}, { __mode = "k" })
local renderConnection: RBXScriptConnection? = nil
local visibleMapCount = 0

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

local function getHumanoidRootPart(): BasePart?
local character = localPlayer.Character
if not character then
return nil
end
return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function resolveContainer(mapGui: Instance): GuiObject?
if mapGui:IsA("GuiObject") then
return mapGui :: GuiObject
end
for _, desc in ipairs(mapGui:GetDescendants()) do
if (desc:IsA("Frame") or desc:IsA("ViewportFrame") or desc:IsA("ScrollingFrame")) and desc:IsA("GuiObject") then
return desc :: GuiObject
end
end
return nil
end

local function resolvePlayerArrow(mapGui: Instance?): GuiObject?
if not mapGui then
return nil
end
for _, desc in ipairs(mapGui:GetDescendants()) do
if desc.Name == "PlayerArrow" and desc:IsA("GuiObject") then
return desc :: GuiObject
end
end
return nil
end

local function findReferencePart(): BasePart?
	for _, path in ipairs(REPLICATED_IMAGE_PATHS) do
		local cursor: Instance? = ReplicatedStorage
		for _, childName in ipairs(path) do
			if not cursor then
				break
			end
			cursor = cursor:FindFirstChild(childName)
		end
		if cursor and cursor:IsA("BasePart") then
			return cursor :: BasePart
		end
	end

for _, inst in ipairs(workspace:GetDescendants()) do
	if inst.Name == REFERENCE_PART_NAME and inst:IsA("BasePart") then
		return inst :: BasePart
	end
end
return nil
end

local function findFirstNamedDescendant(root: Instance, names: { string }): BasePart?
	for _, targetName in ipairs(names) do
		for _, desc in ipairs(root:GetDescendants()) do
			if desc.Name == targetName and desc:IsA("BasePart") then
				return desc :: BasePart
			end
		end
	end
	return nil
end

local function planarVector(fromPos: Vector3, toPos: Vector3): Vector3
	local delta = toPos - fromPos
	return Vector3.new(delta.X, 0, delta.Z)
end

local function planarDistance(fromPos: Vector3, toPos: Vector3): number
	return planarVector(fromPos, toPos).Magnitude
end

local function findMiniMarkerFolder(): Instance?
	for _, folderName in ipairs(MINI_MARKER_FOLDER_NAMES) do
		for _, tagged in ipairs(CollectionService:GetTagged(folderName)) do
			if tagged:IsDescendantOf(ReplicatedStorage) or tagged:IsDescendantOf(workspace) then
				return tagged
			end
		end
		local found = ReplicatedStorage:FindFirstChild(folderName, true)
		if found then
			return found
		end
		found = workspace:FindFirstChild(folderName, true)
		if found then
			return found
		end
	end
	return nil
end

local function resolveMiniMarkerTransform(): (CFrame?, number?, number?, number?)
	local folder = findMiniMarkerFolder()
	if not folder then
		return nil, nil, nil, nil
	end

	local northWest = findFirstNamedDescendant(folder, { "NorthWest", "NW", "TopLeft", "UpperLeft", "TL" })
	local northEast = findFirstNamedDescendant(folder, { "NorthEast", "NE", "TopRight", "UpperRight", "TR" })
	local southWest = findFirstNamedDescendant(folder, { "SouthWest", "SW", "BottomLeft", "LowerLeft", "BL" })
	local southEast = findFirstNamedDescendant(folder, { "SouthEast", "SE", "BottomRight", "LowerRight", "BR" })
	local cityCenter = findFirstNamedDescendant(folder, { "CityCenter", "Center", "Centre", "MapCenter", "Mid", "Middle" })
	if not (northWest and northEast and southWest and southEast) then
		return nil, nil, nil, nil
	end

	local westMid = (northWest.Position + southWest.Position) * 0.5
	local eastMid = (northEast.Position + southEast.Position) * 0.5
	local northMid = (northWest.Position + northEast.Position) * 0.5
	local southMid = (southWest.Position + southEast.Position) * 0.5

	local rightVector = planarVector(westMid, eastMid)
	local southVector = planarVector(northMid, southMid)
	if rightVector.Magnitude < 0.001 or southVector.Magnitude < 0.001 then
		return nil, nil, nil, nil
	end
	rightVector = rightVector.Unit
	southVector = southVector.Unit

	local centerPos = cityCenter and cityCenter.Position or ((northWest.Position + northEast.Position + southWest.Position + southEast.Position) * 0.25)
	centerPos = Vector3.new(centerPos.X, 0, centerPos.Z)

	local refCFrame = CFrame.lookAt(centerPos, centerPos + southVector, Vector3.yAxis)
	local sizeX = math.max(1, (planarDistance(northWest.Position, northEast.Position) + planarDistance(southWest.Position, southEast.Position)) * 0.5)
	local sizeZ = math.max(1, (planarDistance(northWest.Position, southWest.Position) + planarDistance(northEast.Position, southEast.Position)) * 0.5)
	local zoom = tonumber(folder:GetAttribute("MinimapZoom")) or (cityCenter and tonumber(cityCenter:GetAttribute("MinimapZoom"))) or DEFAULT_MAP_ZOOM
	return refCFrame, sizeX, sizeZ, zoom
end

local function resolveImageIdFromInstance(instance: Instance?): string?
	if not instance then
		return nil
	end
	local attr = instance:GetAttribute("MinimapImageId")
	if type(attr) == "string" and attr ~= "" then
		return attr
	end
	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		if instance.Image ~= "" then
			return instance.Image
		end
	end
	if instance:IsA("Decal") then
		if instance.Texture ~= "" then
			return instance.Texture
		end
	end
	local imageLabel = instance:FindFirstChildWhichIsA("ImageLabel", true)
	if imageLabel and imageLabel.Image ~= "" then
		return imageLabel.Image
	end
	local imageButton = instance:FindFirstChildWhichIsA("ImageButton", true)
	if imageButton and imageButton.Image ~= "" then
		return imageButton.Image
	end
	local decal = instance:FindFirstChildWhichIsA("Decal", true)
	if decal and decal.Texture ~= "" then
		return decal.Texture
	end
	return nil
end

local function findReplicatedMapImageId(): string?
	for _, path in ipairs(REPLICATED_IMAGE_PATHS) do
		local cursor: Instance? = ReplicatedStorage
		for _, childName in ipairs(path) do
			if not cursor then
				break
			end
			cursor = cursor:FindFirstChild(childName)
		end
		local resolved = resolveImageIdFromInstance(cursor)
		if resolved and resolved ~= "" then
			return resolved
		end
	end
	return nil
end

local function getReferenceTransform(): (BasePart?, CFrame, number, number, string, number)
local markerCFrame, markerSizeX, markerSizeZ, markerZoom = resolveMiniMarkerTransform()
if markerCFrame and markerSizeX and markerSizeZ then
	return nil, markerCFrame, markerSizeX, markerSizeZ, findReplicatedMapImageId() or MAP_IMAGE_ID, markerZoom or DEFAULT_MAP_ZOOM
end
local part = findReferencePart()
local replicatedImageId = findReplicatedMapImageId()
if part then
local imgId = part:GetAttribute("MinimapImageId")
	if type(imgId) ~= "string" or imgId == "" then
		local imageLabel = part:FindFirstChildWhichIsA("ImageLabel", true)
		if imageLabel and imageLabel.Image ~= "" then
			imgId = imageLabel.Image
		end
	end
	if type(imgId) ~= "string" or imgId == "" then
		local decal = part:FindFirstChildWhichIsA("Decal", true)
		if decal and decal.Texture ~= "" then
			imgId = decal.Texture
		end
	end
if (type(imgId) ~= "string" or imgId == "") and replicatedImageId then
	imgId = replicatedImageId
end
if type(imgId) ~= "string" or imgId == "" then
imgId = MAP_IMAGE_ID
end
local zoom = tonumber(part:GetAttribute("MinimapZoom")) or DEFAULT_MAP_ZOOM
return part, part.CFrame, part.Size.X, part.Size.Z, imgId, zoom
end

local xCenter = (FALLBACK_X_MIN + FALLBACK_X_MAX) * 0.5
local zCenter = (FALLBACK_Z_MIN + FALLBACK_Z_MAX) * 0.5
local sizeX = math.max(1, FALLBACK_X_MAX - FALLBACK_X_MIN)
local sizeZ = math.max(1, FALLBACK_Z_MAX - FALLBACK_Z_MIN)
return nil, CFrame.new(xCenter, 0, zCenter), sizeX, sizeZ, replicatedImageId or MAP_IMAGE_ID, DEFAULT_MAP_ZOOM
end

local function ensureMapImage(container: GuiObject): ImageLabel
	local existing = container:FindFirstChild("__MapImage")
	if existing and existing:IsA("ImageLabel") then
		return existing :: ImageLabel
	end
	local img = Instance.new("ImageLabel")
	img.Name = "__MapImage"
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.ScaleType = Enum.ScaleType.Stretch
	img.ZIndex = container.ZIndex
	img.Parent = container
	return img
end

local function ensureCenterDot(container: GuiObject): Frame
local existing = container:FindFirstChild("__PlayerDot")
if existing and existing:IsA("Frame") then
return existing :: Frame
end
local dot = Instance.new("Frame")
dot.Name = "__PlayerDot"
dot.Size = UDim2.fromOffset(PLAYER_DOT_SIZE, PLAYER_DOT_SIZE)
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.fromScale(0.5, 0.5)
dot.BackgroundColor3 = PLAYER_DOT_COLOR
dot.BorderSizePixel = 0
dot.ZIndex = container.ZIndex + 2
dot.Parent = container

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = dot

local stroke = Instance.new("UIStroke")
stroke.Color = PLAYER_DOT_BORDER
stroke.Thickness = 2
stroke.Parent = dot

return dot
end

local function worldToPlaneUV(worldPos: Vector3, refCFrame: CFrame, sizeX: number, sizeZ: number): (number, number)
local localPos = refCFrame:PointToObjectSpace(worldPos)
local u = (localPos.X / math.max(sizeX, 0.001)) + 0.5
local v = 0.5 - (localPos.Z / math.max(sizeZ, 0.001))
return math.clamp(u, 0, 1), math.clamp(v, 0, 1)
end

local function layoutMapImage(mapImage: ImageLabel, container: GuiObject, sizeX: number, sizeZ: number, focusU: number?, focusV: number?, zoomScale: number?): (number, number, number, number)
	local abs = container.AbsoluteSize
	if abs.X <= 0 or abs.Y <= 0 then
		mapImage.Size = UDim2.fromOffset(0, 0)
		mapImage.Position = UDim2.fromOffset(0, 0)
		return 0, 0, 0, 0
	end
	local zoom = math.max(1, zoomScale or DEFAULT_MAP_ZOOM)
	local imageWidth = abs.X * zoom
	local imageHeight = abs.Y * zoom
	local u = math.clamp(focusU or 0.5, 0, 1)
	local v = math.clamp(focusV or 0.5, 0, 1)
	local left = (abs.X * 0.5) - (u * imageWidth)
	local top = (abs.Y * 0.5) - (v * imageHeight)
	mapImage.Size = UDim2.fromOffset(imageWidth, imageHeight)
	mapImage.Position = UDim2.fromOffset(left, top)
	return left, top, imageWidth, imageHeight
end

local function ensureMiniMapForGui(mapGui: Instance?)
if not mapGui or isFadeGhostInstance(mapGui) then
return
end

local container = resolveContainer(mapGui)
if not container then
warn("[PhoneMap] No container found: " .. mapGui:GetFullName())
return
end
container.ClipsDescendants = true

local mapImage = ensureMapImage(container)
local dot = ensureCenterDot(container)
local arrow = resolvePlayerArrow(mapGui)

local _, refCFrame, sizeX, sizeZ, imageId, zoomScale = getReferenceTransform()
mapImage.Image = imageId
mapImage.Visible = true
mapImage.ImageTransparency = 0
mapImage.BackgroundTransparency = 1

local mapYawDeg = math.deg(select(2, refCFrame:ToOrientation()))

local state = {
container = container,
mapImage = mapImage,
dot = dot,
playerArrow = arrow,
refCFrame = refCFrame,
sizeX = sizeX,
sizeZ = sizeZ,
mapYawDeg = mapYawDeg,
	zoomScale = zoomScale,
}
sharedMapState = state
activeMapGui = mapGui

local rootPart = getHumanoidRootPart()
if rootPart then
local u, v = worldToPlaneUV(rootPart.Position, state.refCFrame, state.sizeX, state.sizeZ)
		layoutMapImage(state.mapImage, state.container, state.sizeX, state.sizeZ, u, v, state.zoomScale)
end
state.dot.Position = UDim2.fromScale(0.5, 0.5)
end

local function updateMiniMaps()
local now = os.clock()
if now - lastMapUpdateAt < MAP_UPDATE_INTERVAL then
return
end
lastMapUpdateAt = now

local rootPart = getHumanoidRootPart()
if not rootPart then
return
end
local state = sharedMapState
if not state or not activeMapGui or not activeMapGui.Parent then
return
end

local u, v = worldToPlaneUV(rootPart.Position, state.refCFrame, state.sizeX, state.sizeZ)
	layoutMapImage(state.mapImage, state.container, state.sizeX, state.sizeZ, u, v, state.zoomScale)
	state.dot.Position = UDim2.fromScale(0.5, 0.5)

local arrow = state.playerArrow
if arrow and arrow:IsA("GuiObject") then
arrow.Rotation = -(rootPart.Orientation.Y - state.mapYawDeg) - 180
end
end

local function refreshMapVisibilityTracking()
local count = 0
for mapGui, isVisible in pairs(trackedMapGuiVisibility) do
if mapGui and mapGui.Parent and isVisible and not isFadeGhostInstance(mapGui) then
count += 1
end
end
visibleMapCount = count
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

local function watchMapGuiVisibility(instance: Instance)
if not instance:IsDescendantOf(playerGui) then
return
end
if isFadeGhostInstance(instance) then
return
end

local function updateVisibilityState()
if isFadeGhostInstance(instance) then
trackedMapGuiVisibility[instance] = nil
refreshMapVisibilityTracking()
return
end
local isVisible = isMapGuiCurrentlyVisible(instance)
trackedMapGuiVisibility[instance] = isVisible
if isVisible then
ensureMiniMapForGui(instance)
activeMapGui = instance
elseif activeMapGui == instance then
activeMapGui = nil
end
refreshMapVisibilityTracking()
end

if instance:IsA("GuiObject") then
instance:GetPropertyChangedSignal("Visible"):Connect(updateVisibilityState)
elseif instance:IsA("ScreenGui") then
instance:GetPropertyChangedSignal("Enabled"):Connect(updateVisibilityState)
end

instance.Destroying:Connect(function()
if activeMapGui == instance then
activeMapGui = nil
end
trackedMapGuiVisibility[instance] = nil
refreshMapVisibilityTracking()
end)

updateVisibilityState()
task.defer(function()
if instance and instance.Parent and isMapGuiCurrentlyVisible(instance) and not isFadeGhostInstance(instance) then
ensureMiniMapForGui(instance)
end
end)
end

for _, existing in ipairs(CollectionService:GetTagged(TAG_MAP_GUI)) do
watchMapGuiVisibility(existing)
end
CollectionService:GetInstanceAddedSignal(TAG_MAP_GUI):Connect(watchMapGuiVisibility)

local ensureInitFn = Instance.new("BindableFunction")
ensureInitFn.Name = "MapEnsureInit"
ensureInitFn.OnInvoke = function(mapGui: Instance?)
ensureMiniMapForGui(mapGui)
end
ensureInitFn.Parent = playerGui

print("[PhoneMap] Ready -- viewport minimap with world-space reference")