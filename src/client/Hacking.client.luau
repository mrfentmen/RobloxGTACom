local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local HackingRemotes = require(ReplicatedStorage.Shared.HackingRemotes)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local folder = ReplicatedStorage:WaitForChild(HackingRemotes.FolderName)
local actionRemote = folder:WaitForChild(HackingRemotes.Action)
local updatedRemote = folder:WaitForChild(HackingRemotes.Updated)

local moneyFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local atmOpenedRemote = moneyFolder:WaitForChild(MoneyRemotes.ATMOpened)

-- Set to false to silence hack debug logs without deleting them
local DEBUG_HACK = true
local function hackLog(...)
	if DEBUG_HACK then
		print("[HackClient]", ...)
	end
end

local active = false
local phase = "idle"
local sequence = {}
local sequenceLength = 0
local inputProgress = 0
local inputBuffer = {}
local inputSubmitted = false
local revealEndsAt = 0
local inputEndsAt = 0
local canDismissPromptOnClick = false
local statusColorIdle = Color3.fromRGB(176, 192, 218)
local statusColorOk = Color3.fromRGB(17, 255, 0)
local statusColorFail = Color3.fromRGB(255, 0, 0)
local numPadConnections = {}
local claimRewardConnection = nil
local pendingClaimAmount = 0
local lastNumPadPressAt = 0
local lastNumPadPressKey = ""
local updateProgressBar
local handleDigitInput
local handleDeleteInput
local status

local function findTaggedGui(tagName)
	for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
		if instance:IsDescendantOf(playerGui) then
			return instance
		end
	end
	return nil
end

local function findTaggedGuiInRoot(tagName, root)
	if not root then
		return nil
	end
	for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
		if instance:IsDescendantOf(root) then
			return instance
		end
	end
	return nil
end

local function findAtmRootGui()
	hackLog("findAtmRootGui: searching")
	local minigame = findTaggedGui("BankHackMiniGame")
	if minigame then
		local current = minigame
		while current and current ~= playerGui do
			if current.Name == "ATMGUI" then
				return current
			end
			current = current.Parent
		end
	end

	local prompt = findTaggedGui("HackPromptStart")
	if prompt then
		local current = prompt
		while current and current ~= playerGui do
			if current.Name == "ATMGUI" then
				return current
			end
			current = current.Parent
		end
	end

	return playerGui:FindFirstChild("ATMGUI", true)
end

local function getHackPromptStartGui()
	local prompt = findTaggedGui("HackPromptStart")
	if prompt and prompt:IsA("GuiObject") then
		return prompt
	end
	return nil
end

local function getHackCodeGui()
	hackLog("getHackCodeGui: resolving...")
	local atmRoot = findAtmRootGui()
	local codeGui = findTaggedGuiInRoot("HackCode", atmRoot)
	if not codeGui then
		codeGui = findTaggedGui("HackCode")
	end
	if not codeGui and atmRoot then
		codeGui = atmRoot:FindFirstChild("HackCode", true)
	end

	if not codeGui then
		return nil
	end

	if codeGui:IsA("TextLabel") or codeGui:IsA("TextButton") or codeGui:IsA("TextBox") then
		return codeGui
	end

	if codeGui:IsA("GuiObject") then
		local textDesc = codeGui:FindFirstChildWhichIsA("TextLabel", true)
			or codeGui:FindFirstChildWhichIsA("TextButton", true)
			or codeGui:FindFirstChildWhichIsA("TextBox", true)
		if textDesc then
			return textDesc
		end
	end

	return nil
end

local function ensureHackCodeContainerVisible(codeGui)
	if not codeGui then
		return
	end
	local current = codeGui
	while current and current ~= playerGui do
		if current:IsA("GuiObject") then
			current.Visible = true
		end
		current = current.Parent
	end
end

local function getHackMinigameGui()
	local miniGame = findTaggedGui("BankHackMiniGame")
	if miniGame and miniGame:IsA("GuiObject") then
		return miniGame
	end
	return nil
end

local function getHackPromptPageGui()
	local atmRoot = findAtmRootGui()
	local taggedPage = findTaggedGuiInRoot("HackGUIPrompt", atmRoot)
	if taggedPage and taggedPage:IsA("GuiObject") then
		return taggedPage
	end
	taggedPage = findTaggedGui("HackGUIPrompt")
	if taggedPage and taggedPage:IsA("GuiObject") then
		return taggedPage
	end
	if atmRoot then
		local page = atmRoot:FindFirstChild("BankHackPrompt", true)
		if page and page:IsA("GuiObject") then
			return page
		end
	end
	return nil
end

local function setHackPromptPageVisible(isVisible)
	local page = getHackPromptPageGui()
	if page then
		hackLog("setHackPromptPageVisible:", tostring(isVisible), "page:", page:GetFullName())
		page.Visible = isVisible
	else
		hackLog("setHackPromptPageVisible: WARNING - HackGUIPrompt/BankHackPrompt not found")
	end
end

local restoreAtmShellElements  -- forward declaration; defined after getAtmContainer

local function getAtmContainer()
	local atmRoot = findAtmRootGui()
	if not atmRoot then
		return nil, nil
	end

	local container = atmRoot
	if atmRoot:IsA("ScreenGui") then
		local frame = atmRoot:FindFirstChild("Frame")
		if frame and frame:IsA("GuiObject") then
			container = frame
		end
	end

	return container, atmRoot
end

local function collectAtmPageSet(atmRoot)
	local pageSet = {}
	if not atmRoot then
		return pageSet
	end

	local function addPage(instance)
		if instance and instance:IsA("GuiObject") then
			pageSet[instance] = true
		end
	end

	for _, tagged in ipairs(CollectionService:GetTagged("BankHome")) do
		if tagged:IsDescendantOf(atmRoot) then
			addPage(tagged)
		end
	end
	for _, tagged in ipairs(CollectionService:GetTagged("BankDepositGUI")) do
		if tagged:IsDescendantOf(atmRoot) then
			addPage(tagged)
		end
	end
	for _, tagged in ipairs(CollectionService:GetTagged("BankWithdrawGUI")) do
		if tagged:IsDescendantOf(atmRoot) then
			addPage(tagged)
		end
	end
	for _, tagged in ipairs(CollectionService:GetTagged("HackGUIPrompt")) do
		if tagged:IsDescendantOf(atmRoot) then
			addPage(tagged)
		end
	end
	for _, tagged in ipairs(CollectionService:GetTagged("BankHackMiniGame")) do
		if tagged:IsDescendantOf(atmRoot) then
			addPage(tagged)
		end
	end

	local pageNames = {
		BankHome = true,
		BankDepositGUI = true,
		BankWithdrawGUI = true,
		HackGUIPrompt = true,
		BankHackMiniGame = true,
	}
	for _, desc in ipairs(atmRoot:GetDescendants()) do
		if pageNames[desc.Name] then
			addPage(desc)
		end
	end

	return pageSet
end

local function hideAllAtmPagesExcept(visiblePage)
	local _, atmRoot = getAtmContainer()
	if not atmRoot then
		hackLog("hideAllAtmPagesExcept: WARNING - ATM container not found")
		return false
	end

	local pageSet = collectAtmPageSet(atmRoot)
	local toggledPages = {}

	for page, _ in pairs(pageSet) do
		page.Visible = page == visiblePage
		table.insert(toggledPages, page.Name .. "=" .. tostring(page.Visible))
	end

	hackLog(
		"hideAllAtmPagesExcept: target=",
		visiblePage and visiblePage.Name or "nil",
		"toggled=",
		table.concat(toggledPages, ", ")
	)

	return true
end

local function getBankHomeGui()
	local _, atmRoot = getAtmContainer()
	if not atmRoot then
		return nil
	end

	local tagged = findTaggedGuiInRoot("BankHome", atmRoot)
	if tagged and tagged:IsA("GuiObject") then
		return tagged
	end

	local byName = atmRoot:FindFirstChild("BankHome", true)
	if byName and byName:IsA("GuiObject") then
		return byName
	end

	return nil
end

local function setAtmBackButtonVisible(isVisible)
	local _, atmRoot = getAtmContainer()
	if not atmRoot then
		return
	end

	local backButton = findTaggedGuiInRoot("ATMBackButton", atmRoot)
	if not backButton then
		backButton = atmRoot:FindFirstChild("BackButton", true)
	end

	if backButton and backButton:IsA("GuiObject") then
		backButton.Visible = isVisible
		hackLog("setAtmBackButtonVisible:", tostring(isVisible), "button:", backButton:GetFullName())
	end
end

local function showBankHomePage()
	-- Restore all shell elements (BG, BGW, Title, etc.) before page-switching
	restoreAtmShellElements()
	local bankHome = getBankHomeGui()
	if bankHome then
		hideAllAtmPagesExcept(bankHome)
		setAtmBackButtonVisible(false)
		hackLog("showBankHomePage: visible", bankHome:GetFullName())
		return
	end
	hackLog("showBankHomePage: WARNING - BankHome not found")
end

local function getClaimRewardsGui()
	-- ClaimRewards is a standalone ScreenGui in PlayerGui, not inside ATMGUI
	for _, tagged in ipairs(CollectionService:GetTagged("ClaimRewards")) do
		if tagged:IsDescendantOf(playerGui) then
			return tagged
		end
	end

	local byName = playerGui:FindFirstChild("ClaimRewards")
	if byName then
		return byName
	end

	return nil
end

local function getRewardsAmountGui(claimPanel)
	if claimPanel then
		local tagged = findTaggedGuiInRoot("RewardsAmount", claimPanel)
		if tagged and (tagged:IsA("TextLabel") or tagged:IsA("TextButton") or tagged:IsA("TextBox")) then
			return tagged
		end

		local byName = claimPanel:FindFirstChild("RewardsAmount", true)
		if byName and (byName:IsA("TextLabel") or byName:IsA("TextButton") or byName:IsA("TextBox")) then
			return byName
		end
	end

	local tagged = findTaggedGui("RewardsAmount")
	if tagged and (tagged:IsA("TextLabel") or tagged:IsA("TextButton") or tagged:IsA("TextBox")) then
		return tagged
	end

	return nil
end

local function getClaimRewardButtonGui(claimPanel)
	if claimPanel then
		local tagged = findTaggedGuiInRoot("ClaimRewardButton", claimPanel)
		if tagged and tagged:IsA("GuiObject") then
			return tagged
		end

		local byName = claimPanel:FindFirstChild("ClaimRewardButton", true)
		if byName and byName:IsA("GuiObject") then
			return byName
		end
	end

	local tagged = findTaggedGui("ClaimRewardButton")
	if tagged and tagged:IsA("GuiObject") then
		return tagged
	end

	return nil
end

local function disconnectClaimRewardConnection()
	if claimRewardConnection then
		claimRewardConnection:Disconnect()
		claimRewardConnection = nil
	end
end

local function setClaimPanelEnabled(panel, enabled)
	if panel:IsA("ScreenGui") then
		panel.Enabled = enabled
	else
		panel.Visible = enabled
	end
end

local function getAtmScreenGui()
	return playerGui:FindFirstChild("ATMGUI")
end

local function showClaimRewardsGui(amount)
	local claimPanel = getClaimRewardsGui()
	if not claimPanel then
		hackLog("showClaimRewardsGui: WARNING - ClaimRewards not found in PlayerGui (tag=ClaimRewards or name=ClaimRewards)")
		showBankHomePage()
		return false
	end

	pendingClaimAmount = math.max(0, math.floor(tonumber(amount) or 0))

	local rewardsAmountGui = getRewardsAmountGui(claimPanel)
	if rewardsAmountGui then
		rewardsAmountGui.Text = "$" .. tostring(pendingClaimAmount)
		rewardsAmountGui.Visible = true
	end

	-- Hide the ATM GUI and show the standalone ClaimRewards ScreenGui
	local atmScreenGui = getAtmScreenGui()
	if atmScreenGui then
		atmScreenGui.Enabled = false
	end
	setClaimPanelEnabled(claimPanel, true)
	if claimPanel:IsA("GuiObject") then
		claimPanel.Active = true
	end

	disconnectClaimRewardConnection()
	local claimButton = getClaimRewardButtonGui(claimPanel)
	if claimButton then
		local function onClaimed()
			hackLog("claimRewardButton: clicked, firing ClaimReward to server. amount=", tostring(pendingClaimAmount))
			actionRemote:FireServer({ action = "ClaimReward" })
			-- Close ClaimRewards; leave ATMGUI disabled (ATMUi re-opens it fresh on next ATM interaction)
			setClaimPanelEnabled(claimPanel, false)
		end

		if claimButton:IsA("GuiButton") then
			claimButton.Active = true
			claimButton.AutoButtonColor = true
			claimRewardConnection = claimButton.Activated:Connect(onClaimed)
		else
			claimButton.Active = true
			local clickableDescendant = claimButton:FindFirstChildWhichIsA("GuiButton", true)
			if clickableDescendant then
				clickableDescendant.Active = true
				clickableDescendant.AutoButtonColor = true
				claimRewardConnection = clickableDescendant.Activated:Connect(onClaimed)
			else
			claimRewardConnection = claimButton.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					onClaimed()
				end
			end)
			end
		end
	else
		hackLog("showClaimRewardsGui: WARNING - ClaimRewardButton not found")
	end

	hackLog("showClaimRewardsGui: showing panel", claimPanel:GetFullName(), "amount=", tostring(pendingClaimAmount))
	return true
end

-- Restores ALL direct GuiObject children of the ATM Frame to visible so shell
-- elements (BG, BGW, Title, BackButton, CloseButton, etc.) are never stuck hidden.
restoreAtmShellElements = function()
	local container = getAtmContainer()
	if not container then return end
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("GuiObject") then
			child.Visible = true
		end
	end
	hackLog("restoreAtmShellElements: all Frame children restored to visible")
end

local function hideOtherAtmPagesForHackInput()
	local container = getAtmContainer()
	if not container then
		hackLog("hideOtherAtmPagesForHackInput: WARNING - ATM container not found")
		return
	end
	local hackMiniGame = getHackMinigameGui()
	local hiddenNames = {}
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("GuiObject") then
			child.Visible = child == hackMiniGame
			if child ~= hackMiniGame then
				table.insert(hiddenNames, child.Name)
			end
		end
	end
	hackLog("hideOtherAtmPagesForHackInput: only showing", hackMiniGame and hackMiniGame.Name or "nil", "| hid:", table.concat(hiddenNames, ", "))
end

local function getHackInputGui()
	local inputGui = findTaggedGui("HackInput")
	if inputGui and (inputGui:IsA("TextLabel") or inputGui:IsA("TextButton") or inputGui:IsA("TextBox")) then
		return inputGui
	end
	return nil
end

local function getHackSuccessGui()
	local successGui = findTaggedGui("HackSuccess")
	if successGui and successGui:IsA("GuiObject") then
		return successGui
	end
	return nil
end

local function getHackFailGui()
	local failGui = findTaggedGui("HackFail")
	if failGui and failGui:IsA("GuiObject") then
		return failGui
	end
	return nil
end

local function getNumPadGui()
	local numPad = findTaggedGui("NumPad")
	if numPad and numPad:IsA("GuiObject") then
		return numPad
	end
	return nil
end

local function hasTaggedHackUi()
	return getHackPromptStartGui() ~= nil or getHackCodeGui() ~= nil or getHackMinigameGui() ~= nil
end

local function setHackPromptVisible(isVisible)
	local prompt = getHackPromptStartGui()
	if prompt then
		prompt.Visible = isVisible
	end
end

local function setHackCodeText(text)
	local codeGui = getHackCodeGui()
	if codeGui then
		local normalizedText = tostring(text or "")
		local shouldReveal = normalizedText ~= ""
		hackLog("setHackCodeText: found", codeGui:GetFullName(), "setting text to:", normalizedText, "shouldReveal=", tostring(shouldReveal))
		if shouldReveal then
			ensureHackCodeContainerVisible(codeGui)
			codeGui.Visible = true
			codeGui.TextTransparency = 0
			codeGui.ZIndex = math.max(codeGui.ZIndex, 20)
			codeGui.TextColor3 = Color3.fromRGB(18, 18, 18)
			if codeGui:IsA("TextLabel") or codeGui:IsA("TextButton") then
				codeGui.TextStrokeTransparency = 1
			end
		else
			-- Clearing text must not force the Hack prompt page visible during ATM reset/open.
			codeGui.Visible = false
		end
		codeGui.Text = normalizedText
		local promptPage = getHackPromptPageGui()
		local miniGame = getHackMinigameGui()
		local textColor = codeGui.TextColor3
		hackLog(
			"setHackCodeText: visible=",
			tostring(codeGui.Visible),
			"textTransparency=",
			tostring(codeGui.TextTransparency),
			"zIndex=",
			tostring(codeGui.ZIndex),
			"textColor=",
			string.format("(%d,%d,%d)", math.floor(textColor.R * 255 + 0.5), math.floor(textColor.G * 255 + 0.5), math.floor(textColor.B * 255 + 0.5)),
			"absPos=",
			tostring(codeGui.AbsolutePosition),
			"absSize=",
			tostring(codeGui.AbsoluteSize),
			"promptVisible=",
			tostring(promptPage and promptPage.Visible),
			"minigameVisible=",
			tostring(miniGame and miniGame.Visible)
		)
		return true
	end
	hackLog("setHackCodeText: WARNING - no HackCode gui found, text was:", tostring(text))
	return false
end

local function setResultTextBackground(color)
	local codeGui = getHackCodeGui()
	if codeGui and codeGui:IsA("GuiObject") then
		if color then
			codeGui.BackgroundColor3 = color
			codeGui.BackgroundTransparency = 0
		else
			codeGui.BackgroundTransparency = 1
		end
	end

	if status then
		if color then
			status.BackgroundColor3 = color
			status.BackgroundTransparency = 0
		else
			status.BackgroundTransparency = 1
		end
	end
end

local function setHackMinigameVisible(isVisible)
	local miniGame = getHackMinigameGui()
	if miniGame then
		hackLog("setHackMinigameVisible:", tostring(isVisible), "panel:", miniGame:GetFullName())
		miniGame.Visible = isVisible
	else
		hackLog("setHackMinigameVisible: WARNING - BankHackMiniGame not found")
	end
	if isVisible then
		hideOtherAtmPagesForHackInput()
	end
end

local function setNumPadVisible(isVisible)
	local numPad = getNumPadGui()
	if numPad then
		hackLog("setNumPadVisible:", tostring(isVisible), "numpad:", numPad:GetFullName())
		numPad.Visible = isVisible
	else
		hackLog("setNumPadVisible: WARNING - NumPad not found (tag=NumPad)")
	end
	if isVisible then
		hideOtherAtmPagesForHackInput()
	end
end

local function setHackInputText(text)
	local inputGui = getHackInputGui()
	if inputGui then
		inputGui.Text = text
		inputGui.Visible = true
	end
end

local function setResultVisible(successVisible, failVisible)
	local successGui = getHackSuccessGui()
	if successGui then
		successGui.Visible = successVisible
	end
	local failGui = getHackFailGui()
	if failGui then
		failGui.Visible = failVisible
	end
end

local function disconnectNumPadConnections()
	for _, connection in ipairs(numPadConnections) do
		connection:Disconnect()
	end
	table.clear(numPadConnections)
end

local function getNumPadActionFromName(rawName)
	if typeof(rawName) ~= "string" then
		return nil, nil
	end

	local lowered = string.lower(rawName)
	if lowered == "del" then
		return "delete", nil
	end
	if lowered == "empty" then
		return "empty", nil
	end

	local digit = tonumber(lowered)
	if digit ~= nil then
		return "digit", math.floor(digit)
	end

	return nil, nil
end

local function triggerNumPadAction(actionKind, digit, actionKey)
	local nowTs = os.clock()
	if actionKey == lastNumPadPressKey and (nowTs - lastNumPadPressAt) < 0.06 then
		return
	end
	lastNumPadPressAt = nowTs
	lastNumPadPressKey = actionKey

	if actionKind == "delete" then
		handleDeleteInput()
		return
	end
	if actionKind == "digit" and digit ~= nil then
		handleDigitInput(digit)
	end
end

local function renderInputBuffer()
	local parts = {}
	for index = 1, math.max(sequenceLength, 1) do
		if inputBuffer[index] ~= nil then
			table.insert(parts, tostring(inputBuffer[index]))
		else
			table.insert(parts, "_")
		end
	end
	setHackInputText(table.concat(parts, " "))
end

local function submitInputBuffer()
	if inputSubmitted or #inputBuffer ~= sequenceLength or sequenceLength <= 0 then
		return
	end
	inputSubmitted = true
	status.Text = "Checking sequence..."
	actionRemote:FireServer({ action = "InputSequence", digits = table.clone(inputBuffer) })
end

handleDigitInput = function(digit)
	if not active or phase ~= "input" or inputSubmitted then
		return
	end
	if #inputBuffer >= sequenceLength then
		return
	end

	table.insert(inputBuffer, digit)
	inputProgress = #inputBuffer
	updateProgressBar()
	renderInputBuffer()

	if #inputBuffer >= sequenceLength then
		submitInputBuffer()
	end
end

handleDeleteInput = function()
	if not active or phase ~= "input" or inputSubmitted then
		return
	end
	if #inputBuffer <= 0 then
		return
	end

	table.remove(inputBuffer, #inputBuffer)
	inputProgress = #inputBuffer
	updateProgressBar()
	renderInputBuffer()
end

local function connectNumPadGuiObject(guiObject, actionKind, digit, actionKey)
	if not guiObject or not guiObject:IsA("GuiObject") then
		return false
	end

	if guiObject:IsA("GuiButton") then
		table.insert(numPadConnections, guiObject.Activated:Connect(function()
			triggerNumPadAction(actionKind, digit, actionKey)
		end))
		return true
	end

	guiObject.Active = true
	table.insert(numPadConnections, guiObject.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			triggerNumPadAction(actionKind, digit, actionKey)
		end
	end))
	return true
end

local function bindTaggedNumPadButtons()
	local boundAny = false

	for digit = 1, 9 do
		local tagName = "numpad" .. tostring(digit)
		local tagged = findTaggedGui(tagName)
		if connectNumPadGuiObject(tagged, "digit", digit, tagName) then
			boundAny = true
		end
	end

	local deleteTagged = findTaggedGui("numpaddel")
	if connectNumPadGuiObject(deleteTagged, "delete", nil, "numpaddel") then
		boundAny = true
	end

	return boundAny
end

local function bindNumPadButtons()
	disconnectNumPadConnections()
	if bindTaggedNumPadButtons() then
		return
	end

	local numPad = getNumPadGui()
	if not numPad then
		return
	end

	for _, descendant in ipairs(numPad:GetDescendants()) do
		if descendant:IsA("GuiObject") then
			local actionKind, digit = getNumPadActionFromName(descendant.Name)
			if actionKind and actionKind ~= "empty" then
				local actionKey = string.lower(descendant.Name)
				connectNumPadGuiObject(descendant, actionKind, digit, actionKey)
			end
		end
	end
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "HackingHud"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(460, 224)
panel.Position = UDim2.new(0.5, -230, 0.5, -112)
panel.BackgroundColor3 = Color3.fromRGB(16, 25, 37)
panel.BorderSizePixel = 0
panel.Parent = screenGui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(14, 10)
title.Size = UDim2.new(1, -28, 0, 24)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.TextColor3 = Color3.fromRGB(230, 244, 255)
title.Text = "Hacking Sequence"
title.Parent = panel

status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Position = UDim2.fromOffset(14, 38)
status.Size = UDim2.new(1, -28, 0, 20)
status.TextXAlignment = Enum.TextXAlignment.Left
status.Font = Enum.Font.Gotham
status.TextSize = 13
status.TextColor3 = statusColorIdle
status.Text = "Waiting..."
status.Parent = panel

local codeBox = Instance.new("Frame")
codeBox.Position = UDim2.fromOffset(14, 68)
codeBox.Size = UDim2.new(1, -28, 0, 68)
codeBox.BackgroundColor3 = Color3.fromRGB(30, 44, 62)
codeBox.BorderSizePixel = 0
codeBox.Parent = panel
Instance.new("UICorner", codeBox).CornerRadius = UDim.new(0, 8)

local codeLabel = Instance.new("TextLabel")
codeLabel.BackgroundTransparency = 1
codeLabel.Size = UDim2.new(1, -20, 1, 0)
codeLabel.Position = UDim2.fromOffset(10, 0)
codeLabel.Font = Enum.Font.Code
codeLabel.TextSize = 34
codeLabel.TextColor3 = Color3.fromRGB(136, 231, 173)
codeLabel.Text = "----"
codeLabel.Parent = codeBox

local inputHint = Instance.new("TextLabel")
inputHint.BackgroundTransparency = 1
inputHint.Position = UDim2.fromOffset(14, 144)
inputHint.Size = UDim2.new(1, -28, 0, 18)
inputHint.TextXAlignment = Enum.TextXAlignment.Left
inputHint.Font = Enum.Font.Gotham
inputHint.TextSize = 12
inputHint.TextColor3 = Color3.fromRGB(155, 178, 205)
inputHint.Text = "Press 1-4 in order"
inputHint.Parent = panel

local progressBack = Instance.new("Frame")
progressBack.Position = UDim2.fromOffset(14, 170)
progressBack.Size = UDim2.new(1, -28, 0, 12)
progressBack.BackgroundColor3 = Color3.fromRGB(41, 57, 80)
progressBack.BorderSizePixel = 0
progressBack.Parent = panel
Instance.new("UICorner", progressBack).CornerRadius = UDim.new(0, 6)

local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.new(0, 0, 1, 0)
progressFill.BackgroundColor3 = Color3.fromRGB(104, 199, 136)
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBack
Instance.new("UICorner", progressFill).CornerRadius = UDim.new(0, 6)

local function show(activeState)
	local hasTagged = hasTaggedHackUi()
	hackLog("show: activeState=", tostring(activeState), "hasTaggedHackUi=", tostring(hasTagged))
	if hasTagged then
		screenGui.Enabled = false
		hackLog("show: taggedHackUi found so screenGui forced off")
		return
	end
	screenGui.Enabled = activeState
end

local function closeWithDelay(text, color, rewardAmount)
	hackLog("closeWithDelay: result text:", tostring(text))
	local isSuccess = color == statusColorOk
	local resultDisplaySeconds = isSuccess and 2 or 1
	active = false
	phase = "idle"
	inputSubmitted = false
	canDismissPromptOnClick = false
	-- Show result inside BankHackMiniGame — numpad hidden, status/code show result
	status.Text = text
	status.TextColor3 = color or statusColorIdle
	setResultTextBackground(color)
	codeLabel.Text = text
	setNumPadVisible(false)
	setHackInputText("")
	setResultVisible(color == statusColorOk, color == statusColorFail)
	disconnectNumPadConnections()
	-- Keep BankHackMiniGame as the only visible panel while result shows
	setHackPromptPageVisible(false)
	setHackMinigameVisible(true)
	task.delay(resultDisplaySeconds, function()
		if not active then
			setHackMinigameVisible(false)
			setResultVisible(false, false)
			setResultTextBackground(nil)
			codeLabel.Text = ""
			canDismissPromptOnClick = false
			if isSuccess then
				showClaimRewardsGui(rewardAmount)
			else
				showBankHomePage()
			end
		end
	end)
end

updateProgressBar = function()
	if sequenceLength <= 0 then
		progressFill.Size = UDim2.new(0, 0, 1, 0)
		return
	end
	local ratio = math.clamp(inputProgress / sequenceLength, 0, 1)
	progressFill.Size = UDim2.new(ratio, 0, 1, 0)
end

local function begin(payload)
	hackLog("begin: MinigameStarted received. sequence length:", #(payload.sequence or {}), "revealSeconds:", tostring(payload.revealSeconds))
	disconnectClaimRewardConnection()
	pendingClaimAmount = 0
	active = true
	phase = "revealing"
	canDismissPromptOnClick = false
	sequence = {}
	inputProgress = 0
	inputBuffer = {}
	inputSubmitted = false
	for _, value in ipairs(payload.sequence or {}) do
		table.insert(sequence, tostring(value))
	end
	sequenceLength = #sequence
	updateProgressBar()
	revealEndsAt = os.clock() + (payload.revealSeconds or 2)
	inputEndsAt = 0

	hackLog("begin: sequence to show:", table.concat(sequence, " - "))
	codeLabel.Text = table.concat(sequence, " - ")
	setHackPromptVisible(false)
	setHackMinigameVisible(false)
	setHackPromptPageVisible(true)
	setNumPadVisible(false)
	setResultVisible(false, false)
	setHackInputText("")
	setResultTextBackground(nil)
	local writeOk = setHackCodeText(table.concat(sequence, " - "))
	hackLog("begin: setHackCodeText returned:", tostring(writeOk))
	status.Text = "Memorize the sequence"
	status.TextColor3 = statusColorOk
	show(true)
	hackLog("begin: screenGui.Enabled=", tostring(screenGui.Enabled))
end

local function startInput(payload)
	hackLog("startInput: InputStart received. inputWindowSeconds:", tostring(payload.inputWindowSeconds))
	if not active then
		hackLog("startInput: WARNING - not active, ignoring")
		return
	end
	phase = "input"
	canDismissPromptOnClick = false
	inputProgress = 0
	inputBuffer = {}
	inputSubmitted = false
	updateProgressBar()
	inputEndsAt = os.clock() + (payload.inputWindowSeconds or 8)
	local maskedSequence = string.rep("? ", math.max(1, sequenceLength))
	codeLabel.Text = maskedSequence
	setHackPromptVisible(false)
	setHackPromptPageVisible(false)
	setHackMinigameVisible(true)
	setNumPadVisible(true)
	setResultVisible(false, false)
	setResultTextBackground(nil)
	renderInputBuffer()
	bindNumPadButtons()
	status.Text = "Repeat it now"
	status.TextColor3 = statusColorIdle
end

local function onUpdate(payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	if action == "MinigameStarted" then
		begin(payload)
		return
	end

	if action == "InputStart" then
		startInput(payload)
		return
	end

	if action == "Progress" then
		if not active then
			return
		end
		inputProgress = math.max(0, (payload.nextIndex or 1) - 1)
		updateProgressBar()
		return
	end

	if action == "Resolved" then
		closeWithDelay(string.format("Hack success: +$%d (+%d XP)", payload.money or 0, payload.xp or 0), statusColorOk, payload.money or 0)
		return
	end

	if action == "Failed" then
		closeWithDelay(payload.reason or "Hack failed", statusColorFail)
		return
	end
end

updatedRemote.OnClientEvent:Connect(onUpdate)

-- When the ATM is opened (fresh session), reset all hack UI to hidden
atmOpenedRemote.OnClientEvent:Connect(function()
	hackLog("atmOpened: resetting hack UI state")
	disconnectClaimRewardConnection()
	active = false
	phase = "idle"
	sequence = {}
	sequenceLength = 0
	inputProgress = 0
	inputBuffer = {}
	inputSubmitted = false
	pendingClaimAmount = 0
	setHackPromptVisible(false)
	setResultVisible(false, false)
	setHackCodeText("")
	setHackInputText("")
	disconnectNumPadConnections()
	-- Ensure ClaimRewards panel is hidden
	local claimPanel = getClaimRewardsGui()
	if claimPanel then
		setClaimPanelEnabled(claimPanel, false)
	end
	-- Ensure ATMGUI is re-enabled (in case it was disabled during claim flow)
	local atmScreenGui = getAtmScreenGui()
	if atmScreenGui then
		atmScreenGui.Enabled = true
	end
	-- Restore shell elements and isolate BankHome as the active page
	showBankHomePage()
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end

	if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
		and not active
		and canDismissPromptOnClick then
		setHackPromptVisible(false)
		setHackMinigameVisible(false)
		setNumPadVisible(false)
		setResultVisible(false, false)
		setHackCodeText("")
		setHackInputText("")
		canDismissPromptOnClick = false
		disconnectClaimRewardConnection()
		return
	end

	if not active then
		return
	end

	if input.KeyCode == Enum.KeyCode.Escape then
		actionRemote:FireServer({ action = "Cancel" })
		return
	end

	if phase ~= "input" then
		return
	end

	local digit = nil
	if input.KeyCode == Enum.KeyCode.One or input.KeyCode == Enum.KeyCode.KeypadOne then
		digit = 1
	elseif input.KeyCode == Enum.KeyCode.Zero or input.KeyCode == Enum.KeyCode.KeypadZero then
		digit = 0
	elseif input.KeyCode == Enum.KeyCode.Two or input.KeyCode == Enum.KeyCode.KeypadTwo then
		digit = 2
	elseif input.KeyCode == Enum.KeyCode.Three or input.KeyCode == Enum.KeyCode.KeypadThree then
		digit = 3
	elseif input.KeyCode == Enum.KeyCode.Four or input.KeyCode == Enum.KeyCode.KeypadFour then
		digit = 4
	elseif input.KeyCode == Enum.KeyCode.Five or input.KeyCode == Enum.KeyCode.KeypadFive then
		digit = 5
	elseif input.KeyCode == Enum.KeyCode.Six or input.KeyCode == Enum.KeyCode.KeypadSix then
		digit = 6
	elseif input.KeyCode == Enum.KeyCode.Seven or input.KeyCode == Enum.KeyCode.KeypadSeven then
		digit = 7
	elseif input.KeyCode == Enum.KeyCode.Eight or input.KeyCode == Enum.KeyCode.KeypadEight then
		digit = 8
	elseif input.KeyCode == Enum.KeyCode.Nine or input.KeyCode == Enum.KeyCode.KeypadNine then
		digit = 9
	elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
		handleDeleteInput()
		return
	end

	if digit then
		handleDigitInput(digit)
	end
end)

RunService.RenderStepped:Connect(function()
	if not active then
		return
	end

	if phase == "revealing" then
		local remaining = math.max(0, revealEndsAt - os.clock())
		status.Text = string.format("Memorize (%.1fs)", remaining)
		return
	end

	if phase == "input" then
		local remaining = math.max(0, inputEndsAt - os.clock())
		status.Text = string.format("Repeat now (%.1fs)", remaining)
	end
end)
