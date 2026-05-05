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
local REPLICATED_REFERENCE_PATH = { "Minimap", "Map" }

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- Fallback image if the reference part has no MinimapImageId attribute.
local MAP_IMAGE_ID = "rbxassetid://123499718128468"

-- Fallback bounds if no reference part exists yet.
local FALLBACK_X_MIN = -885
local FALLBACK_X_MAX = 1397
local FALLBACK_Z_MIN = -728
local FALLBACK_Z_MAX = 1162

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
local cursor: Instance? = ReplicatedStorage
for _, childName in ipairs(REPLICATED_REFERENCE_PATH) do
	if not cursor then
		break
	end
	cursor = cursor:FindFirstChild(childName)
end
if cursor and cursor:IsA("BasePart") then
	return cursor :: BasePart
end

for _, inst in ipairs(workspace:GetDescendants()) do
	if inst.Name == REFERENCE_PART_NAME and inst:IsA("BasePart") then
		return inst :: BasePart
	end
end
return nil
end

local function getReferenceTransform(): (BasePart?, CFrame, number, number, string)
local part = findReferencePart()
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
if type(imgId) ~= "string" or imgId == "" then
imgId = MAP_IMAGE_ID
end
return part, part.CFrame, part.Size.X, part.Size.Z, imgId
end

local xCenter = (FALLBACK_X_MIN + FALLBACK_X_MAX) * 0.5
local zCenter = (FALLBACK_Z_MIN + FALLBACK_Z_MAX) * 0.5
local sizeX = math.max(1, FALLBACK_X_MAX - FALLBACK_X_MIN)
local sizeZ = math.max(1, FALLBACK_Z_MAX - FALLBACK_Z_MIN)
return nil, CFrame.new(xCenter, 0, zCenter), sizeX, sizeZ, MAP_IMAGE_ID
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

local function layoutMapImage(mapImage: ImageLabel, container: GuiObject, sizeX: number, sizeZ: number): (number, number, number, number)
	local abs = container.AbsoluteSize
	if abs.X <= 0 or abs.Y <= 0 then
		mapImage.Size = UDim2.fromOffset(0, 0)
		mapImage.Position = UDim2.fromOffset(0, 0)
		return 0, 0, 0, 0
	end
	mapImage.Size = UDim2.fromScale(1, 1)
	mapImage.Position = UDim2.fromScale(0, 0)
	return 0, 0, abs.X, abs.Y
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

local _, refCFrame, sizeX, sizeZ, imageId = getReferenceTransform()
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
}
sharedMapState = state
activeMapGui = mapGui

local rootPart = getHumanoidRootPart()
if rootPart then
local u, v = worldToPlaneUV(rootPart.Position, state.refCFrame, state.sizeX, state.sizeZ)
		local left, top, imgW, imgH = layoutMapImage(state.mapImage, state.container, state.sizeX, state.sizeZ)
		state.dot.Position = UDim2.fromOffset(left + (u * imgW), top + (v * imgH))
end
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
	local left, top, imgW, imgH = layoutMapImage(state.mapImage, state.container, state.sizeX, state.sizeZ)
	state.dot.Position = UDim2.fromOffset(left + (u * imgW), top + (v * imgH))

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