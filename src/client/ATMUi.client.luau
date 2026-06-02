local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)
local SoundManager = require(ReplicatedStorage.Shared.SoundManager)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local actionRemote = remoteFolder:WaitForChild(MoneyRemotes.Action)
local updatedRemote = remoteFolder:WaitForChild(MoneyRemotes.Updated)
local atmOpenedRemote = remoteFolder:WaitForChild(MoneyRemotes.ATMOpened)
local noticeRemote = remoteFolder:WaitForChild(MoneyRemotes.Notice)

local refs = {
	atmGui = nil,
	bankHome = nil,
	depositPage = nil,
	withdrawPage = nil,
	hackPromptPage = nil,
	closeButton = nil,
	backButton = nil,
	depositStartButton = nil,
	depositBackButton = nil,
	depositMoneyButton = nil,
	depositValueAmount = nil,
	depositSlider = nil,
	depositHandle = nil,
	depositSliderAmount = nil,
	withdrawStartButton = nil,
	withdrawBackButton = nil,
	withdrawMoneyButton = nil,
	withdrawValueAmount = nil,
	withdrawHandle = nil,
	withdrawSlider = nil,
	withdrawSliderAmount = nil,
	hackStartButton = nil,
	hackPromptStart = nil,
	hackCode = nil,
	bankValueAmount = nil,
	cashValueAmount = nil,
	blockAccess = nil,
	responseLabel = nil,
	statusLabel = nil,
}

-- Set to false to silence ATM hack debug logs without deleting them
local DEBUG_HACK = false
local function hackLog(...)
	if DEBUG_HACK then
		print("[ATMHackFlow]", ...)
	end
end

local noticeToken = 0
local blockAccessToken = 0
local hackIntroToken = 0
local canHackCurrentATM = false
local isHackReadyCurrentATM = false
local hackUnavailableReason = "This ATM cannot be hacked"
local hackDebugInfo = ""
local isAtmOpen = false
local uiConnections = {}
local currentWalletMoney = 0
local currentBankMoney = 0
local depositSliderFraction = 0.5
local depositSliderInitialized = false
local depositSliderUsesFallback = false
local isDraggingDepositSlider = false
local withdrawSliderFraction = 0.5
local withdrawSliderInitialized = false
local withdrawSliderUsesFallback = false
local isDraggingWithdrawSlider = false
local EDGE_SNAP_EPSILON = 0.03
local BLOCK_ACCESS_ZINDEX_BASE = 100
local BLOCK_ACCESS_DISPLAY_ORDER_TOP = 2000
local blockAccessPreviousDisplayOrder = nil

local function disconnectUiConnections()
	for _, conn in ipairs(uiConnections) do
		conn:Disconnect()
	end
	table.clear(uiConnections)
end

local function withCommas(numberValue)
	local valueText = tostring(math.max(0, math.floor(numberValue or 0)))
	while true do
		local nextText, count = string.gsub(valueText, "^(%-?%d+)(%d%d%d)", "%1,%2")
		valueText = nextText
		if count == 0 then
			break
		end
	end
	return valueText
end

local function findTaggedInPlayerGui(tagName)
	for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
		if instance:IsDescendantOf(playerGui) then
			return instance
		end
	end
	return nil
end

local function findDescendantByName(parent, name)
	if not parent then
		return nil
	end

	for _, desc in ipairs(parent:GetDescendants()) do
		if desc.Name == name then
			return desc
		end
	end

	return nil
end

local function findInATM(tagName, fallbackName)
	if refs.atmGui then
		for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
			if tagged == refs.atmGui or tagged:IsDescendantOf(refs.atmGui) then
				return tagged
			end
		end
	end

	local tagged = findTaggedInPlayerGui(tagName)
	if tagged then
		return tagged
	end
	if fallbackName and refs.atmGui then
		return findDescendantByName(refs.atmGui, fallbackName)
	end
	return nil
end

local function findHandleForDepositSlider()
	if refs.depositSlider then
		local bySliderName = findDescendantByName(refs.depositSlider, "Slider")
		if bySliderName and bySliderName:IsA("GuiObject") then
			return bySliderName
		end

		local byName = findDescendantByName(refs.depositSlider, "Handle")
		if byName then
			return byName
		end

		for _, tagged in ipairs(CollectionService:GetTagged("Handle")) do
			if tagged:IsDescendantOf(refs.depositSlider) then
				return tagged
			end
		end
	end

	local fallback = findInATM("Handle", "Slider")
	if fallback and fallback:IsA("GuiObject") then
		return fallback
	end

	return nil
end

local function findSliderAmountForDepositSlider()
	if refs.depositSlider then
		local byValueBG = findDescendantByName(refs.depositSlider, "ValueBG")
		if byValueBG and byValueBG:IsA("GuiObject") then
			return byValueBG
		end

		local byName = findDescendantByName(refs.depositSlider, "SliderAmount")
		if byName then
			return byName
		end

		for _, tagged in ipairs(CollectionService:GetTagged("SliderAmount")) do
			if tagged:IsDescendantOf(refs.depositSlider) then
				return tagged
			end
		end
	end

	return nil
end

local function findTaggedHandleInDepositPage()
	if not refs.depositPage then
		return nil
	end

	for _, tagged in ipairs(CollectionService:GetTagged("Handle")) do
		if tagged:IsDescendantOf(refs.depositPage) and tagged:IsA("GuiObject") then
			return tagged
		end
	end

	local byName = findDescendantByName(refs.depositPage, "Slider")
	if byName and byName:IsA("GuiObject") then
		return byName
	end

	return nil
end

local function setRootOpen(isOpen)
	if not refs.atmGui then
		return
	end

	if refs.atmGui:IsA("ScreenGui") then
		refs.atmGui.Enabled = isOpen
	elseif refs.atmGui:IsA("GuiObject") then
		refs.atmGui.Visible = isOpen
		local ancestor = refs.atmGui.Parent
		while ancestor do
			if ancestor:IsA("ScreenGui") then
				ancestor.Enabled = isOpen
				break
			end
			ancestor = ancestor.Parent
		end
	end
end

local function getAncestorScreenGui(instance)
	local current = instance
	while current do
		if current:IsA("ScreenGui") then
			return current
		end
		current = current.Parent
	end
	return nil
end

local function raiseGuiTreeZIndex(rootGui, baseZIndex)
	if not rootGui or not rootGui:IsA("GuiObject") then
		return
	end

	rootGui.ZIndex = math.max(rootGui.ZIndex, baseZIndex)
	for _, descendant in ipairs(rootGui:GetDescendants()) do
		if descendant:IsA("GuiObject") then
			descendant.ZIndex = math.max(descendant.ZIndex, baseZIndex + 1)
		end
	end
end

local function elevateBlockAccessOverlay()
	if refs.blockAccess and refs.blockAccess:IsA("GuiObject") then
		raiseGuiTreeZIndex(refs.blockAccess, BLOCK_ACCESS_ZINDEX_BASE)
	end
	if refs.responseLabel and refs.responseLabel:IsA("GuiObject") then
		refs.responseLabel.ZIndex = math.max(refs.responseLabel.ZIndex, BLOCK_ACCESS_ZINDEX_BASE + 2)
	end
end

local function setBlockAccessTopLayer(isEnabled)
	local overlayScreenGui = getAncestorScreenGui(refs.blockAccess)
	if not overlayScreenGui then
		return
	end

	if isEnabled then
		if blockAccessPreviousDisplayOrder == nil then
			blockAccessPreviousDisplayOrder = overlayScreenGui.DisplayOrder
		end
		overlayScreenGui.DisplayOrder = math.max(overlayScreenGui.DisplayOrder, BLOCK_ACCESS_DISPLAY_ORDER_TOP)
		return
	end

	if blockAccessPreviousDisplayOrder ~= nil then
		overlayScreenGui.DisplayOrder = blockAccessPreviousDisplayOrder
		blockAccessPreviousDisplayOrder = nil
	end
end

local function isFailureMessage(text)
	if typeof(text) ~= "string" then
		return false
	end

	local lowered = string.lower(text)
	return string.find(lowered, "failed", 1, true) ~= nil
		or string.find(lowered, "cannot", 1, true) ~= nil
		or string.find(lowered, "can't", 1, true) ~= nil
		or string.find(lowered, "denied", 1, true) ~= nil
		or string.find(lowered, "missing", 1, true) ~= nil
		or string.find(lowered, "need ", 1, true) ~= nil
		or string.find(lowered, "not ready", 1, true) ~= nil
		or string.find(lowered, "stay near", 1, true) ~= nil
		or string.find(lowered, "use atm prompt first", 1, true) ~= nil
		or string.find(lowered, "select an amount above", 1, true) ~= nil
end

local function shouldSuppressBlockAccessFlash(text)
	if typeof(text) ~= "string" then
		return false
	end

	local lowered = string.lower(text)
	return string.find(lowered, "hack successful", 1, true) ~= nil
		or string.find(lowered, "hack sequence started", 1, true) ~= nil
		or string.find(lowered, "atm hacked", 1, true) ~= nil
		or string.find(lowered, "access granted", 1, true) ~= nil
end

local function setStatus(text, isFailure)
	if refs.statusLabel and refs.statusLabel:IsA("TextLabel") then
		refs.statusLabel.Text = text
		refs.statusLabel.TextColor3 = isFailure and Color3.fromRGB(255, 161, 161) or Color3.fromRGB(170, 222, 178)
		refs.statusLabel.TextTransparency = 0
	end

	if refs.responseLabel and (refs.responseLabel:IsA("TextLabel") or refs.responseLabel:IsA("TextButton") or refs.responseLabel:IsA("TextBox")) then
		refs.responseLabel.Text = text
		refs.responseLabel.TextTransparency = 0
	end

	local shouldFlashBlockAccess = isFailure and not shouldSuppressBlockAccessFlash(text)

	blockAccessToken += 1
	local token = blockAccessToken
	if refs.blockAccess and refs.blockAccess:IsA("GuiObject") then
		elevateBlockAccessOverlay()
		if not shouldFlashBlockAccess then
			refs.blockAccess.Visible = false
			setBlockAccessTopLayer(false)
			return
		end
		setBlockAccessTopLayer(true)

		task.spawn(function()
			if token ~= blockAccessToken or not refs.blockAccess or not refs.blockAccess:IsA("GuiObject") then
				return
			end
			refs.blockAccess.Visible = true
		end)

		task.delay(5, function()
			if token ~= blockAccessToken or not refs.blockAccess or not refs.blockAccess:IsA("GuiObject") then
				return
			end
			refs.blockAccess.Visible = false
			setBlockAccessTopLayer(false)
		end)
	end
end

local function setHackPromptStartVisible(isVisible)
	if refs.hackPromptStart and refs.hackPromptStart:IsA("GuiObject") then
		refs.hackPromptStart.Visible = isVisible
	end
end

local function setHackCodeText(text)
	if refs.hackCode and (refs.hackCode:IsA("TextLabel") or refs.hackCode:IsA("TextButton") or refs.hackCode:IsA("TextBox")) then
		refs.hackCode.Text = text
	end
	if refs.hackCode and refs.hackCode:IsA("GuiObject") then
		refs.hackCode.Visible = true
	end
end

local function setHackCodeVisible(isVisible)
	if refs.hackCode and refs.hackCode:IsA("GuiObject") then
		refs.hackCode.Visible = isVisible
	end
end

local function resetHackPromptState()
	hackIntroToken += 1
	setHackPromptStartVisible(true)
	setHackCodeText("")
	setHackCodeVisible(false)
end

local function getDepositAmountFromFraction()
	return math.floor(math.max(0, currentWalletMoney) * depositSliderFraction + 0.5)
end

local function refreshDepositPreview()
	if refs.depositValueAmount and refs.depositValueAmount:IsA("TextLabel") then
		refs.depositValueAmount.Text = "$" .. withCommas(getDepositAmountFromFraction())
	end
end

local function pointInsideGuiObject(guiObject, screenX, screenY)
	if not guiObject or not guiObject:IsA("GuiObject") then
		return false
	end

	local pos = guiObject.AbsolutePosition
	local size = guiObject.AbsoluteSize
	return screenX >= pos.X
		and screenX <= (pos.X + size.X)
		and screenY >= pos.Y
		and screenY <= (pos.Y + size.Y)
end

local function isPointerOverDepositSlider()
	if not refs.depositPage or not refs.depositPage:IsA("GuiObject") or not refs.depositPage.Visible then
		return false
	end

	local pointerPos = UserInputService:GetMouseLocation()
	if refs.depositHandle and refs.depositHandle:IsA("GuiObject") and pointInsideGuiObject(refs.depositHandle, pointerPos.X, pointerPos.Y) then
		return true
	end

	if refs.depositSlider and refs.depositSlider:IsA("GuiObject") and pointInsideGuiObject(refs.depositSlider, pointerPos.X, pointerPos.Y) then
		return true
	end

	return false
end

local function getFractionFromHandle()
	if not refs.depositSlider or not refs.depositSlider:IsA("GuiObject") then
		return nil
	end
	if not refs.depositHandle or not refs.depositHandle:IsA("GuiObject") then
		return nil
	end

	local sliderLeft = refs.depositSlider.AbsolutePosition.X
	local sliderWidth = refs.depositSlider.AbsoluteSize.X
	local handleLeft = refs.depositHandle.AbsolutePosition.X
	local handleWidth = refs.depositHandle.AbsoluteSize.X
	if sliderWidth <= 1 or handleWidth <= 0 then
		return nil
	end

	local travelWidth = math.max(1, sliderWidth - handleWidth)
	local fraction = math.clamp((handleLeft - sliderLeft) / travelWidth, 0, 1)
	if fraction <= EDGE_SNAP_EPSILON then
		return 0
	end
	if fraction >= (1 - EDGE_SNAP_EPSILON) then
		return 1
	end
	return fraction
end

local function getFractionFromSliderAmount()
	if refs.depositSliderAmount and refs.depositSliderAmount:IsA("GuiObject") then
		return math.clamp(refs.depositSliderAmount.Size.X.Scale, 0, 1)
	end
	return nil
end

local function getActiveDepositFraction()
	-- Handle movement is the most reliable live signal; fill bars are often static.
	return getFractionFromHandle() or getFractionFromSliderAmount()
end

local function getFractionFromPointer()
	if not refs.depositSlider or not refs.depositSlider:IsA("GuiObject") then
		return nil
	end

	local mousePos = UserInputService:GetMouseLocation()
	local sliderLeft = refs.depositSlider.AbsolutePosition.X
	local sliderWidth = math.max(1, refs.depositSlider.AbsoluteSize.X)
	local fraction = math.clamp((mousePos.X - sliderLeft) / sliderWidth, 0, 1)
	if fraction <= EDGE_SNAP_EPSILON then
		return 0
	end
	if fraction >= (1 - EDGE_SNAP_EPSILON) then
		return 1
	end
	return fraction
end

local function applyManualDepositVisual(fraction)
	-- Only mutate elements when the deposit page is actually on screen
	if not refs.depositPage or not refs.depositPage:IsA("GuiObject") or not refs.depositPage.Visible then
		return
	end
	if refs.depositHandle and refs.depositHandle:IsA("GuiObject") then
		local y = refs.depositHandle.Position.Y
		refs.depositHandle.Position = UDim2.new(fraction, 0, y.Scale, y.Offset)
	end

	if refs.depositSliderAmount and refs.depositSliderAmount:IsA("GuiObject") then
		local bar = refs.depositSliderAmount
		bar.AnchorPoint = Vector2.new(0, bar.AnchorPoint.Y)
		bar.Position = UDim2.new(0, 0, bar.Position.Y.Scale, bar.Position.Y.Offset)
		bar.Size = UDim2.new(fraction, 0, bar.Size.Y.Scale, bar.Size.Y.Offset)
	end
end

local function syncDepositFractionToPointer()
	local fraction = getFractionFromPointer()
	if not fraction then
		return
	end

	if math.abs(fraction - depositSliderFraction) >= 0.001 then
		depositSliderFraction = fraction
		if depositSliderUsesFallback then
			applyManualDepositVisual(fraction)
		end
		refreshDepositPreview()
	end
end

-- ─── Withdraw slider helpers ───────────────────────────────────────────────

local function findTaggedHandleInWithdrawPage()
	if not refs.withdrawPage then
		return nil
	end

	for _, tagged in ipairs(CollectionService:GetTagged("Handle")) do
		if tagged:IsDescendantOf(refs.withdrawPage) and tagged:IsA("GuiObject") then
			return tagged
		end
	end

	local byName = findDescendantByName(refs.withdrawPage, "Slider")
	if byName and byName:IsA("GuiObject") then
		return byName
	end

	return nil
end

local function findHandleForWithdrawSlider()
	if refs.withdrawSlider then
		local bySliderName = findDescendantByName(refs.withdrawSlider, "Slider")
		if bySliderName and bySliderName:IsA("GuiObject") then
			return bySliderName
		end

		local byName = findDescendantByName(refs.withdrawSlider, "Handle")
		if byName then
			return byName
		end

		for _, tagged in ipairs(CollectionService:GetTagged("Handle")) do
			if tagged:IsDescendantOf(refs.withdrawSlider) then
				return tagged
			end
		end
	end

	return nil
end

local function findSliderAmountForWithdrawSlider()
	if refs.withdrawSlider then
		local byValueBG = findDescendantByName(refs.withdrawSlider, "ValueBG")
		if byValueBG and byValueBG:IsA("GuiObject") then
			return byValueBG
		end

		local byName = findDescendantByName(refs.withdrawSlider, "SliderAmount")
		if byName then
			return byName
		end

		for _, tagged in ipairs(CollectionService:GetTagged("SliderAmount")) do
			if tagged:IsDescendantOf(refs.withdrawSlider) then
				return tagged
			end
		end
	end

	return nil
end

local function getWithdrawAmountFromFraction()
	return math.floor(math.max(0, currentBankMoney) * withdrawSliderFraction + 0.5)
end

local function refreshWithdrawPreview()
	if refs.withdrawValueAmount and refs.withdrawValueAmount:IsA("TextLabel") then
		refs.withdrawValueAmount.Text = "$" .. withCommas(getWithdrawAmountFromFraction())
	end
end

local function isPointerOverWithdrawSlider()
	if not refs.withdrawPage or not refs.withdrawPage:IsA("GuiObject") or not refs.withdrawPage.Visible then
		return false
	end

	local pointerPos = UserInputService:GetMouseLocation()
	if refs.withdrawHandle and refs.withdrawHandle:IsA("GuiObject") and pointInsideGuiObject(refs.withdrawHandle, pointerPos.X, pointerPos.Y) then
		return true
	end

	if refs.withdrawSlider and refs.withdrawSlider:IsA("GuiObject") and pointInsideGuiObject(refs.withdrawSlider, pointerPos.X, pointerPos.Y) then
		return true
	end

	return false
end

local function getFractionFromWithdrawHandle()
	if not refs.withdrawSlider or not refs.withdrawSlider:IsA("GuiObject") then
		return nil
	end
	if not refs.withdrawHandle or not refs.withdrawHandle:IsA("GuiObject") then
		return nil
	end

	local sliderLeft = refs.withdrawSlider.AbsolutePosition.X
	local sliderWidth = refs.withdrawSlider.AbsoluteSize.X
	local handleLeft = refs.withdrawHandle.AbsolutePosition.X
	local handleWidth = refs.withdrawHandle.AbsoluteSize.X
	if sliderWidth <= 1 or handleWidth <= 0 then
		return nil
	end

	local travelWidth = math.max(1, sliderWidth - handleWidth)
	local fraction = math.clamp((handleLeft - sliderLeft) / travelWidth, 0, 1)
	if fraction <= EDGE_SNAP_EPSILON then
		return 0
	end
	if fraction >= (1 - EDGE_SNAP_EPSILON) then
		return 1
	end
	return fraction
end

local function getFractionFromWithdrawSliderAmount()
	if refs.withdrawSliderAmount and refs.withdrawSliderAmount:IsA("GuiObject") then
		return math.clamp(refs.withdrawSliderAmount.Size.X.Scale, 0, 1)
	end
	return nil
end

local function getActiveWithdrawFraction()
	return getFractionFromWithdrawHandle() or getFractionFromWithdrawSliderAmount()
end

local function getFractionFromWithdrawPointer()
	if not refs.withdrawSlider or not refs.withdrawSlider:IsA("GuiObject") then
		return nil
	end

	local mousePos = UserInputService:GetMouseLocation()
	local sliderLeft = refs.withdrawSlider.AbsolutePosition.X
	local sliderWidth = math.max(1, refs.withdrawSlider.AbsoluteSize.X)
	local fraction = math.clamp((mousePos.X - sliderLeft) / sliderWidth, 0, 1)
	if fraction <= EDGE_SNAP_EPSILON then
		return 0
	end
	if fraction >= (1 - EDGE_SNAP_EPSILON) then
		return 1
	end
	return fraction
end

local function applyManualWithdrawVisual(fraction)
	-- Only mutate elements when the withdraw page is actually on screen
	if not refs.withdrawPage or not refs.withdrawPage:IsA("GuiObject") or not refs.withdrawPage.Visible then
		return
	end
	if refs.withdrawHandle and refs.withdrawHandle:IsA("GuiObject") then
		local y = refs.withdrawHandle.Position.Y
		refs.withdrawHandle.Position = UDim2.new(fraction, 0, y.Scale, y.Offset)
	end

	if refs.withdrawSliderAmount and refs.withdrawSliderAmount:IsA("GuiObject") then
		local bar = refs.withdrawSliderAmount
		bar.AnchorPoint = Vector2.new(0, bar.AnchorPoint.Y)
		bar.Position = UDim2.new(0, 0, bar.Position.Y.Scale, bar.Position.Y.Offset)
		bar.Size = UDim2.new(fraction, 0, bar.Size.Y.Scale, bar.Size.Y.Offset)
	end
end

local function syncWithdrawFractionToPointer()
	local fraction = getFractionFromWithdrawPointer()
	if not fraction then
		return
	end

	if math.abs(fraction - withdrawSliderFraction) >= 0.001 then
		withdrawSliderFraction = fraction
		if withdrawSliderUsesFallback then
			applyManualWithdrawVisual(fraction)
		end
		refreshWithdrawPreview()
	end
end

local function createWithdrawSlider()
	if not refs.withdrawSlider or not refs.withdrawSlider:IsA("GuiObject") then
		refs.withdrawHandle = findTaggedHandleInWithdrawPage()
		if refs.withdrawHandle and refs.withdrawHandle.Parent and refs.withdrawHandle.Parent:IsA("GuiObject") then
			refs.withdrawSlider = refs.withdrawHandle.Parent
		else
			return
		end
	end

	refs.withdrawHandle = findTaggedHandleInWithdrawPage() or findHandleForWithdrawSlider()

	if withdrawSliderInitialized then
		refs.withdrawHandle = findTaggedHandleInWithdrawPage() or findHandleForWithdrawSlider()
		refs.withdrawSliderAmount = findSliderAmountForWithdrawSlider()
		withdrawSliderFraction = getActiveWithdrawFraction() or withdrawSliderFraction
		if withdrawSliderUsesFallback then
			applyManualWithdrawVisual(withdrawSliderFraction)
		end
		refreshWithdrawPreview()
		return
	end

	withdrawSliderInitialized = true
	withdrawSliderUsesFallback = true
	refs.withdrawHandle = findTaggedHandleInWithdrawPage() or findHandleForWithdrawSlider()
	refs.withdrawSliderAmount = findSliderAmountForWithdrawSlider()

	withdrawSliderFraction = getActiveWithdrawFraction()
	if withdrawSliderFraction == nil then
		withdrawSliderFraction = 0.5
	end
	applyManualWithdrawVisual(withdrawSliderFraction)
	refreshWithdrawPreview()
end

-- ───────────────────────────────────────────────────────────────────────────

local function createDepositSlider()
	if not refs.depositSlider or not refs.depositSlider:IsA("GuiObject") then
		refs.depositHandle = findTaggedHandleInDepositPage()
		if refs.depositHandle and refs.depositHandle.Parent and refs.depositHandle.Parent:IsA("GuiObject") then
			refs.depositSlider = refs.depositHandle.Parent
		else
			return
		end
	end

	refs.depositHandle = findTaggedHandleInDepositPage() or findHandleForDepositSlider()

	if depositSliderInitialized then
		refs.depositHandle = findTaggedHandleInDepositPage() or findHandleForDepositSlider()
		refs.depositSliderAmount = findSliderAmountForDepositSlider()
		depositSliderFraction = getActiveDepositFraction() or depositSliderFraction
		if depositSliderUsesFallback then
			applyManualDepositVisual(depositSliderFraction)
		end
		refreshDepositPreview()
		return
	end

	-- SliderScript already exists inside AmountSlider in Studio. Re-initializing SliderLib
	-- here causes line-106 failures, so ATMUi only tracks/updates value and visuals.
	depositSliderInitialized = true
	depositSliderUsesFallback = true
	refs.depositHandle = findTaggedHandleInDepositPage() or findHandleForDepositSlider()
	refs.depositSliderAmount = findSliderAmountForDepositSlider()

	depositSliderFraction = getActiveDepositFraction()
	if depositSliderFraction == nil then
		depositSliderFraction = 0.5
	end
	applyManualDepositVisual(depositSliderFraction)
	refreshDepositPreview()
end

local function hideAllPages()
	local pages = { refs.bankHome, refs.depositPage, refs.withdrawPage, refs.hackPromptPage }
	for _, page in ipairs(pages) do
		if page and page:IsA("GuiObject") then
			page.Visible = false
		end
	end
end

local function setBackButtonVisible(isVisible)
	if refs.backButton and refs.backButton:IsA("GuiObject") then
		refs.backButton.Visible = isVisible
	end
end

local function showPage(page)
	hideAllPages()
	if page and page:IsA("GuiObject") then
		page.Visible = true
	end
end

local function isPointerOverHackNavigation(screenX, screenY)
	return (refs.closeButton and refs.closeButton:IsA("GuiObject") and pointInsideGuiObject(refs.closeButton, screenX, screenY))
		or (refs.backButton and refs.backButton:IsA("GuiObject") and pointInsideGuiObject(refs.backButton, screenX, screenY))
		or (refs.hackStartButton and refs.hackStartButton:IsA("GuiObject") and pointInsideGuiObject(refs.hackStartButton, screenX, screenY))
end

local function beginHackMinigameFromPrompt(expectedToken)
	hackLog("beginHackMinigameFromPrompt: expectedToken=", expectedToken, "hackIntroToken=", hackIntroToken)
	if expectedToken ~= hackIntroToken then
		hackLog("beginHackMinigameFromPrompt: token mismatch, aborting")
		return
	end
	if not refs.hackPromptPage or not refs.hackPromptPage:IsA("GuiObject") or not refs.hackPromptPage.Visible then
		hackLog("beginHackMinigameFromPrompt: hackPromptPage not visible or missing:", tostring(refs.hackPromptPage and refs.hackPromptPage:GetFullName()))
		return
	end
	if not refs.hackPromptStart or not refs.hackPromptStart:IsA("GuiObject") or not refs.hackPromptStart.Visible then
		hackLog("beginHackMinigameFromPrompt: hackPromptStart not visible or missing:", tostring(refs.hackPromptStart and refs.hackPromptStart:GetFullName()))
		return
	end

	hackLog("beginHackMinigameFromPrompt: firing ATMHack to server")
	hackIntroToken += 1
	setHackPromptStartVisible(false)
	setHackCodeVisible(true)
	setHackCodeText("...")
	actionRemote:FireServer({ action = "ATMHack" })
end

local function startHackPromptFlow()
	hackLog("startHackPromptFlow: showing prompt page, hackPromptPage=", tostring(refs.hackPromptPage and refs.hackPromptPage:GetFullName()))
	-- Once entering hack flow, hide back navigation (item already committed).
	setBackButtonVisible(false)
	showPage(refs.hackPromptPage)
	resetHackPromptState()
	local token = hackIntroToken
	hackLog("startHackPromptFlow: scheduled beginHackMinigameFromPrompt in 1s, token=", token)
	task.delay(1, function()
		beginHackMinigameFromPrompt(token)
	end)
end

local function showHomePage()
	-- Clear slider element refs so they can't corrupt the home page layout
	refs.depositSlider = nil
	refs.depositHandle = nil
	refs.depositSliderAmount = nil
	refs.withdrawSlider = nil
	refs.withdrawHandle = nil
	refs.withdrawSliderAmount = nil
	resetHackPromptState()
	showPage(refs.bankHome)
	setBackButtonVisible(false)
end

local function closeUi()
	isAtmOpen = false
	isDraggingDepositSlider = false
	isDraggingWithdrawSlider = false
	-- Cancel any in-flight block-gate flash so it never fires after leaving the ATM
	blockAccessToken += 1
	if refs.blockAccess and refs.blockAccess:IsA("GuiObject") then
		refs.blockAccess.Visible = false
		setBlockAccessTopLayer(false)
	end
	-- Reset slider state so reopening the ATM starts fresh
	depositSliderInitialized = false
	withdrawSliderInitialized = false
	showHomePage()
	setRootOpen(false)
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end

	currentWalletMoney = math.max(0, math.floor(snapshot.walletMoney or 0))
	currentBankMoney = math.max(0, math.floor(snapshot.bankMoney or 0))

	if refs.bankValueAmount and refs.bankValueAmount:IsA("TextLabel") then
		refs.bankValueAmount.Text = "$" .. withCommas(currentBankMoney)
	end
	if refs.cashValueAmount and refs.cashValueAmount:IsA("TextLabel") then
		refs.cashValueAmount.Text = "$" .. withCommas(currentWalletMoney)
	end

	refreshDepositPreview()
	refreshWithdrawPreview()
end

local function applyATMOpenPayload(payload)
	local snapshot = payload
	canHackCurrentATM = false
	isHackReadyCurrentATM = false
	hackUnavailableReason = "This ATM cannot be hacked"
	hackDebugInfo = ""

	if typeof(payload) == "table" and typeof(payload.snapshot) == "table" then
		snapshot = payload.snapshot
		canHackCurrentATM = payload.canHack == true
		isHackReadyCurrentATM = payload.ready == true
		if typeof(payload.hackReason) == "string" and payload.hackReason ~= "" then
			hackUnavailableReason = payload.hackReason
		elseif canHackCurrentATM and not isHackReadyCurrentATM then
			hackUnavailableReason = "This ATM is not ready to hack"
		end
		if typeof(payload.hackDebugInfo) == "string" then
			hackDebugInfo = payload.hackDebugInfo
		end
	end

	if RunService:IsStudio() and hackDebugInfo ~= "" then
		warn("[ATM Hack Debug] " .. hackDebugInfo)
	end

	applySnapshot(snapshot)
end

local function bindButtonClick(guiObject, callback)
	if not guiObject then
		return
	end

	if guiObject:IsA("GuiButton") then
		table.insert(uiConnections, guiObject.MouseButton1Click:Connect(callback))
	end
end

local function playAction(actionPath)
	SoundManager.play(actionPath)
end

local function resolveAndBindUi()
	refs.atmGui = findTaggedInPlayerGui("ATMGUI") or playerGui:FindFirstChild("ATMGUI")
	if not refs.atmGui then
		return false
	end
	refs.atmGui:SetAttribute("NoGuiSounds", true)

	refs.bankHome = findInATM("BankHome", "BankHome")
	refs.depositPage = findInATM("BankDepositGUI", "BankDepositGUI")
	refs.withdrawPage = findInATM("BankWithdrawGUI", "BankWithdrawGUI")
	refs.hackPromptPage = findInATM("HackGUIPrompt", "HackGUIPrompt")
	refs.closeButton = findInATM("ATMCloseButton", nil)
	refs.backButton = findInATM("ATMBackButton", "BackButton")
	refs.depositStartButton = findInATM("ATMDepositStart", "ATMDepositStart")
	refs.depositBackButton = findInATM("BankDepositBack", "BankDepositBack")
	refs.depositMoneyButton = findInATM("DepositMoney", "DepositMoney")
	refs.depositValueAmount = findInATM("ValueDepositAmount", "ValueDepositAmount")
	-- Slider sub-refs (depositSlider, depositHandle, depositSliderAmount) are resolved
	-- only when the deposit page opens via createDepositSlider(), not here, to avoid
	-- accidentally grabbing home-page elements with the same names (e.g. "ValueBG").
	refs.withdrawStartButton = findInATM("BankWithdraw", "BankWithdraw")
	refs.withdrawBackButton = findInATM("BankWithdrawBack", "BankWithdrawBack")
	refs.withdrawMoneyButton = findInATM("WithdrawCash", "WithdrawCash")
	refs.withdrawValueAmount = findInATM("ValueWithdrawAmount", "ValueWithdrawAmount")
	-- Withdraw slider sub-refs resolved only when withdraw page opens, same reason.
	refs.hackStartButton = findInATM("HackGUI", "HackGUI")
	refs.hackPromptStart = findInATM("HackPromptStart", "HackPromptStart")
	refs.hackCode = findInATM("HackCode", "HackCode")
	refs.bankValueAmount = findInATM("BankValueAmount", "BankValueAmount")
	refs.cashValueAmount = findInATM("CashValueAmount", "CashValueAmount")
	refs.blockAccess = findInATM("BlockAccess", "BlockAccess")
	refs.responseLabel = findInATM("Response", "Response")
	refs.statusLabel = findInATM("StatusLabel", "StatusLabel")
	elevateBlockAccessOverlay()

	disconnectUiConnections()
	bindButtonClick(refs.closeButton, closeUi)
	bindButtonClick(refs.backButton, showHomePage)
	bindButtonClick(refs.depositStartButton, function()
		playAction("ui.buttonPress")
		showPage(refs.depositPage)
		-- Delay one frame so AbsoluteSize/position are valid for slider internals.
		task.defer(createDepositSlider)
	end)
	bindButtonClick(refs.depositBackButton, function()
		if isPointerOverDepositSlider() then
			return
		end
		playAction("ui.buttonPress")
		showHomePage()
	end)
	bindButtonClick(refs.depositMoneyButton, function()
		local amount = getDepositAmountFromFraction()
		if amount <= 0 then
			setStatus("Select an amount above $0", true)
			return
		end
		playAction("atm.deposit")
		actionRemote:FireServer({ action = "ATMDepositMoney", amount = amount })
	end)
	bindButtonClick(refs.withdrawStartButton, function()
		playAction("ui.buttonPress")
		showPage(refs.withdrawPage)
		task.defer(createWithdrawSlider)
	end)
	bindButtonClick(refs.withdrawBackButton, function()
		if isPointerOverWithdrawSlider() then
			return
		end
		playAction("ui.buttonPress")
		showHomePage()
	end)
	bindButtonClick(refs.withdrawMoneyButton, function()
		local amount = getWithdrawAmountFromFraction()
		if amount <= 0 then
			setStatus("Select an amount above $0", true)
			return
		end
		playAction("atm.withdraw")
		actionRemote:FireServer({ action = "ATMWithdrawMoney", amount = amount })
		-- Reset slider to zero so the amount shown reflects $0 until the server confirms
		withdrawSliderFraction = 0
		applyManualWithdrawVisual(0)
		refreshWithdrawPreview()
	end)
	bindButtonClick(refs.hackStartButton, function()
		if not canHackCurrentATM then
			if RunService:IsStudio() and hackDebugInfo ~= "" then
				warn("[ATM Hack Debug] denied before prompt: " .. hackDebugInfo)
			end
			setStatus(hackUnavailableReason, true)
			return
		end
		if not isHackReadyCurrentATM then
			if RunService:IsStudio() and hackDebugInfo ~= "" then
				warn("[ATM Hack Debug] not ready: " .. hackDebugInfo)
			end
			setStatus(hackUnavailableReason, true)
			return
		end
		playAction("ui.buttonPress")
		startHackPromptFlow()
	end)

	-- Only reset visibility when first setting up, not while the ATM is already open.
	if not isAtmOpen then
		setRootOpen(false)
		showHomePage()
	end
	resetHackPromptState()
	if refs.blockAccess and refs.blockAccess:IsA("GuiObject") then
		refs.blockAccess.Visible = false
	end
	refreshDepositPreview()
	return true
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
		local pointerPos = input.UserInputType == Enum.UserInputType.Touch and input.Position or UserInputService:GetMouseLocation()

		if refs.depositPage and refs.depositPage:IsA("GuiObject") and refs.depositPage.Visible then
			if (refs.depositSlider and refs.depositSlider:IsA("GuiObject") and pointInsideGuiObject(refs.depositSlider, pointerPos.X, pointerPos.Y))
				or (refs.depositHandle and refs.depositHandle:IsA("GuiObject") and pointInsideGuiObject(refs.depositHandle, pointerPos.X, pointerPos.Y)) then
				isDraggingDepositSlider = true
				syncDepositFractionToPointer()
			end
		end

		if refs.withdrawPage and refs.withdrawPage:IsA("GuiObject") and refs.withdrawPage.Visible then
			if (refs.withdrawSlider and refs.withdrawSlider:IsA("GuiObject") and pointInsideGuiObject(refs.withdrawSlider, pointerPos.X, pointerPos.Y))
				or (refs.withdrawHandle and refs.withdrawHandle:IsA("GuiObject") and pointInsideGuiObject(refs.withdrawHandle, pointerPos.X, pointerPos.Y)) then
				isDraggingWithdrawSlider = true
				syncWithdrawFractionToPointer()
			end
		end
	end

	if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
		and refs.hackPromptPage
		and refs.hackPromptPage:IsA("GuiObject")
		and refs.hackPromptPage.Visible then
		local pointerPos = input.UserInputType == Enum.UserInputType.Touch and input.Position or UserInputService:GetMouseLocation()
		if not isPointerOverHackNavigation(pointerPos.X, pointerPos.Y) then
			beginHackMinigameFromPrompt(hackIntroToken)
		end
	end

	if input.KeyCode == Enum.KeyCode.Escape then
		closeUi()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		isDraggingDepositSlider = false
		isDraggingWithdrawSlider = false
	end
end)

RunService.RenderStepped:Connect(function()
	if refs.depositPage and refs.depositPage:IsA("GuiObject") and refs.depositPage.Visible then
		if (not refs.depositHandle or not refs.depositHandle:IsA("GuiObject")) then
			refs.depositHandle = findHandleForDepositSlider()
		end
		if (not refs.depositSliderAmount or not refs.depositSliderAmount:IsA("GuiObject")) then
			refs.depositSliderAmount = findSliderAmountForDepositSlider()
		end

		if isDraggingDepositSlider then
			syncDepositFractionToPointer()
		else
			local fraction = getActiveDepositFraction()
			if fraction and math.abs(fraction - depositSliderFraction) >= 0.001 then
				depositSliderFraction = fraction
				refreshDepositPreview()
			end
		end
	end

	if refs.withdrawPage and refs.withdrawPage:IsA("GuiObject") and refs.withdrawPage.Visible then
		if (not refs.withdrawHandle or not refs.withdrawHandle:IsA("GuiObject")) then
			refs.withdrawHandle = findHandleForWithdrawSlider()
		end
		if (not refs.withdrawSliderAmount or not refs.withdrawSliderAmount:IsA("GuiObject")) then
			refs.withdrawSliderAmount = findSliderAmountForWithdrawSlider()
		end

		if isDraggingWithdrawSlider then
			syncWithdrawFractionToPointer()
		else
			local fraction = getActiveWithdrawFraction()
			if fraction and math.abs(fraction - withdrawSliderFraction) >= 0.001 then
				withdrawSliderFraction = fraction
				refreshWithdrawPreview()
			end
		end
	end
end)

updatedRemote.OnClientEvent:Connect(function(snapshot)
	applySnapshot(snapshot)
end)

noticeRemote.OnClientEvent:Connect(function(message)
	if typeof(message) ~= "string" then
		return
	end

	noticeToken += 1
	local token = noticeToken
	setStatus(message, isFailureMessage(message))

	task.delay(2.6, function()
		if token ~= noticeToken then
			return
		end
		if refs.statusLabel and refs.statusLabel:IsA("TextLabel") then
			refs.statusLabel.TextColor3 = Color3.fromRGB(171, 191, 220)
		end
	end)
end)

atmOpenedRemote.OnClientEvent:Connect(function(payload)
	isDraggingDepositSlider = false
	isDraggingWithdrawSlider = false
	depositSliderInitialized = false
	withdrawSliderInitialized = false
	resolveAndBindUi()
	isAtmOpen = true
	playAction("atm.open")
	setRootOpen(true)
	showHomePage()
	setStatus("ATM access granted", false)
	applyATMOpenPayload(payload)
end)

CollectionService:GetInstanceAddedSignal("ATMGUI"):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) then
		task.defer(resolveAndBindUi)
	end
end)

playerGui.DescendantAdded:Connect(function(desc)
	if desc.Name == "ATMGUI"
		or desc.Name == "BankHome"
		or desc.Name == "BankDepositGUI"
		or desc.Name == "BankWithdrawGUI"
		or desc.Name == "HackGUIPrompt"
		or desc.Name == "CloseButton"
		or desc.Name == "BackButton" then
		task.defer(resolveAndBindUi)
	end
end)

resolveAndBindUi()

local snapshotOk, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if snapshotOk then
	applySnapshot(snapshot)
end
