--[[
	NameplateClient (client)
	Custom overhead nameplate for every player: display name + a verified badge
	(shown only for Vice Premium subscribers via the "VicePremium" attribute),
	with a slim health bar underneath. Replaces Roblox's default overhead name/
	health display (hidden locally). Rendered on the client so health updates
	live and the badge toggles instantly with subscription status.
]]
local Players = game:GetService("Players")
local localPlayer = Players.LocalPlayer

local BADGE_IMAGE = "rbxassetid://86954618120146"
local VICE_ATTRIBUTE = "VicePremium"
local NAME_COLOR = Color3.fromRGB(255, 255, 255)
local HEALTH_GOOD = Color3.fromRGB(70, 200, 90)
local HEALTH_LOW = Color3.fromRGB(255, 80, 80)

local function buildNameplate(player, character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local head = character:WaitForChild("Head", 10)
	if not humanoid or not head then return end

	-- Hide the default overhead name/health (local view only).
	pcall(function()
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end)

	local old = head:FindFirstChild("CustomNameplate")
	if old then old:Destroy() end

	local bb = Instance.new("BillboardGui")
	bb.Name = "CustomNameplate"
	bb.Adornee = head
	bb.Size = UDim2.fromOffset(320, 66)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 2.8, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 100

	-- name + badge row (auto-sized, centered)
	local row = Instance.new("Frame")
	row.Name = "Row"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0.5, 0)
	row.Position = UDim2.new(0.5, 0, 0, 4)
	row.AutomaticSize = Enum.AutomaticSize.XY
	row.Parent = bb
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = row

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.BackgroundTransparency = 1
	nameLabel.AutomaticSize = Enum.AutomaticSize.XY
	nameLabel.Size = UDim2.fromOffset(0, 24)
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 20
	nameLabel.TextColor3 = NAME_COLOR
	nameLabel.TextStrokeTransparency = 0.4
	nameLabel.Text = player.DisplayName
	nameLabel.LayoutOrder = 1
	nameLabel.Parent = row

	local badge = Instance.new("ImageLabel")
	badge.Name = "Badge"
	badge.BackgroundTransparency = 1
	badge.Size = UDim2.fromOffset(22, 22)
	badge.Image = BADGE_IMAGE
	badge.ScaleType = Enum.ScaleType.Fit
	badge.LayoutOrder = 2
	badge.Visible = player:GetAttribute(VICE_ATTRIBUTE) == true
	badge.Parent = row

	-- health bar
	local barBG = Instance.new("Frame")
	barBG.Name = "HealthBG"
	barBG.AnchorPoint = Vector2.new(0.5, 0)
	barBG.Position = UDim2.new(0.5, 0, 0, 40)
	barBG.Size = UDim2.fromOffset(116, 7)
	barBG.BackgroundColor3 = Color3.fromRGB(18, 18, 20)
	barBG.BackgroundTransparency = 0.25
	barBG.BorderSizePixel = 0
	barBG.Parent = bb
	local bgCorner = Instance.new("UICorner") bgCorner.CornerRadius = UDim.new(1, 0) bgCorner.Parent = barBG

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.AnchorPoint = Vector2.new(0, 0.5)
	fill.Position = UDim2.fromScale(0, 0.5)
	fill.Size = UDim2.fromScale(1, 1)
	fill.BorderSizePixel = 0
	fill.Parent = barBG
	local fillCorner = Instance.new("UICorner") fillCorner.CornerRadius = UDim.new(1, 0) fillCorner.Parent = fill

	local function updateHealth()
		local maxH = humanoid.MaxHealth
		local frac = (maxH > 0) and math.clamp(humanoid.Health / maxH, 0, 1) or 0
		fill.Size = UDim2.fromScale(frac, 1)
		fill.BackgroundColor3 = HEALTH_LOW:Lerp(HEALTH_GOOD, frac)
		barBG.Visible = frac < 0.999 -- hide when at full health
	end
	updateHealth()
	humanoid.HealthChanged:Connect(updateHealth)

	local badgeConn = player:GetAttributeChangedSignal(VICE_ATTRIBUTE):Connect(function()
		if badge and badge.Parent then
			badge.Visible = player:GetAttribute(VICE_ATTRIBUTE) == true
		end
	end)
	bb.Destroying:Connect(function() badgeConn:Disconnect() end)

	bb.Parent = head
end

local function setupPlayer(player)
	local function onCharacter(character) task.spawn(buildNameplate, player, character) end
	if player.Character then onCharacter(player.Character) end
	player.CharacterAdded:Connect(onCharacter)
end

for _, player in ipairs(Players:GetPlayers()) do setupPlayer(player) end
Players.PlayerAdded:Connect(setupPlayer)
