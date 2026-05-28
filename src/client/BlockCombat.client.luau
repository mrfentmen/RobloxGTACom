local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CombatRemotes = require(ReplicatedStorage.Shared.CombatRemotes)

local localPlayer = Players.LocalPlayer
local remoteFolder = ReplicatedStorage:WaitForChild(CombatRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(CombatRemotes.Action)

local isHoldingBlock = false
local cooldownSnapshot = 0
local cooldownSnapshotAt = os.clock()

local GUN_CATEGORIES = {
	pistol = true,
	glock = true,
	deserteagle = true,
	revolver = true,
	m1911 = true,
	silencedpistol = true,
	uzi = true,
	mp5 = true,
	tec9 = true,
	m4a1 = true,
	ak47 = true,
	scarl = true,
	ar = true,
	pump = true,
	tactical = true,
	doublebarrel = true,
	shotgun = true,
	sniper = true,
	grenade = true,
	molotov = true,
	brick = true,
	rpg = true,
}

local function normalizeCategory(raw)
	if typeof(raw) ~= "string" then
		return nil
	end
	local lowered = string.lower((string.gsub(raw, "%s+", "")))
	if lowered == "" then
		return nil
	end
	return lowered
end

local function hasCombatToolEquipped()
	local character = localPlayer.Character
	if not character then
		return false
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local category = normalizeCategory(child:GetAttribute("WeaponCategory"))
				or normalizeCategory(child:GetAttribute("ItemId"))
				or normalizeCategory(child:GetAttribute("InventoryItemId"))
				or normalizeCategory(child.Name)
			if category and GUN_CATEGORIES[category] then
				return true
			end
		end
	end

	return false
end

local function canBlock()
if UserInputService:GetFocusedTextBox() then
return false
end

if hasCombatToolEquipped() then
return false
end

local character = localPlayer.Character
if not character then
return false
end

local humanoid = character:FindFirstChildOfClass("Humanoid")
if not humanoid or humanoid.Health <= 0 then
return false
end

if localPlayer:GetAttribute("IsDowned") == true then
return false
end

return true
end

local function getOrCreateIndicatorLabel()
local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
if not playerGui then
return nil
end

local screenGui = playerGui:FindFirstChild("BlockIndicatorGui")
if not screenGui then
screenGui = Instance.new("ScreenGui")
screenGui.Name = "BlockIndicatorGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = false
screenGui.Parent = playerGui
end

local label = screenGui:FindFirstChild("BlockIndicatorLabel")
if not label then
label = Instance.new("TextLabel")
label.Name = "BlockIndicatorLabel"
label.AnchorPoint = Vector2.new(0.5, 1)
label.Position = UDim2.fromScale(0.5, 0.9)
label.Size = UDim2.fromOffset(420, 42)
label.BackgroundColor3 = Color3.fromRGB(22, 22, 22)
label.BackgroundTransparency = 0.25
label.BorderSizePixel = 0
label.TextColor3 = Color3.fromRGB(255, 255, 255)
label.TextStrokeTransparency = 0.5
label.TextScaled = true
label.Font = Enum.Font.GothamBold
label.Visible = false
label.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = label
end

return label
end

local function updateBlockIndicator()
local label = getOrCreateIndicatorLabel()
if not label then
return
end

if localPlayer:GetAttribute("IsDowned") == true then
label.Visible = false
return
end

local isBlocking = localPlayer:GetAttribute("IsBlocking") == true
local hitsRemaining = math.max(0, tonumber(localPlayer:GetAttribute("BlockHitsRemaining")) or 0)

local elapsed = os.clock() - cooldownSnapshotAt
local cooldownRemaining = math.max(0, cooldownSnapshot - elapsed)

if isBlocking then
label.Visible = true
label.BackgroundColor3 = Color3.fromRGB(24, 104, 42)
label.Text = string.format("BLOCKING  |  Hits Left: %d", hitsRemaining)
return
end

if cooldownRemaining > 0 then
label.Visible = true
label.BackgroundColor3 = Color3.fromRGB(118, 52, 23)
label.Text = string.format("BLOCK COOLDOWN: %.1fs", cooldownRemaining)
return
end

label.Visible = false
end

local function onCooldownAttributeChanged()
cooldownSnapshot = math.max(0, tonumber(localPlayer:GetAttribute("BlockCooldownRemaining")) or 0)
cooldownSnapshotAt = os.clock()
updateBlockIndicator()
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
if gameProcessed then
return
end

local isBlockInput = input.KeyCode == Enum.KeyCode.F
or input.KeyCode == Enum.KeyCode.ButtonL2
if not isBlockInput then
return
end

if isHoldingBlock then
return
end

if not canBlock() then
return
end

isHoldingBlock = true
actionRemote:FireServer({ action = "BlockStart" })
end)

UserInputService.InputEnded:Connect(function(input)
local isBlockInput = input.KeyCode == Enum.KeyCode.F
or input.KeyCode == Enum.KeyCode.ButtonL2
if not isBlockInput then
return
end

if not isHoldingBlock then
return
end

isHoldingBlock = false
actionRemote:FireServer({ action = "BlockStop" })
end)

localPlayer:GetAttributeChangedSignal("IsDowned"):Connect(function()
if localPlayer:GetAttribute("IsDowned") == true and isHoldingBlock then
isHoldingBlock = false
actionRemote:FireServer({ action = "BlockStop" })
end
updateBlockIndicator()
end)

localPlayer:GetAttributeChangedSignal("IsBlocking"):Connect(updateBlockIndicator)
localPlayer:GetAttributeChangedSignal("BlockHitsRemaining"):Connect(updateBlockIndicator)
localPlayer:GetAttributeChangedSignal("BlockCooldownRemaining"):Connect(onCooldownAttributeChanged)

local INDICATOR_UPDATE_INTERVAL = 0.1
local indicatorUpdateElapsed = INDICATOR_UPDATE_INTERVAL
RunService.RenderStepped:Connect(function(deltaTime)
indicatorUpdateElapsed += deltaTime
if indicatorUpdateElapsed < INDICATOR_UPDATE_INTERVAL then
return
end
indicatorUpdateElapsed = 0
updateBlockIndicator()
end)

onCooldownAttributeChanged()
