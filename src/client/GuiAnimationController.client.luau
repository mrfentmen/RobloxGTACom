local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local SoundManager = require(ReplicatedStorage.Shared.SoundManager)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local BUTTON_HOVER_SCALE = 1.03
local BUTTON_PRESS_SCALE = 0.96
local BUTTON_ANIM_TIME = 0.12
local BUTTON_PRESS_TIME = 0.08

local SCREEN_FADE_TIME = 0.18

local buttonStates = setmetatable({}, { __mode = "k" })
local screenStates = setmetatable({}, { __mode = "k" })

local function getButtonSoundAction(button)
	local current = button
	while current and current ~= playerGui do
		if current:GetAttribute("NoGuiSounds") == true then
			return nil
		end
		local actionPath = current:GetAttribute("GuiSoundAction")
		if typeof(actionPath) == "string" and actionPath ~= "" then
			return actionPath
		end
		current = current.Parent
	end
	return "ui.buttonPress"
end

local function lighten(color, amount)
	return Color3.new(
		color.R + (1 - color.R) * amount,
		color.G + (1 - color.G) * amount,
		color.B + (1 - color.B) * amount
	)
end

local function darken(color, amount)
	local keep = 1 - amount
	return Color3.new(color.R * keep, color.G * keep, color.B * keep)
end

local function tween(instance, duration, props)
	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tw = TweenService:Create(instance, info, props)
	tw:Play()
	return tw
end

local function getOrCreateButtonScale(button)
	local uiScale = button:FindFirstChild("UiAnimScale")
	if uiScale and uiScale:IsA("UIScale") then
		return uiScale
	end

	uiScale = Instance.new("UIScale")
	uiScale.Name = "UiAnimScale"
	uiScale.Scale = 1
	uiScale.Parent = button
	return uiScale
end

local function applyButtonVisual(button, state)
	if not button.Parent then
		return
	end

	local targetScale = 1
	local targetBgColor = state.baseBgColor
	local targetImageColor = state.baseImageColor

	if state.pressed then
		targetScale = BUTTON_PRESS_SCALE
		targetBgColor = darken(state.baseBgColor, 0.20)
		if targetImageColor then
			targetImageColor = darken(targetImageColor, 0.20)
		end
	elseif state.hovered then
		targetScale = BUTTON_HOVER_SCALE
		targetBgColor = lighten(state.baseBgColor, 0.16)
		if targetImageColor then
			targetImageColor = lighten(targetImageColor, 0.16)
		end
	end

	local scaleDuration = state.pressed and BUTTON_PRESS_TIME or BUTTON_ANIM_TIME
	tween(state.uiScale, scaleDuration, { Scale = targetScale })

	if button.BackgroundTransparency < 1 then
		tween(button, BUTTON_ANIM_TIME, { BackgroundColor3 = targetBgColor })
	end
	if targetImageColor and button:IsA("ImageButton") then
		tween(button, BUTTON_ANIM_TIME, { ImageColor3 = targetImageColor })
	end
end

local function bindButton(button)
	if buttonStates[button] then
		return
	end
	if button:GetAttribute("NoGuiAnimations") == true then
		return
	end

	local state = {
		hovered = false,
		pressed = false,
		baseBgColor = button.BackgroundColor3,
		baseImageColor = button:IsA("ImageButton") and button.ImageColor3 or nil,
		uiScale = getOrCreateButtonScale(button),
	}
	buttonStates[button] = state

	button.MouseEnter:Connect(function()
		state.hovered = true
		applyButtonVisual(button, state)
	end)

	button.MouseLeave:Connect(function()
		state.hovered = false
		state.pressed = false
		applyButtonVisual(button, state)
	end)

	button.MouseButton1Down:Connect(function()
		state.pressed = true
		applyButtonVisual(button, state)
	end)

	button.MouseButton1Up:Connect(function()
		state.pressed = false
		applyButtonVisual(button, state)
	end)

	button.Activated:Connect(function()
		state.pressed = false
		applyButtonVisual(button, state)
		local actionPath = getButtonSoundAction(button)
		if actionPath then
			SoundManager.play(actionPath)
		end
	end)
end

local function captureFadeProps(instance)
	local props = nil

	if instance:IsA("GuiObject") then
		props = props or {}
		props.BackgroundTransparency = instance.BackgroundTransparency
	end
	if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		props = props or {}
		props.TextTransparency = instance.TextTransparency
		props.TextStrokeTransparency = instance.TextStrokeTransparency
	end
	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		props = props or {}
		props.ImageTransparency = instance.ImageTransparency
	end
	if instance:IsA("UIStroke") then
		props = props or {}
		props.Transparency = instance.Transparency
	end

	return props
end

local function applyFadeAlpha(fadeState, alpha)
	for instance, props in pairs(fadeState.originalProps) do
		if instance.Parent == nil then
			continue
		end

		if props.BackgroundTransparency ~= nil and instance:IsA("GuiObject") then
			instance.BackgroundTransparency = props.BackgroundTransparency + ((1 - props.BackgroundTransparency) * alpha)
		end
		if props.TextTransparency ~= nil and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox")) then
			instance.TextTransparency = props.TextTransparency + ((1 - props.TextTransparency) * alpha)
		end
		if props.TextStrokeTransparency ~= nil and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox")) then
			instance.TextStrokeTransparency = props.TextStrokeTransparency + ((1 - props.TextStrokeTransparency) * alpha)
		end
		if props.ImageTransparency ~= nil and (instance:IsA("ImageLabel") or instance:IsA("ImageButton")) then
			instance.ImageTransparency = props.ImageTransparency + ((1 - props.ImageTransparency) * alpha)
		end
		if props.Transparency ~= nil and instance:IsA("UIStroke") then
			instance.Transparency = props.Transparency + ((1 - props.Transparency) * alpha)
		end
	end
end

local function buildFadeState(screenGui)
	local fadeState = {
		originalProps = {},
		driver = Instance.new("NumberValue"),
		tween = nil,
		lastEnabled = screenGui.Enabled,
	}
	fadeState.driver.Value = 0

	local function addInstance(instance)
		local props = captureFadeProps(instance)
		if props then
			fadeState.originalProps[instance] = props
		end
	end

	for _, descendant in ipairs(screenGui:GetDescendants()) do
		addInstance(descendant)
	end

	screenGui.DescendantAdded:Connect(function(descendant)
		addInstance(descendant)
		applyFadeAlpha(fadeState, fadeState.driver.Value)
	end)

	fadeState.driver.Changed:Connect(function()
		applyFadeAlpha(fadeState, fadeState.driver.Value)
	end)

	return fadeState
end

local function stripScripts(root)
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("LocalScript") or descendant:IsA("Script") or descendant:IsA("ModuleScript") then
			descendant:Destroy()
		end
	end
end

local function playGhostFadeOut(sourceScreenGui)
	if not sourceScreenGui or not sourceScreenGui.Parent then
		return
	end

	local ghost = sourceScreenGui:Clone()
	ghost.Name = sourceScreenGui.Name .. "_FadeGhost"
	ghost.Enabled = true
	ghost.ResetOnSpawn = false
	ghost:SetAttribute("NoGuiAnimations", true)
	stripScripts(ghost)
	ghost.Parent = playerGui

	local fadeState = buildFadeState(ghost)
	fadeState.driver.Value = 0

	local fadeTween = tween(fadeState.driver, SCREEN_FADE_TIME, { Value = 1 })
	fadeTween.Completed:Connect(function()
		if ghost and ghost.Parent then
			ghost:Destroy()
		end
		if fadeState.driver then
			fadeState.driver:Destroy()
		end
	end)
end

local function playScreenFade(screenGui, toAlpha, onComplete)
	local fadeState = screenStates[screenGui]
	if not fadeState then
		return
	end

	if fadeState.tween then
		fadeState.tween:Cancel()
		fadeState.tween = nil
	end

	fadeState.tween = tween(fadeState.driver, SCREEN_FADE_TIME, { Value = toAlpha })
	fadeState.tween.Completed:Connect(function(playbackState)
		if playbackState ~= Enum.PlaybackState.Completed then
			return
		end
		if onComplete then
			onComplete()
		end
	end)
end

local function bindScreenGui(screenGui)
	if screenStates[screenGui] then
		return
	end
	if screenGui:GetAttribute("NoGuiAnimations") == true then
		return
	end

	local fadeState = buildFadeState(screenGui)
	screenStates[screenGui] = fadeState

	screenGui:GetPropertyChangedSignal("Enabled"):Connect(function()
		if screenGui.Enabled then
			fadeState.driver.Value = 1
			playScreenFade(screenGui, 0)
		else
			if fadeState.lastEnabled then
				playGhostFadeOut(screenGui)
			end
			if fadeState.tween then
				fadeState.tween:Cancel()
				fadeState.tween = nil
			end
			fadeState.driver.Value = 0
		end
		fadeState.lastEnabled = screenGui.Enabled
	end)

	if screenGui.Enabled then
		fadeState.driver.Value = 1
		playScreenFade(screenGui, 0)
	end
end

local function bindGuiTree(root)
	if root:IsA("ScreenGui") then
		bindScreenGui(root)
	end
	if root:IsA("GuiButton") then
		bindButton(root)
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("ScreenGui") then
			bindScreenGui(descendant)
		elseif descendant:IsA("GuiButton") then
			bindButton(descendant)
		end
	end
end

for _, child in ipairs(playerGui:GetChildren()) do
	bindGuiTree(child)
end

playerGui.ChildAdded:Connect(function(child)
	bindGuiTree(child)
end)

playerGui.DescendantAdded:Connect(function(descendant)
	if descendant:IsA("ScreenGui") then
		bindScreenGui(descendant)
	elseif descendant:IsA("GuiButton") then
		bindButton(descendant)
	end
end)
