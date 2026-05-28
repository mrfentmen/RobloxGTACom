local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local TABLET_MIN_VIEWPORT_SIDE = 900
local PROFILE_OVERRIDE_ATTRIBUTE = "GuiHudProfileOverride"
local FORCE_DESKTOP_PROFILE_IN_STUDIO = true
local HUD_DEBUG_SUMMARY_ATTRIBUTE = "GuiHudDebugSummary"
local HUD_DEBUG_PROFILE_ATTRIBUTE = "GuiHudDebugProfile"
local HUD_DEBUG_VIEWPORT_ATTRIBUTE = "GuiHudDebugViewport"
local HUD_DEBUG_INPUT_ATTRIBUTE = "GuiHudDebugInput"

local SECTION_NAMES = { "Bottom", "Right", "Top", "MobileBottomRight" }
local MOBILE_ONLY_ELEMENT_NAMES = { "MobileBottomRight" }

-- AnchorPoint and position-scale per device profile.
-- Each entry: { anchor = Vector2, xScale = number, yScale = number }
local SECTION_LAYOUT = {
	desktop = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0.5, 0.15),  xScale = 0.5, yScale = 0 },
	},
	console = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0.5, 0),  xScale = 0.43, yScale = 0.1 },
	},
	phone = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(0.95, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0.5, 0.65),  xScale = 0.5, yScale = 0.15 },
	},
	tablet = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0.5, 0.65),  xScale = 0.55, yScale = 0.25 },
	},
}

local PROFILE_SECTION_OFFSETS = {
	desktop = {
		Bottom = Vector2.new(0, 0),
		MobileBottomRight = Vector2.new(0, 0),
		Right = Vector2.new(0, 0),
		Top = Vector2.new(400, 0),
	},
	console = {
		Bottom = Vector2.new(0, 0),
		MobileBottomRight = Vector2.new(0, 0),
		Right = Vector2.new(0, 0),
		Top = Vector2.new(0, 0),
	},
	phone = {
		Bottom = Vector2.new(0, 0),
		MobileBottomRight = Vector2.new(0, 0),
		Right = Vector2.new(0, 0),
		Top = Vector2.new(250, 0),
	},
	tablet = {
		Bottom = Vector2.new(0, 0),
		MobileBottomRight = Vector2.new(0, 0),
		Right = Vector2.new(0, 0),
		Top = Vector2.new(220, 0),
	},
}


local baseOffsetsBySection = setmetatable({}, { __mode = "k" })
local boundHuds = setmetatable({}, { __mode = "k" })
local viewportConn = nil

local function isMobileProfile(profileName)
	return profileName == "phone" or profileName == "tablet"
end

local function isSectionName(name)
	for _, sectionName in ipairs(SECTION_NAMES) do
		if sectionName == name then
			return true
		end
	end
	return false
end

local function getViewportMinSide()
	local camera = Workspace.CurrentCamera
	if not camera then
		return 0
	end

	local viewport = camera.ViewportSize
	return math.min(viewport.X, viewport.Y)
end

local function getViewportSizeText()
	local camera = Workspace.CurrentCamera
	if not camera then
		return "0x0"
	end

	local viewport = camera.ViewportSize
	return string.format("%dx%d", viewport.X, viewport.Y)
end

local function getInputSummary()
	return string.format(
		"touch=%s keyboard=%s gamepad=%s studio=%s",
		tostring(UserInputService.TouchEnabled),
		tostring(UserInputService.KeyboardEnabled),
		tostring(UserInputService.GamepadEnabled),
		tostring(RunService:IsStudio())
	)
end

local function getDeviceProfile()
	local overrideProfile = playerGui:GetAttribute(PROFILE_OVERRIDE_ATTRIBUTE)
	if typeof(overrideProfile) == "string" then
		local normalized = string.lower(overrideProfile)
		if PROFILE_SECTION_OFFSETS[normalized] then
			return normalized
		end
	end

	if FORCE_DESKTOP_PROFILE_IN_STUDIO and RunService:IsStudio()
		and not UserInputService.TouchEnabled
		and not UserInputService.GamepadEnabled then
		return "desktop"
	end

	if UserInputService.GamepadEnabled and not UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "console"
	end

	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		if getViewportMinSide() >= TABLET_MIN_VIEWPORT_SIDE then
			return "tablet"
		end
		return "phone"
	end

	return "desktop"
end

local function pushHudDebugEvent(reason, profileName, guiHud)
	local resolvedProfile = profileName or getDeviceProfile()
	local mobileSection = guiHud and guiHud:FindFirstChild("MobileBottomRight", true)
	local mobileVisible = mobileSection and mobileSection:IsA("GuiObject") and mobileSection.Visible or false
	local viewportText = getViewportSizeText()
	local inputSummary = getInputSummary()
	local overrideProfile = playerGui:GetAttribute(PROFILE_OVERRIDE_ATTRIBUTE)
	local overrideText = typeof(overrideProfile) == "string" and string.lower(overrideProfile) or "none"
	local summary = string.format(
		"reason=%s profile=%s viewport=%s mobileVisible=%s override=%s %s",
		tostring(reason or "refresh"),
		resolvedProfile,
		viewportText,
		tostring(mobileVisible),
		overrideText,
		inputSummary
	)

	playerGui:SetAttribute(HUD_DEBUG_PROFILE_ATTRIBUTE, resolvedProfile)
	playerGui:SetAttribute(HUD_DEBUG_VIEWPORT_ATTRIBUTE, viewportText)
	playerGui:SetAttribute(HUD_DEBUG_INPUT_ATTRIBUTE, inputSummary)
	playerGui:SetAttribute(HUD_DEBUG_SUMMARY_ATTRIBUTE, summary)
end

local function getProfileOffset(sectionName, profileName)
	local resolvedProfile = profileName or getDeviceProfile()
	local profileOffsets = PROFILE_SECTION_OFFSETS[resolvedProfile] or PROFILE_SECTION_OFFSETS.desktop
	return profileOffsets[sectionName] or Vector2.new(0, 0)
end

local function getSectionLayout(sectionName, profileName)
	local resolvedProfile = profileName or getDeviceProfile()
	local profileLayout = SECTION_LAYOUT[resolvedProfile] or SECTION_LAYOUT.desktop
	return profileLayout[sectionName]
end

local function findHudSection(guiHud, sectionName)
	if not guiHud then
		return nil
	end
	return guiHud:FindFirstChild(sectionName, true)
end

local function applySectionAnchor(sectionName, section, profileName)
	if not section or not section:IsA("GuiObject") then
		return
	end

	local layout = getSectionLayout(sectionName, profileName)
	if not layout then
		return
	end

	local baseOffsets = baseOffsetsBySection[section]
	if not baseOffsets then
		baseOffsets = Vector2.new(section.Position.X.Offset, section.Position.Y.Offset)
		baseOffsetsBySection[section] = baseOffsets
	end

	local profileOffset = getProfileOffset(sectionName, profileName)
	local xOffset = baseOffsets.X + profileOffset.X
	local yOffset = baseOffsets.Y + profileOffset.Y

	section.AnchorPoint = layout.anchor
	section.Position = UDim2.new(layout.xScale, xOffset, layout.yScale, yOffset)
end

local function applyProfileVisibility(guiHud, profileName)
	if not guiHud then
		return
	end

	local showMobileOnly = isMobileProfile(profileName)
	for _, elementName in ipairs(MOBILE_ONLY_ELEMENT_NAMES) do
		local element = guiHud:FindFirstChild(elementName, true)
		if element and element:IsA("GuiObject") then
			element.Visible = showMobileOnly
		end
	end
end

local function applyHudAnchors(guiHud)
	if not guiHud then
		return
	end

	local profileName = getDeviceProfile()
	for _, sectionName in ipairs(SECTION_NAMES) do
		applySectionAnchor(sectionName, findHudSection(guiHud, sectionName), profileName)
	end
	applyProfileVisibility(guiHud, profileName)
	pushHudDebugEvent("applyHudAnchors", profileName, guiHud)
end

local function refreshAllHudAnchors()
	for _, child in ipairs(playerGui:GetChildren()) do
		if child.Name == "GUIHUD" and child:IsA("ScreenGui") then
			applyHudAnchors(child)
		end
	end
end

local function bindViewportChangeListener()
	if viewportConn then
		viewportConn:Disconnect()
		viewportConn = nil
	end

	local camera = Workspace.CurrentCamera
	if camera then
		viewportConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			refreshAllHudAnchors()
		end)
	end
end

local function bindGuiHud(guiHud)
	if not guiHud or not guiHud:IsA("ScreenGui") then
		return
	end

	if boundHuds[guiHud] then
		applyHudAnchors(guiHud)
		return
	end
	boundHuds[guiHud] = true

	applyHudAnchors(guiHud)

	guiHud.ChildAdded:Connect(function(child)
		if isSectionName(child.Name) or child.Name == "MobileBottomRight" then
			applyHudAnchors(guiHud)
		end
	end)
end

local existing = playerGui:FindFirstChild("GUIHUD")
if existing then
	bindGuiHud(existing)
end

playerGui.ChildAdded:Connect(function(child)
	if child.Name == "GUIHUD" and child:IsA("ScreenGui") then
		bindGuiHud(child)
	end
end)

UserInputService.LastInputTypeChanged:Connect(function()
	refreshAllHudAnchors()
end)

playerGui:GetAttributeChangedSignal(PROFILE_OVERRIDE_ATTRIBUTE):Connect(function()
	refreshAllHudAnchors()
end)

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	bindViewportChangeListener()
	refreshAllHudAnchors()
end)

bindViewportChangeListener()
