local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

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
	hackStartButton = nil,
	bankValueAmount = nil,
	cashValueAmount = nil,
	statusLabel = nil,
}

local noticeToken = 0
local canHackCurrentATM = false
local uiConnections = {}
local currentWalletMoney = 0
local depositSliderFraction = 0.5
local DEBUG_DEPOSIT_SLIDER = false
local isDraggingDepositSlider = false
local activeDragInput: InputObject? = nil
local activeDragInputType: Enum.UserInputType? = nil
local dragPointerScreenX = 0
local depositSliderAmountLayout = nil
local visualDepositSliderFraction = 0.5
local SLIDER_SMOOTH_SPEED = 24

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

local function getInstancePath(instance)
	if not instance then
		return "nil"
	end

	local names = {}
	local node = instance
	while node do
		table.insert(names, 1, node.Name)
		node = node.Parent
	end

	return table.concat(names, "/")
end

local function getUiLayoutSummary(root)
	if not root then
		return "none"
	end

	local found = {}
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("UIListLayout")
			or desc:IsA("UIGridLayout")
			or desc:IsA("UIPageLayout")
			or desc:IsA("UITableLayout")
			or desc:IsA("UISizeConstraint")
			or desc:IsA("UIAspectRatioConstraint") then
			table.insert(found, desc.ClassName .. "@" .. desc.Name)
		end
	end

	if #found == 0 then
		return "none"
	end

	return table.concat(found, ", ")
end

local function logSliderDebug(phase)
	if not DEBUG_DEPOSIT_SLIDER then
		return
	end

	local slider = refs.depositSlider
	local handle = refs.depositHandle
	local fill = refs.depositSliderAmount
	local sliderPos = slider and slider:IsA("GuiObject") and slider.AbsolutePosition.X or -1
	local sliderSize = slider and slider:IsA("GuiObject") and slider.AbsoluteSize.X or -1
	local handlePos = handle and handle:IsA("GuiObject") and handle.AbsolutePosition.X or -1
	local handleSize = handle and handle:IsA("GuiObject") and handle.AbsoluteSize.X or -1
	local handleCenter = handlePos >= 0 and handleSize >= 0 and (handlePos + (handleSize * 0.5)) or -1
	local pointerDelta = handleCenter >= 0 and (dragPointerScreenX - handleCenter) or 0
	local fillScale = fill and fill:IsA("GuiObject") and fill.Size.X.Scale or -1
	local fillOffset = fill and fill:IsA("GuiObject") and fill.Size.X.Offset or -1

	warn(string.format(
		"[ATM Slider Debug][%s] frac=%.4f drag=%s ptr=%.2f delta=%.2f sliderX=%.2f sliderW=%.2f handleX=%.2f handleW=%.2f fillScale=%.4f fillOffset=%.2f",
		phase,
		depositSliderFraction,
		tostring(isDraggingDepositSlider),
		dragPointerScreenX,
		pointerDelta,
		sliderPos,
		sliderSize,
		handlePos,
		handleSize,
		fillScale,
		fillOffset
	))
end

local function findHandleForDepositSlider()
	if refs.depositSlider then
		for _, tagged in ipairs(CollectionService:GetTagged("Handle")) do
			if tagged:IsDescendantOf(refs.depositSlider) then
				return tagged
			end
		end

		local byName = findDescendantByName(refs.depositSlider, "Handle")
		if byName then
			return byName
		end
	end

	return findInATM("Handle", "Handle")
end

local function findSliderAmountForDepositSlider()
	if refs.depositSlider then
		for _, tagged in ipairs(CollectionService:GetTagged("SliderAmount")) do
			if tagged:IsDescendantOf(refs.depositSlider) then
				return tagged
			end
		end

		local byName = findDescendantByName(refs.depositSlider, "SliderAmount")
		if byName then
			return byName
		end
	end

	return findInATM("SliderAmount", "SliderAmount")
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

local function setStatus(text, isFailure)
	if refs.statusLabel and refs.statusLabel:IsA("TextLabel") then
		refs.statusLabel.Text = text
		refs.statusLabel.TextColor3 = isFailure and Color3.fromRGB(255, 161, 161) or Color3.fromRGB(170, 222, 178)
	end
end

local function getDepositAmountFromFraction()
	return math.floor(math.max(0, currentWalletMoney) * depositSliderFraction + 0.5)
end

local function refreshDepositPreview()
	if refs.depositValueAmount and refs.depositValueAmount:IsA("TextLabel") then
		refs.depositValueAmount.Text = "$" .. withCommas(getDepositAmountFromFraction())
	end
end

local function applyDepositSliderVisual(fraction)
	if refs.depositHandle and refs.depositHandle:IsA("GuiObject") then
		refs.depositHandle.Position = UDim2.new(fraction, 0, refs.depositHandle.Position.Y.Scale, refs.depositHandle.Position.Y.Offset)
	end

	if refs.depositSliderAmount and refs.depositSliderAmount:IsA("GuiObject") then
		if not depositSliderAmountLayout or depositSliderAmountLayout.instance ~= refs.depositSliderAmount then
			local bar = refs.depositSliderAmount
			local anchorX = bar.AnchorPoint.X
			depositSliderAmountLayout = {
				instance = bar,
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

			bar.AnchorPoint = Vector2.new(0, depositSliderAmountLayout.anchorY)
			bar.Position = UDim2.new(
				depositSliderAmountLayout.leftXScale,
				depositSliderAmountLayout.leftXOffset,
				depositSliderAmountLayout.positionYScale,
				depositSliderAmountLayout.positionYOffset
			)
		end

		local layout = depositSliderAmountLayout
		local nextXScale = layout.xScale * fraction
		local nextXOffset = layout.xOffset * fraction
		refs.depositSliderAmount.Size = UDim2.new(nextXScale, nextXOffset, layout.yScale, layout.yOffset)
	end
end

local function setDepositSliderFraction(fraction)
	depositSliderFraction = math.clamp(fraction or 0, 0, 1)

	refreshDepositPreview()
	if not isDraggingDepositSlider then
		visualDepositSliderFraction = depositSliderFraction
		applyDepositSliderVisual(visualDepositSliderFraction)
	end
end

local function setDepositSliderFromScreenX(screenX)
	if not refs.depositSlider or not refs.depositSlider:IsA("GuiObject") then
		return
	end

	local sliderLeft = refs.depositSlider.AbsolutePosition.X
	local sliderWidth = math.max(1, refs.depositSlider.AbsoluteSize.X)
	local fraction = (screenX - sliderLeft) / sliderWidth
	setDepositSliderFraction(fraction)
end

local function getPointerScreenX(input)
	if input and input.UserInputType == Enum.UserInputType.Touch then
		return input.Position.X
	end
	return UserInputService:GetMouseLocation().X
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

local function beginDepositSliderDrag(input)
	if not refs.depositHandle or not refs.depositHandle:IsA("GuiObject") then
		return
	end

	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end

	isDraggingDepositSlider = true
	activeDragInput = input
	activeDragInputType = input.UserInputType
	dragPointerScreenX = getPointerScreenX(input)
	setDepositSliderFromScreenX(dragPointerScreenX)
	logSliderDebug("drag-began")
end

local function hideAllPages()
	local pages = { refs.bankHome, refs.depositPage, refs.withdrawPage, refs.hackPromptPage }
	for _, page in ipairs(pages) do
		if page and page:IsA("GuiObject") then
			page.Visible = false
		end
	end
end

local function showPage(page)
	hideAllPages()
	if page and page:IsA("GuiObject") then
		page.Visible = true
	end
end

local function showHomePage()
	showPage(refs.bankHome)
end

local function closeUi()
	showHomePage()
	setRootOpen(false)
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end

	currentWalletMoney = math.max(0, math.floor(snapshot.walletMoney or 0))

	if refs.bankValueAmount and refs.bankValueAmount:IsA("TextLabel") then
		refs.bankValueAmount.Text = "$" .. withCommas(snapshot.bankMoney or 0)
	end
	if refs.cashValueAmount and refs.cashValueAmount:IsA("TextLabel") then
		refs.cashValueAmount.Text = "$" .. withCommas(snapshot.walletMoney or 0)
	end

	refreshDepositPreview()
end

local function applyATMOpenPayload(payload)
	local snapshot = payload
	canHackCurrentATM = false

	if typeof(payload) == "table" and typeof(payload.snapshot) == "table" then
		snapshot = payload.snapshot
		canHackCurrentATM = payload.canHack == true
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

local function resolveAndBindUi()
	refs.atmGui = findTaggedInPlayerGui("ATMGUI") or playerGui:FindFirstChild("ATMGUI")
	if not refs.atmGui then
		return false
	end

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
	refs.depositSlider = findInATM("DepositAmountSlider", nil)
	refs.depositHandle = findHandleForDepositSlider()
	if (not refs.depositSlider or not refs.depositSlider:IsA("GuiObject")) and refs.depositHandle and refs.depositHandle.Parent and refs.depositHandle.Parent:IsA("GuiObject") then
		refs.depositSlider = refs.depositHandle.Parent
	end
	refs.depositSliderAmount = findSliderAmountForDepositSlider()
	refs.withdrawStartButton = findInATM("BankWithdraw", "BankWithdraw")
	refs.hackStartButton = findInATM("HackGUI", "HackGUI")
	refs.bankValueAmount = findInATM("BankValueAmount", "BankValueAmount")
	refs.cashValueAmount = findInATM("CashValueAmount", "CashValueAmount")
	refs.statusLabel = findInATM("StatusLabel", "StatusLabel")

	if DEBUG_DEPOSIT_SLIDER then
		warn("[ATM Slider Debug] slider=" .. getInstancePath(refs.depositSlider))
		warn("[ATM Slider Debug] handle=" .. getInstancePath(refs.depositHandle))
		warn("[ATM Slider Debug] fill=" .. getInstancePath(refs.depositSliderAmount))
		warn("[ATM Slider Debug] sliderLayouts=" .. getUiLayoutSummary(refs.depositSlider))
		logSliderDebug("bind")
	end

	disconnectUiConnections()
	bindButtonClick(refs.closeButton, closeUi)
	bindButtonClick(refs.backButton, showHomePage)
	bindButtonClick(refs.depositStartButton, function()
		setDepositSliderFraction(0.5)
		showPage(refs.depositPage)
	end)
	bindButtonClick(refs.depositBackButton, showHomePage)
	bindButtonClick(refs.depositMoneyButton, function()
		local amount = getDepositAmountFromFraction()
		if amount <= 0 then
			setStatus("Select an amount above $0", true)
			return
		end
		actionRemote:FireServer({ action = "ATMDepositMoney", amount = amount })
	end)
	if refs.depositHandle and refs.depositHandle:IsA("GuiObject") then
		refs.depositHandle.Active = true

		table.insert(uiConnections, refs.depositHandle.InputBegan:Connect(function(input)
			beginDepositSliderDrag(input)
		end))

		if refs.depositHandle:IsA("GuiButton") then
			table.insert(uiConnections, refs.depositHandle.MouseButton1Down:Connect(function()
				beginDepositSliderDrag({
					UserInputType = Enum.UserInputType.MouseButton1,
					Position = UserInputService:GetMouseLocation(),
				} :: any)
			end))
		end
	end
	bindButtonClick(refs.withdrawStartButton, function()
		showPage(refs.withdrawPage)
	end)
	bindButtonClick(refs.hackStartButton, function()
		if not canHackCurrentATM then
			setStatus("This ATM cannot be hacked", true)
			return
		end
		showPage(refs.hackPromptPage)
	end)

	visualDepositSliderFraction = depositSliderFraction
	applyDepositSliderVisual(visualDepositSliderFraction)
	setRootOpen(false)
	setDepositSliderFraction(depositSliderFraction)
	showHomePage()
	return true
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end

	if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
		and refs.depositPage
		and refs.depositPage:IsA("GuiObject")
		and refs.depositPage.Visible
		and refs.depositHandle
		and refs.depositHandle:IsA("GuiObject") then
		local pointerPos = input.UserInputType == Enum.UserInputType.Touch and input.Position or UserInputService:GetMouseLocation()
		if pointInsideGuiObject(refs.depositHandle, pointerPos.X, pointerPos.Y) then
			beginDepositSliderDrag(input)
		end
	end

	if input.KeyCode == Enum.KeyCode.Escape then
		closeUi()
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if not isDraggingDepositSlider then
		return
	end

	if activeDragInputType == Enum.UserInputType.MouseButton1 then
		-- Mouse drag uses RenderStepped sampling for smoother and more reliable updates.
		return
	end

	if activeDragInputType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch and input == activeDragInput then
		dragPointerScreenX = input.Position.X
		setDepositSliderFromScreenX(dragPointerScreenX)
	end
end)

RunService.RenderStepped:Connect(function(deltaTime)
	if isDraggingDepositSlider and activeDragInputType == Enum.UserInputType.MouseButton1 then
		dragPointerScreenX = UserInputService:GetMouseLocation().X
		setDepositSliderFromScreenX(dragPointerScreenX)
	end

	local diff = depositSliderFraction - visualDepositSliderFraction
	if math.abs(diff) < 0.0005 then
		if visualDepositSliderFraction ~= depositSliderFraction then
			visualDepositSliderFraction = depositSliderFraction
			applyDepositSliderVisual(visualDepositSliderFraction)
		end
		return
	end

	local alpha = 1 - math.exp(-SLIDER_SMOOTH_SPEED * math.max(deltaTime, 0))
	visualDepositSliderFraction = visualDepositSliderFraction + (diff * alpha)
	applyDepositSliderVisual(visualDepositSliderFraction)
end)

UserInputService.InputEnded:Connect(function(input)
	if activeDragInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1 then
		isDraggingDepositSlider = false
		activeDragInput = nil
		activeDragInputType = nil
		dragPointerScreenX = 0
		logSliderDebug("drag-ended")
		return
	end

	if activeDragInputType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch and input == activeDragInput then
		isDraggingDepositSlider = false
		activeDragInput = nil
		activeDragInputType = nil
		dragPointerScreenX = 0
		logSliderDebug("drag-ended")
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
	setStatus(message, string.find(string.lower(message), "failed", 1, true) ~= nil)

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
	if not refs.atmGui then
		resolveAndBindUi()
	end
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

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applySnapshot(snapshot)
end
