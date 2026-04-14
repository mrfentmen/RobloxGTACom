local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(InventoryRemotes.Updated)

local GUN_TO_AMMO = {
	pistol = "pistolammo",
	glock = "pistolammo",
	deserteagle = "pistolammo",
	revolver = "pistolammo",
	m1911 = "pistolammo",
	silencedpistol = "pistolammo",

	uzi = "smgammo",
	mp5 = "smgammo",
	tec9 = "smgammo",

	pump = "shotgunammo",
	tactical = "shotgunammo",
	doublebarrel = "shotgunammo",
	shotgun = "shotgunammo",

	m4a1 = "rifleammo",
	ak47 = "rifleammo",
	scarl = "rifleammo",
	ar = "arammo",

	sniper = "sniperAmmo",

	grenade = "grenade",
	molotov = "molotov",
	brick = "brick",
	rpg = "explosiveammo",
}

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WeaponAmmoHud"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 27
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(1, 1)
root.Position = UDim2.new(1, -20, 1, -18)
root.Size = UDim2.fromOffset(260, 86)
root.BackgroundColor3 = Color3.fromRGB(18, 24, 34)
root.BackgroundTransparency = 0.1
root.BorderSizePixel = 0
root.Visible = false
root.Parent = screenGui

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 10)
rootCorner.Parent = root

local stroke = Instance.new("UIStroke")
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.Thickness = 1
stroke.Color = Color3.fromRGB(92, 112, 148)
stroke.Transparency = 0.35
stroke.Parent = root

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "Title"
titleLabel.BackgroundTransparency = 1
titleLabel.Position = UDim2.fromOffset(12, 8)
titleLabel.Size = UDim2.new(1, -24, 0, 22)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 15
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextColor3 = Color3.fromRGB(232, 239, 255)
titleLabel.Text = "Ammo"
titleLabel.Parent = root

local ammoLabel = Instance.new("TextLabel")
ammoLabel.Name = "Ammo"
ammoLabel.BackgroundTransparency = 1
ammoLabel.Position = UDim2.fromOffset(12, 28)
ammoLabel.Size = UDim2.new(1, -24, 0, 34)
ammoLabel.Font = Enum.Font.GothamBlack
ammoLabel.TextSize = 28
ammoLabel.TextXAlignment = Enum.TextXAlignment.Left
ammoLabel.TextColor3 = Color3.fromRGB(245, 248, 255)
ammoLabel.Text = "0 / 0"
ammoLabel.Parent = root

local hintLabel = Instance.new("TextLabel")
hintLabel.Name = "Hint"
hintLabel.BackgroundTransparency = 1
hintLabel.Position = UDim2.fromOffset(12, 62)
hintLabel.Size = UDim2.new(1, -24, 0, 16)
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 12
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.TextColor3 = Color3.fromRGB(159, 176, 204)
hintLabel.Text = "Press R to reload"
hintLabel.Parent = root

local equippedTool: Tool? = nil
local carriedSnapshot = {}
local toolConnections = {}
local characterConnections = {}

local function disconnectAll(connections)
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
end

local function normalizeItemId(raw)
	if typeof(raw) ~= "string" then
		return nil
	end
	local stripped = string.gsub(raw, "^%s*(.-)%s*$", "%1")
	local trimmed = string.lower(stripped)
	if trimmed == "" then
		return nil
	end

	local aliases = {
		["desert eagle"] = "deserteagle",
		["desert_eagle"] = "deserteagle",
		["desert-eagle"] = "deserteagle",
		["ak-47"] = "ak47",
		["scar-l"] = "scarl",
		["double barrel"] = "doublebarrel",
		["double-barrel"] = "doublebarrel",
	}

	return aliases[trimmed] or trimmed
end

local function resolveToolItemId(tool)
	if not tool then
		return nil
	end
	return normalizeItemId(tool:GetAttribute("ItemId"))
		or normalizeItemId(tool:GetAttribute("InventoryItemId"))
		or normalizeItemId(tool.Name)
end

local function getEquippedTool(character)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			return child
		end
	end
	return nil
end

local function getAmmoItemIdForTool(tool)
	local itemId = resolveToolItemId(tool)
	if not itemId then
		return nil
	end
	return GUN_TO_AMMO[itemId]
end

local function getReserveAmmo(ammoItemId)
	if typeof(ammoItemId) ~= "string" then
		return 0
	end
	local value = carriedSnapshot[ammoItemId]
	if typeof(value) ~= "number" then
		return 0
	end
	return math.max(0, math.floor(value))
end

local function renderAmmo()
	local ammoItemId = getAmmoItemIdForTool(equippedTool)
	if not equippedTool or not ammoItemId then
		root.Visible = false
		return
	end

	local weaponName = InventoryConfig.getDisplayName(resolveToolItemId(equippedTool) or equippedTool.Name)
	titleLabel.Text = string.format("%s Ammo", weaponName)

	local magCapacity = equippedTool:GetAttribute("MagCapacity")
	if typeof(magCapacity) ~= "number" then
		magCapacity = 0
	end
	magCapacity = math.max(0, math.floor(magCapacity))

	local ammoInMag = equippedTool:GetAttribute("AmmoInMag")
	if typeof(ammoInMag) ~= "number" then
		ammoInMag = magCapacity
	end
	ammoInMag = math.clamp(math.floor(ammoInMag), 0, math.max(magCapacity, 0))

	local reserveAmmo = getReserveAmmo(ammoItemId)
	ammoLabel.Text = string.format("%d / %d", ammoInMag, reserveAmmo)

	if equippedTool:GetAttribute("IsReloading") == true then
		hintLabel.Text = "Reloading..."
		hintLabel.TextColor3 = Color3.fromRGB(130, 194, 255)
	elseif ammoInMag <= 0 and reserveAmmo > 0 then
		hintLabel.Text = "Press R to reload"
		hintLabel.TextColor3 = Color3.fromRGB(247, 218, 134)
	elseif reserveAmmo <= 0 then
		hintLabel.Text = "No reserve ammo"
		hintLabel.TextColor3 = Color3.fromRGB(236, 147, 147)
	else
		hintLabel.Text = "Press R to reload"
		hintLabel.TextColor3 = Color3.fromRGB(159, 176, 204)
	end

	root.Visible = true
end

local function bindTool(tool)
	disconnectAll(toolConnections)
	equippedTool = tool
	if not equippedTool then
		renderAmmo()
		return
	end

	table.insert(toolConnections, equippedTool:GetAttributeChangedSignal("AmmoInMag"):Connect(renderAmmo))
	table.insert(toolConnections, equippedTool:GetAttributeChangedSignal("MagCapacity"):Connect(renderAmmo))
	table.insert(toolConnections, equippedTool:GetAttributeChangedSignal("IsReloading"):Connect(renderAmmo))
	table.insert(toolConnections, equippedTool:GetAttributeChangedSignal("ItemId"):Connect(renderAmmo))
	table.insert(toolConnections, equippedTool:GetAttributeChangedSignal("InventoryItemId"):Connect(renderAmmo))
	table.insert(toolConnections, equippedTool.AncestryChanged:Connect(function()
		if equippedTool and not equippedTool:IsDescendantOf(workspace) and not equippedTool:IsDescendantOf(localPlayer.Backpack) then
			bindTool(nil)
		end
	end))

	renderAmmo()
end

local function bindCharacter(character)
	disconnectAll(characterConnections)
	if not character then
		bindTool(nil)
		return
	end

	bindTool(getEquippedTool(character))

	table.insert(characterConnections, character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			bindTool(child)
		end
	end))

	table.insert(characterConnections, character.ChildRemoved:Connect(function(child)
		if child == equippedTool then
			bindTool(getEquippedTool(character))
		end
	end))
end

local function applyInventorySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	if typeof(snapshot.carried) ~= "table" then
		return
	end
	carriedSnapshot = snapshot.carried
	renderAmmo()
end

updatedRemote.OnClientEvent:Connect(function(snapshot)
	applyInventorySnapshot(snapshot)
end)

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applyInventorySnapshot(snapshot)
end

local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
bindCharacter(character)
localPlayer.CharacterAdded:Connect(bindCharacter)
