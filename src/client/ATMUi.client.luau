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
local currentBankMoney = 0
local depositSliderFraction = 0.5
local depositSliderInitialized = false
local depositSliderUsesFallback = false
local isDraggingDepositSlider = false
local EDGE_SNAP_EPSILON = 0.03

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

	local fallback = findInATM("SliderAmount", "ValueBG")
	if fallback and fallback:IsA("GuiObject") then
		return fallback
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
	currentBankMoney = math.max(0, math.floor(snapshot.bankMoney or 0))

	if refs.bankValueAmount and refs.bankValueAmount:IsA("TextLabel") then
		refs.bankValueAmount.Text = "$" .. withCommas(currentBankMoney)
	end
	if refs.cashValueAmount and refs.cashValueAmount:IsA("TextLabel") then
		refs.cashValueAmount.Text = "$" .. withCommas(currentWalletMoney)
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
	refs.depositSlider = findInATM("DepositAmountSlider", "AmountSlider")
	refs.depositHandle = findTaggedHandleInDepositPage() or findHandleForDepositSlider()
	refs.depositSliderAmount = findSliderAmountForDepositSlider()
	if (not refs.depositSlider or not refs.depositSlider:IsA("GuiObject")) and refs.depositHandle and refs.depositHandle.Parent and refs.depositHandle.Parent:IsA("GuiObject") then
		refs.depositSlider = refs.depositHandle.Parent
	end
	refs.withdrawStartButton = findInATM("BankWithdraw", "BankWithdraw")
	refs.hackStartButton = findInATM("HackGUI", "HackGUI")
	refs.bankValueAmount = findInATM("BankValueAmount", "BankValueAmount")
	refs.cashValueAmount = findInATM("CashValueAmount", "CashValueAmount")
	refs.statusLabel = findInATM("StatusLabel", "StatusLabel")

	disconnectUiConnections()
	bindButtonClick(refs.closeButton, closeUi)
	bindButtonClick(refs.backButton, showHomePage)
	bindButtonClick(refs.depositStartButton, function()
		showPage(refs.depositPage)
		-- Delay one frame so AbsoluteSize/position are valid for slider internals.
		task.defer(createDepositSlider)
	end)
	bindButtonClick(refs.depositBackButton, function()
		if isPointerOverDepositSlider() then
			return
		end
		showHomePage()
	end)
	bindButtonClick(refs.depositMoneyButton, function()
		local amount = getDepositAmountFromFraction()
		if amount <= 0 then
			setStatus("Select an amount above $0", true)
			return
		end
		actionRemote:FireServer({ action = "ATMDepositMoney", amount = amount })
	end)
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

	setRootOpen(false)
	refreshDepositPreview()
	showHomePage()
	return true
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
		and refs.depositPage
		and refs.depositPage:IsA("GuiObject")
		and refs.depositPage.Visible then
		local pointerPos = input.UserInputType == Enum.UserInputType.Touch and input.Position or UserInputService:GetMouseLocation()
		if (refs.depositSlider and refs.depositSlider:IsA("GuiObject") and pointInsideGuiObject(refs.depositSlider, pointerPos.X, pointerPos.Y))
			or (refs.depositHandle and refs.depositHandle:IsA("GuiObject") and pointInsideGuiObject(refs.depositHandle, pointerPos.X, pointerPos.Y)) then
			isDraggingDepositSlider = true
			syncDepositFractionToPointer()
		end
	end

	if gameProcessed then
		return
	end

	if input.KeyCode == Enum.KeyCode.Escape then
		closeUi()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		isDraggingDepositSlider = false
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

local snapshotOk, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if snapshotOk then
	applySnapshot(snapshot)
end
