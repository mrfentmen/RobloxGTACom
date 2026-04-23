local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remotesFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local inventoryActionRemote = remotesFolder:WaitForChild(InventoryRemotes.Action)

local TAG_ROOT = "WeaponCrateGUI"
local TAG_BUY = "BuyCrate"
local TAG_CONFIRM = "ConfirmBuyCrate"
local TAG_BUY_OPTION_BUTTON = "BuyCrateOption"
local TAG_BUY_CLOSE_BUTTON = "BuyCrateClose"
local TAG_CONFIRM_ACCEPT_BUTTON = "ConfirmBuyCrateAccept"
local TAG_CONFIRM_BACK_BUTTON = "ConfirmBuyCrateBack"

local refs = {
	root = nil,
	buyPanel = nil,
	confirmPanel = nil,
}

local uiConnections = {}
local selectedCaseId = nil

local function disconnectUiConnections()
	for _, conn in ipairs(uiConnections) do
		conn:Disconnect()
	end
	table.clear(uiConnections)
end

local function isInPlayerGui(instance)
	return instance and instance:IsDescendantOf(playerGui)
end

local function findTaggedInRoot(tagName)
	if refs.root then
		for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
			if tagged == refs.root or tagged:IsDescendantOf(refs.root) then
				return tagged
			end
		end
	end
	return nil
end

local function findTaggedInPlayerGui(tagName)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if isInPlayerGui(tagged) then
			return tagged
		end
	end
	return nil
end

local function setPanelVisible(panel, visible)
	if not panel then
		return
	end

	if panel:IsA("ScreenGui") then
		panel.Enabled = visible
		return
	end

	if panel:IsA("GuiObject") then
		panel.Visible = visible
	end
end

local function showBuyPanel()
	setPanelVisible(refs.buyPanel, true)
	setPanelVisible(refs.confirmPanel, false)
end

local function showConfirmPanel()
	setPanelVisible(refs.buyPanel, false)
	setPanelVisible(refs.confirmPanel, true)
end

local function closeRootGui()
	if refs.root and refs.root:IsA("ScreenGui") then
		refs.root.Enabled = false
	end
end

local function resolveCaseIdFromButton(button)
	if not button or not refs.buyPanel then
		return nil
	end

	local current = button
	while current and current ~= refs.buyPanel do
		local fromCaseId = current:GetAttribute("CaseId")
		if typeof(fromCaseId) == "string" and fromCaseId ~= "" then
			return fromCaseId
		end

		local fromCrateId = current:GetAttribute("CrateId")
		if typeof(fromCrateId) == "string" and fromCrateId ~= "" then
			return fromCrateId
		end

		local fromItemId = current:GetAttribute("ItemId")
		if typeof(fromItemId) == "string" and fromItemId ~= "" then
			return fromItemId
		end

		current = current.Parent
	end

	return nil
end

local function collectButtonsByTag(tagName, scope)
	local result = {}
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if (tagged:IsA("TextButton") or tagged:IsA("ImageButton")) and scope and tagged:IsDescendantOf(scope) then
			table.insert(result, tagged)
		end
	end
	return result
end

local function collectAllButtons(scope)
	local result = {}
	if not scope then
		return result
	end
	for _, desc in ipairs(scope:GetDescendants()) do
		if desc:IsA("TextButton") or desc:IsA("ImageButton") then
			table.insert(result, desc)
		end
	end
	return result
end

local function buttonLooksLikeBack(name)
	local lowered = string.lower(name)
	return string.find(lowered, "back", 1, true)
		or string.find(lowered, "cancel", 1, true)
		or string.find(lowered, "close", 1, true)
end

local function buttonLooksLikeConfirm(name)
	local lowered = string.lower(name)
	return string.find(lowered, "confirm", 1, true)
		or string.find(lowered, "buy", 1, true)
		or string.find(lowered, "open", 1, true)
end

local function onBuyPanelButtonClicked(button)
	local buttonName = button.Name
	if buttonLooksLikeBack(buttonName) then
		closeRootGui()
		return
	end

	local caseId = resolveCaseIdFromButton(button)
	if not caseId then
		warn("[WeaponCrateGUI] Buy button clicked without CaseId/CrateId/ItemId attribute")
		return
	end

	selectedCaseId = caseId

	showConfirmPanel()
end

local function onConfirmPanelButtonClicked(button)
	local buttonName = button.Name
	if buttonLooksLikeBack(buttonName) then
		showBuyPanel()
		return
	end

	if not buttonLooksLikeConfirm(buttonName) then
		return
	end

	if typeof(selectedCaseId) ~= "string" or selectedCaseId == "" then
		warn("[WeaponCrateGUI] Confirm clicked without selected CaseId")
		showBuyPanel()
		return
	end

	inventoryActionRemote:FireServer({
		action = "BuyWeaponCase",
		caseId = selectedCaseId,
	})
	closeRootGui()
end

local function wirePanelButtons()
	disconnectUiConnections()

	if refs.buyPanel then
		local optionButtons = collectButtonsByTag(TAG_BUY_OPTION_BUTTON, refs.buyPanel)
		local closeButtons = collectButtonsByTag(TAG_BUY_CLOSE_BUTTON, refs.buyPanel)

		if #optionButtons > 0 then
			for _, button in ipairs(optionButtons) do
				table.insert(uiConnections, button.Activated:Connect(function()
					onBuyPanelButtonClicked(button)
				end))
			end
		else
			for _, button in ipairs(collectAllButtons(refs.buyPanel)) do
				table.insert(uiConnections, button.Activated:Connect(function()
					onBuyPanelButtonClicked(button)
				end))
			end
		end

		for _, button in ipairs(closeButtons) do
			table.insert(uiConnections, button.Activated:Connect(function()
				closeRootGui()
			end))
		end
	end

	if refs.confirmPanel then
		local confirmButtons = collectButtonsByTag(TAG_CONFIRM_ACCEPT_BUTTON, refs.confirmPanel)
		local backButtons = collectButtonsByTag(TAG_CONFIRM_BACK_BUTTON, refs.confirmPanel)

		if #confirmButtons > 0 or #backButtons > 0 then
			for _, button in ipairs(confirmButtons) do
				table.insert(uiConnections, button.Activated:Connect(function()
					onConfirmPanelButtonClicked(button)
				end))
			end
			for _, button in ipairs(backButtons) do
				table.insert(uiConnections, button.Activated:Connect(function()
					showBuyPanel()
				end))
			end
		else
			for _, button in ipairs(collectAllButtons(refs.confirmPanel)) do
				table.insert(uiConnections, button.Activated:Connect(function()
					onConfirmPanelButtonClicked(button)
				end))
			end
		end
		end
	end
end

local function resolveRefs()
	refs.root = findTaggedInPlayerGui(TAG_ROOT)
	refs.buyPanel = findTaggedInRoot(TAG_BUY) or findTaggedInPlayerGui(TAG_BUY)
	refs.confirmPanel = findTaggedInRoot(TAG_CONFIRM) or findTaggedInPlayerGui(TAG_CONFIRM)
end

local function refreshUiBinding()
	resolveRefs()
	if not refs.root then
		return
	end

	selectedCaseId = nil
	showBuyPanel()
	wirePanelButtons()
end

refreshUiBinding()

CollectionService:GetInstanceAddedSignal(TAG_ROOT):Connect(function(instance)
	if isInPlayerGui(instance) then
		refreshUiBinding()
	end
end)

CollectionService:GetInstanceAddedSignal(TAG_BUY):Connect(function(instance)
	if isInPlayerGui(instance) then
		refreshUiBinding()
	end
end)

CollectionService:GetInstanceAddedSignal(TAG_CONFIRM):Connect(function(instance)
	if isInPlayerGui(instance) then
		refreshUiBinding()
	end
end)
