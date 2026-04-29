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

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local TAG_MAP_GUI = "MapGUI"

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

-- ── State ─────────────────────────────────────────────────────────────────────
-- Weak-keyed so entries for destroyed GUIs are garbage-collected automatically.
local mapViewportStates = setmetatable({}, { __mode = "k" })
local mapFolder: Folder? = workspace:FindFirstChild("MapFolder") :: any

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

-- ── Map cloning ───────────────────────────────────────────────────────────────
local function cloneMapIntoWorldModel(worldModel: Instance)
	if not worldModel then
		return
	end
	worldModel:ClearAllChildren()
	if not mapFolder then
		mapFolder = workspace:FindFirstChild("MapFolder") :: any
	end
	if not mapFolder then
		warn("[PhoneMap] MapFolder not found in Workspace")
		return
	end
	for _, object in ipairs(mapFolder:GetChildren()) do
		local ok, clone = pcall(function()
			return object:Clone()
		end)
		if ok and clone then
			clone.Parent = worldModel
		end
	end
end

-- ── Viewport resolution ───────────────────────────────────────────────────────
local function resolveTaggedMapViewport(mapGui: Instance): ViewportFrame?
	if not mapGui then
		return nil
	end
	if mapGui:IsA("ViewportFrame") then
		return mapGui :: ViewportFrame
	end
	local mapFrame = findFirstDescendantByName(mapGui, "MapFrame")
	if mapFrame and mapFrame:IsA("ViewportFrame") then
		return mapFrame :: ViewportFrame
	end
	return nil
end

local function resolvePlayerArrow(mapGui: Instance?, mapFrame: Instance?): GuiObject?
	local searchRoots = {}
	if mapGui then
		table.insert(searchRoots, mapGui)
	end
	if mapFrame and mapFrame.Parent and mapFrame.Parent ~= mapGui then
		table.insert(searchRoots, mapFrame.Parent)
	end
	for _, root in ipairs(searchRoots) do
		if root and root.Name == "PlayerArrow" and root:IsA("GuiObject") then
			return root :: GuiObject
		end
		local arrow = findFirstDescendantByName(root, "PlayerArrow")
		if arrow and arrow:IsA("GuiObject") then
			return arrow :: GuiObject
		end
	end
	return nil
end

-- ── Per-GUI minimap initialisation ────────────────────────────────────────────
local function ensureMiniMapForGui(mapGui: Instance?)
	if not mapGui then
		return
	end

	-- Already initialised
	if mapViewportStates[mapGui] then
		return
	end

	local mapFrame = resolveTaggedMapViewport(mapGui)
	if not mapFrame then
		return
	end

	local playerArrow = resolvePlayerArrow(mapGui, mapFrame)

	local worldModel = mapFrame:FindFirstChildOfClass("WorldModel")
	if not worldModel then
		worldModel = Instance.new("WorldModel")
		worldModel.Name = "MiniMapWorld"
		worldModel.Parent = mapFrame
	end

	local camera = Instance.new("Camera")
	camera.Name      = "MiniMapCamera"
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = 1
	camera.Parent     = mapFrame
	mapFrame.CurrentCamera = camera

	cloneMapIntoWorldModel(worldModel)

	mapViewportStates[mapGui] = {
		mapFrame    = mapFrame,
		playerArrow = playerArrow,
		worldModel  = worldModel,
		camera      = camera,
	}
end

-- ── RenderStepped camera update ───────────────────────────────────────────────
local function getHumanoidRootPart(): BasePart?
	local character = localPlayer.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function updateMiniMaps()
	local rootPart = getHumanoidRootPart()
	if not rootPart then
		return
	end

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_MAP_GUI)) do
		if not tagged:IsDescendantOf(playerGui) then
			continue
		end

		local state = mapViewportStates[tagged]
		if not state then
			continue
		end

		local guiVisible = false
		if tagged:IsA("ScreenGui") then
			guiVisible = (tagged :: ScreenGui).Enabled
		elseif tagged:IsA("GuiObject") then
			guiVisible = (tagged :: GuiObject).Visible
		end

		if guiVisible then
			state.camera.CFrame = CFrame.new(
				rootPart.Position + Vector3.new(0, 5000, 0),
				rootPart.Position
			)
			if state.playerArrow and state.playerArrow:IsA("GuiObject") then
				state.playerArrow.Rotation = -rootPart.Orientation.Y - 180
			end
		end
	end
end

RunService.RenderStepped:Connect(updateMiniMaps)

-- ── BindableFunction: Cellphone calls this to init a MapGUI viewport ──────────
-- Created in PlayerGui so the Cellphone LocalScript can find it via WaitForChild.
local ensureInitFn      = Instance.new("BindableFunction")
ensureInitFn.Name       = "MapEnsureInit"
ensureInitFn.OnInvoke   = function(mapGui: Instance?)
	ensureMiniMapForGui(mapGui)
end
ensureInitFn.Parent = playerGui

print("[PhoneMap] Ready — MapEnsureInit registered in PlayerGui")
