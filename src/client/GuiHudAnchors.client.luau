local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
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
local HUD_DEBUG_PLATFORM_ATTRIBUTE = "GuiHudDebugPlatform"

local SECTION_NAMES = { "Bottom", "Right", "Top", "MobileBottomRight" }
local MOBILE_ONLY_ELEMENT_NAMES = { "MobileBottomRight" }

-- AnchorPoint and position-scale per device profile.
-- Each entry: { anchor = Vector2, xScale = number, yScale = number }
local SECTION_LAYOUT = {
	desktop = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0, 0.1),  xScale = 0.6, yScale = 0 },
	},
	console = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0.5, 0),  xScale = 0.43, yScale = 0.1 },
	},
	phone = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0, 0.6),  xScale = 0.68, yScale = 0.15 },
	},
	tablet = {
		Bottom = { anchor = Vector2.new(0.5, 1),  xScale = 0.5, yScale = 1    },
		MobileBottomRight = { anchor = Vector2.new(1, 1), xScale = 1, yScale = 1 },
		Right  = { anchor = Vector2.new(1, 0.5),  xScale = 1,   yScale = 0.5  },
		Top    = { anchor = Vector2.new(0.1, 0.65),  xScale = 0.55, yScale = 0.25 },
	},
}

local boundHuds = setmetatable({}, { __mode = "k" })
local viewportConn = nil
local clampQueuedBySection = setmetatable({}, { __mode = "k" })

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

local function clampNumber(value, minValue, maxValue)
	if value < minValue then
		return minValue
	end
	if value > maxValue then
		return maxValue
	end
	return value
end

local function getSafeViewportBounds(guiObject)
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end

	local viewport = camera.ViewportSize
	local insetTopLeft, insetBottomRight = GuiService:GetGuiInset()
	local screenGui = guiObject:FindFirstAncestorWhichIsA("ScreenGui")
	if screenGui and screenGui.IgnoreGuiInset then
		insetTopLeft = Vector2.new(0, 0)
		insetBottomRight = Vector2.new(0, 0)
	end

	local minX = insetTopLeft.X
	local minY = insetTopLeft.Y
	local maxX = viewport.X - insetBottomRight.X
	local maxY = viewport.Y - insetBottomRight.Y
	return minX, minY, maxX, maxY
end

local function clampSectionInsideViewport(section)
	if not section or not section:IsA("GuiObject") or not section.Parent then
		return
	end

	local minX, minY, maxX, maxY = getSafeViewportBounds(section)
	if not minX then
		return
	end
	local safeMinX = minX
	local safeMinY = minY or 0
	local safeMaxX = maxX or safeMinX
	local safeMaxY = maxY or safeMinY

	local absoluteSize = section.AbsoluteSize
	if absoluteSize.X <= 0 or absoluteSize.Y <= 0 then
		return
	end
	local parentAbsPos = section.Parent.AbsolutePosition
	local parentAbsSize = section.Parent.AbsoluteSize
	if parentAbsSize.X <= 0 or parentAbsSize.Y <= 0 then
		return
	end
	local safeWidth = math.max(1, safeMaxX - safeMinX)
	local safeHeight = math.max(1, safeMaxY - safeMinY)
	local widthRatio = absoluteSize.X / safeWidth
	local heightRatio = absoluteSize.Y / safeHeight
	local anchor = section.AnchorPoint
	local minScaleX = (safeMinX - parentAbsPos.X) / parentAbsSize.X + (anchor.X * widthRatio)
	local maxScaleX = (safeMaxX - parentAbsPos.X) / parentAbsSize.X - ((1 - anchor.X) * widthRatio)
	local minScaleY = (safeMinY - parentAbsPos.Y) / parentAbsSize.Y + (anchor.Y * heightRatio)
	local maxScaleY = (safeMaxY - parentAbsPos.Y) / parentAbsSize.Y - ((1 - anchor.Y) * heightRatio)

	local xScale = section.Position.X.Scale
	local yScale = section.Position.Y.Scale
	local clampedScaleX = clampNumber(xScale, minScaleX, maxScaleX)
	local clampedScaleY = clampNumber(yScale, minScaleY, maxScaleY)
	section.Position = UDim2.fromScale(clampedScaleX, clampedScaleY)
end

local function queueClampSection(section)
	if not section or clampQueuedBySection[section] then
		return
	end
	if section.Name == "Top" then
		return
	end
	clampQueuedBySection[section] = true
	task.defer(function()
		clampQueuedBySection[section] = nil
		clampSectionInsideViewport(section)
	end)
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

local function getPlatformName()
	local ok, platform = pcall(function()
		return UserInputService:GetPlatform()
	end)
	if not ok or platform == nil then
		return "Unknown"
	end
	return tostring(platform)
end

local function getProfileFromPlatform(platformName)
	if platformName == "Enum.Platform.IOS" or platformName == "Enum.Platform.Android" then
		if getViewportMinSide() >= TABLET_MIN_VIEWPORT_SIDE then
			return "tablet"
		end
		return "phone"
	end

	if platformName == "Enum.Platform.XBoxOne"
		or platformName == "Enum.Platform.PS4"
		or platformName == "Enum.Platform.PS5"
		or platformName == "Enum.Platform.XBoxSeriesX"
	then
		return "console"
	end

	if platformName == "Enum.Platform.Windows"
		or platformName == "Enum.Platform.OSX"
		or platformName == "Enum.Platform.UWP"
		or platformName == "Enum.Platform.Linux"
	then
		return "desktop"
	end

	return nil
end

local function getDeviceProfile()
	local overrideProfile = playerGui:GetAttribute(PROFILE_OVERRIDE_ATTRIBUTE)
	if typeof(overrideProfile) == "string" then
		local normalized = string.lower(overrideProfile)
		if SECTION_LAYOUT[normalized] then
			return normalized
		end
	end

	local platformProfile = getProfileFromPlatform(getPlatformName())
	if platformProfile then
		return platformProfile
	end

	if UserInputService.GamepadEnabled and not UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "console"
	end

	if UserInputService.TouchEnabled then
		if getViewportMinSide() >= TABLET_MIN_VIEWPORT_SIDE then
			return "tablet"
		end
		return "phone"
	end

	if FORCE_DESKTOP_PROFILE_IN_STUDIO and RunService:IsStudio()
		and not UserInputService.GamepadEnabled then
		return "desktop"
	end

	return "desktop"
end

local function pushHudDebugEvent(reason, profileName, guiHud)
	local resolvedProfile = profileName or getDeviceProfile()
	local mobileSection = guiHud and guiHud:FindFirstChild("MobileBottomRight", true)
	local mobileVisible = mobileSection and mobileSection:IsA("GuiObject") and mobileSection.Visible or false
	local viewportText = getViewportSizeText()
	local inputSummary = getInputSummary()
	local platformText = getPlatformName()
	local overrideProfile = playerGui:GetAttribute(PROFILE_OVERRIDE_ATTRIBUTE)
	local overrideText = typeof(overrideProfile) == "string" and string.lower(overrideProfile) or "none"
	local summary = string.format(
		"reason=%s profile=%s platform=%s viewport=%s mobileVisible=%s override=%s %s",
		tostring(reason or "refresh"),
		resolvedProfile,
		platformText,
		viewportText,
		tostring(mobileVisible),
		overrideText,
		inputSummary
	)

	playerGui:SetAttribute(HUD_DEBUG_PROFILE_ATTRIBUTE, resolvedProfile)
	playerGui:SetAttribute(HUD_DEBUG_PLATFORM_ATTRIBUTE, platformText)
	playerGui:SetAttribute(HUD_DEBUG_VIEWPORT_ATTRIBUTE, viewportText)
	playerGui:SetAttribute(HUD_DEBUG_INPUT_ATTRIBUTE, inputSummary)
	playerGui:SetAttribute(HUD_DEBUG_SUMMARY_ATTRIBUTE, summary)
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

	section.AnchorPoint = layout.anchor
	section.Position = UDim2.fromScale(layout.xScale, layout.yScale)
	queueClampSection(section)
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
