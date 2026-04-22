local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local layoutByBar = {}

local function getShieldSnapshot()
	local maxShield = tonumber(localPlayer:GetAttribute("ShieldMax")) or 100
	local currentShield = tonumber(localPlayer:GetAttribute("ShieldCurrent")) or 0
	if maxShield <= 0 then
		return 0, currentShield
	end
	return math.clamp(currentShield / maxShield, 0, 1), currentShield
end

local function isGuiBar(instance)
	return instance and instance:IsA("GuiObject") and instance:IsDescendantOf(playerGui)
end

local function collectShieldBars()
	local bars = {}

	for _, hud in ipairs(CollectionService:GetTagged("ShieldHUD")) do
		if isGuiBar(hud) then
			for _, shieldBar in ipairs(CollectionService:GetTagged("ShieldBar")) do
				if isGuiBar(shieldBar) and shieldBar:IsDescendantOf(hud) then
					table.insert(bars, shieldBar)
				end
			end
		end
	end

	return bars
end

local function applyShieldFraction(shieldFraction)
	for _, bar in ipairs(collectShieldBars()) do
		local layout = layoutByBar[bar]
		if not layout then
			local anchorX = bar.AnchorPoint.X
			layout = {
				xScale = bar.Size.X.Scale,
				xOffset = bar.Size.X.Offset,
				yScale = bar.Size.Y.Scale,
				yOffset = bar.Size.Y.Offset,
				leftXScale = bar.Position.X.Scale - (bar.Size.X.Scale * anchorX),
				leftXOffset = bar.Position.X.Offset - (bar.Size.X.Offset * anchorX),
				positionYScale = bar.Position.Y.Scale,
				positionYOffset = bar.Position.Y.Offset,
				anchorY = bar.AnchorPoint.Y,
			}
			layoutByBar[bar] = layout

			bar.AnchorPoint = Vector2.new(0, layout.anchorY)
			bar.Position = UDim2.new(layout.leftXScale, layout.leftXOffset, layout.positionYScale, layout.positionYOffset)
		end

		local nextXScale = layout.xScale * shieldFraction
		local nextXOffset = math.floor(layout.xOffset * shieldFraction)
		bar.Size = UDim2.new(nextXScale, nextXOffset, layout.yScale, layout.yOffset)
	end
end

local function setShieldHudVisible(isVisible)
	for _, instance in ipairs(CollectionService:GetTagged("ShieldHUD")) do
		if isGuiBar(instance) then
			instance.Visible = isVisible == true
		end
	end
end

local function refreshShieldBars()
	local shieldFraction, currentShield = getShieldSnapshot()
	setShieldHudVisible(currentShield > 0)
	applyShieldFraction(shieldFraction)
end

localPlayer:GetAttributeChangedSignal("ShieldCurrent"):Connect(refreshShieldBars)
localPlayer:GetAttributeChangedSignal("ShieldMax"):Connect(refreshShieldBars)

CollectionService:GetInstanceAddedSignal("ShieldHUD"):Connect(function(instance)
	if isGuiBar(instance) then
		task.defer(refreshShieldBars)
	end
end)

CollectionService:GetInstanceAddedSignal("ShieldBar"):Connect(function(instance)
	if isGuiBar(instance) then
		task.defer(refreshShieldBars)
	end
end)

refreshShieldBars()
