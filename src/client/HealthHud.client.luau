local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local barLayoutByInstance = {}
local humanoidConn = nil
local healthConn = nil
local maxHealthConn = nil

local function disableDefaultHealthGui()
	task.spawn(function()
		for _ = 1, 10 do
			local ok = pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
			end)
			if ok then
				return
			end
			task.wait(0.25)
		end
		warn("[HealthHud] Failed to disable default Roblox health UI")
	end)
end

local function getHealthFraction(humanoid)
	local maxHealth = humanoid.MaxHealth
	if maxHealth <= 0 then
		return 0
	end
	return math.clamp(humanoid.Health / maxHealth, 0, 1)
end

local function ensureHealthHudVisible()
	for _, instance in ipairs(CollectionService:GetTagged("HealthHUD")) do
		if instance:IsDescendantOf(playerGui) and instance:IsA("GuiObject") then
			instance.Visible = true
		end
	end
end

local function getLifeBars()
	local bars = {}
	for _, instance in ipairs(CollectionService:GetTagged("LifeBar")) do
		if instance:IsDescendantOf(playerGui) and instance:IsA("GuiObject") then
			table.insert(bars, instance)
		end
	end
	return bars
end

local function applyLifeBarFraction(healthFraction)
	for _, lifeBar in ipairs(getLifeBars()) do
		local layout = barLayoutByInstance[lifeBar]
		if not layout then
			local anchorX = lifeBar.AnchorPoint.X
			layout = {
				xScale = lifeBar.Size.X.Scale,
				xOffset = lifeBar.Size.X.Offset,
				yScale = lifeBar.Size.Y.Scale,
				yOffset = lifeBar.Size.Y.Offset,
				leftXScale = lifeBar.Position.X.Scale - (lifeBar.Size.X.Scale * anchorX),
				leftXOffset = lifeBar.Position.X.Offset - (lifeBar.Size.X.Offset * anchorX),
				positionYScale = lifeBar.Position.Y.Scale,
				positionYOffset = lifeBar.Position.Y.Offset,
				anchorY = lifeBar.AnchorPoint.Y,
			}
			barLayoutByInstance[lifeBar] = layout

			-- Lock the left edge so width changes only move the right side.
			lifeBar.AnchorPoint = Vector2.new(0, layout.anchorY)
			lifeBar.Position = UDim2.new(layout.leftXScale, layout.leftXOffset, layout.positionYScale, layout.positionYOffset)
		end

		local nextXScale = layout.xScale * healthFraction
		local nextXOffset = math.floor(layout.xOffset * healthFraction)
		lifeBar.Size = UDim2.new(nextXScale, nextXOffset, layout.yScale, layout.yOffset)
	end
end

local function clearHumanoidConnections()
	if healthConn then
		healthConn:Disconnect()
		healthConn = nil
	end
	if maxHealthConn then
		maxHealthConn:Disconnect()
		maxHealthConn = nil
	end
end

local function bindHumanoid(humanoid)
	clearHumanoidConnections()
	applyLifeBarFraction(getHealthFraction(humanoid))

	healthConn = humanoid.HealthChanged:Connect(function()
		applyLifeBarFraction(getHealthFraction(humanoid))
	end)

	maxHealthConn = humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(function()
		applyLifeBarFraction(getHealthFraction(humanoid))
	end)
end

local function bindCharacter(character)
	clearHumanoidConnections()
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid")
	bindHumanoid(humanoid)
end

if localPlayer.Character then
	bindCharacter(localPlayer.Character)
end

humanoidConn = localPlayer.CharacterAdded:Connect(function(character)
	bindCharacter(character)
end)

CollectionService:GetInstanceAddedSignal("HealthHUD"):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) and instance:IsA("GuiObject") then
		instance.Visible = true
	end
end)

CollectionService:GetInstanceAddedSignal("LifeBar"):Connect(function(instance)
	if not instance:IsDescendantOf(playerGui) or not instance:IsA("GuiObject") then
		return
	end

	local character = localPlayer.Character
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	applyLifeBarFraction(getHealthFraction(humanoid))
end)

disableDefaultHealthGui()
ensureHealthHudVisible()
