local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WeaponDurabilityHud"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 26
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 1)
root.Position = UDim2.fromScale(0.5, 0.93)
root.Size = UDim2.fromOffset(340, 88)
root.BackgroundColor3 = Color3.fromRGB(22, 27, 38)
root.BackgroundTransparency = 0.08
root.BorderSizePixel = 0
root.Visible = false
root.Parent = screenGui

local rootCorner = Instance.new("UICorner")
rootCorner.CornerRadius = UDim.new(0, 10)
rootCorner.Parent = root

local stroke = Instance.new("UIStroke")
stroke.Thickness = 1
stroke.Color = Color3.fromRGB(89, 108, 144)
stroke.Transparency = 0.35
stroke.Parent = root

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "Title"
titleLabel.BackgroundTransparency = 1
titleLabel.Position = UDim2.fromOffset(12, 8)
titleLabel.Size = UDim2.new(1, -24, 0, 24)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 17
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextColor3 = Color3.fromRGB(233, 242, 255)
titleLabel.Text = "Weapon Durability"
titleLabel.Parent = root

local detailLabel = Instance.new("TextLabel")
detailLabel.Name = "Detail"
detailLabel.BackgroundTransparency = 1
detailLabel.Position = UDim2.fromOffset(12, 32)
detailLabel.Size = UDim2.new(1, -24, 0, 18)
detailLabel.Font = Enum.Font.Gotham
detailLabel.TextSize = 12
detailLabel.TextXAlignment = Enum.TextXAlignment.Left
detailLabel.TextColor3 = Color3.fromRGB(166, 182, 210)
detailLabel.Text = "Press V to hide"
detailLabel.Parent = root

local barBg = Instance.new("Frame")
barBg.Name = "BarBg"
barBg.Position = UDim2.fromOffset(12, 56)
barBg.Size = UDim2.new(1, -24, 0, 18)
barBg.BackgroundColor3 = Color3.fromRGB(44, 53, 70)
barBg.BorderSizePixel = 0
barBg.Parent = root

local barBgCorner = Instance.new("UICorner")
barBgCorner.CornerRadius = UDim.new(0, 7)
barBgCorner.Parent = barBg

local barFill = Instance.new("Frame")
barFill.Name = "BarFill"
barFill.Size = UDim2.fromScale(1, 1)
barFill.BackgroundColor3 = Color3.fromRGB(92, 208, 120)
barFill.BorderSizePixel = 0
barFill.Parent = barBg

local barFillCorner = Instance.new("UICorner")
barFillCorner.CornerRadius = UDim.new(0, 7)
barFillCorner.Parent = barFill

local barText = Instance.new("TextLabel")
barText.Name = "BarText"
barText.BackgroundTransparency = 1
barText.Size = UDim2.fromScale(1, 1)
barText.Font = Enum.Font.GothamBold
barText.TextSize = 12
barText.TextColor3 = Color3.fromRGB(255, 255, 255)
barText.Text = "100%"
barText.Parent = barBg

local isVisible = false
local currentTool: Tool? = nil
local toolConnections = {}
local characterConnections = {}

local function disconnectAll(list)
	for _, connection in ipairs(list) do
		if connection then
			connection:Disconnect()
		end
	end
	table.clear(list)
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
	return trimmed
end

local function resolveItemIdFromTool(tool)
	if not tool then
		return nil
	end
	return normalizeItemId(tool:GetAttribute("ItemId"))
		or normalizeItemId(tool:GetAttribute("InventoryItemId"))
		or normalizeItemId(tool.Name)
end

local function getDurableToolData(tool)
	if not tool then
		return nil
	end

	local itemId = resolveItemIdFromTool(tool)
	if not itemId then
		return nil
	end

	local isWeapon = InventoryConfig.isWeaponItem(itemId)
	local isRod = FishingConfig.isRodItemId(itemId)
	if not isWeapon and not isRod then
		return nil
	end

	local maxDurability = tool:GetAttribute("MaxDurability")
	if typeof(maxDurability) ~= "number" or maxDurability <= 0 then
		if isWeapon then
			maxDurability = InventoryConfig.getWeaponMaxDurability(itemId)
		else
			maxDurability = FishingConfig.getRodMaxDurability(itemId)
		end
	end
	maxDurability = math.max(1, math.floor(maxDurability))

	local durability = tool:GetAttribute("Durability")
	if typeof(durability) ~= "number" then
		durability = maxDurability
	end
	durability = math.clamp(math.floor(durability), 0, maxDurability)

	local ratio = durability / maxDurability
	local brokenAttr = tool:GetAttribute("Broken")
	local isBroken = (typeof(brokenAttr) == "boolean" and brokenAttr) or durability <= 0

	return {
		itemId = itemId,
		name = InventoryConfig.getDisplayName(itemId),
		kind = isWeapon and "weapon" or "rod",
		durability = durability,
		maxDurability = maxDurability,
		ratio = ratio,
		isBroken = isBroken,
	}
end

local function applyBarVisual(ratio, isBroken)
	local clamped = math.clamp(ratio, 0, 1)
	barFill.Size = UDim2.fromScale(clamped, 1)

	if isBroken then
		barFill.BackgroundColor3 = Color3.fromRGB(170, 65, 65)
		return
	end

	if clamped >= 0.7 then
		barFill.BackgroundColor3 = Color3.fromRGB(92, 208, 120)
	elseif clamped >= 0.35 then
		barFill.BackgroundColor3 = Color3.fromRGB(230, 192, 84)
	else
		barFill.BackgroundColor3 = Color3.fromRGB(220, 99, 79)
	end
end

local function renderCurrentWeapon()
	local info = getDurableToolData(currentTool)
	if not info then
		titleLabel.Text = "No Durable Tool Equipped"
		detailLabel.Text = "Equip a weapon or fishing rod, then press V to hide"
		barText.Text = "0%"
		applyBarVisual(0, true)
		return
	end

	local percent = math.floor((info.ratio * 100) + 0.5)
	titleLabel.Text = string.format("%s Durability", info.name)
	if info.isBroken then
		if info.kind == "rod" then
			detailLabel.Text = "BROKEN - Replace or repair the rod"
		else
			detailLabel.Text = "BROKEN - Repair at vendor"
		end
	else
		detailLabel.Text = "Press V to hide"
	end
	barText.Text = string.format("%d / %d (%d%%)", info.durability, info.maxDurability, percent)
	applyBarVisual(info.ratio, info.isBroken)
end

local function bindCurrentToolSignals()
	disconnectAll(toolConnections)
	if not currentTool then
		return
	end

	table.insert(toolConnections, currentTool:GetAttributeChangedSignal("Durability"):Connect(renderCurrentWeapon))
	table.insert(toolConnections, currentTool:GetAttributeChangedSignal("MaxDurability"):Connect(renderCurrentWeapon))
	table.insert(toolConnections, currentTool:GetAttributeChangedSignal("Broken"):Connect(renderCurrentWeapon))
	table.insert(toolConnections, currentTool:GetAttributeChangedSignal("ItemId"):Connect(renderCurrentWeapon))
	table.insert(toolConnections, currentTool:GetAttributeChangedSignal("InventoryItemId"):Connect(renderCurrentWeapon))
	table.insert(toolConnections, currentTool.AncestryChanged:Connect(function()
		if currentTool and not currentTool:IsDescendantOf(workspace) and not currentTool:IsDescendantOf(localPlayer.Backpack) then
			currentTool = nil
			renderCurrentWeapon()
			disconnectAll(toolConnections)
		end
	end))
end

local function findEquippedTool(character)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			return child
		end
	end
	return nil
end

local function refreshCurrentToolFromCharacter(character)
	if not character then
		currentTool = nil
		disconnectAll(toolConnections)
		renderCurrentWeapon()
		return
	end

	currentTool = findEquippedTool(character)
	bindCurrentToolSignals()
	renderCurrentWeapon()
end

local function bindCharacter(character)
	disconnectAll(characterConnections)
	if not character then
		refreshCurrentToolFromCharacter(nil)
		return
	end

	refreshCurrentToolFromCharacter(character)
	table.insert(characterConnections, character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			currentTool = child
			bindCurrentToolSignals()
			renderCurrentWeapon()
		end
	end))
	table.insert(characterConnections, character.ChildRemoved:Connect(function(child)
		if child == currentTool then
			currentTool = findEquippedTool(character)
			bindCurrentToolSignals()
			renderCurrentWeapon()
		end
	end))
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode ~= Enum.KeyCode.V then
		return
	end

	isVisible = not isVisible
	root.Visible = isVisible
	if isVisible then
		renderCurrentWeapon()
	end
end)

local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
bindCharacter(character)
localPlayer.CharacterAdded:Connect(bindCharacter)
