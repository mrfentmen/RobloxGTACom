local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local DownedRemotes = require(ReplicatedStorage.Shared.DownedRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(DownedRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(DownedRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(DownedRemotes.Updated)
local actionRemote = remoteFolder:WaitForChild(DownedRemotes.Action)

local TAG_DOWNED_GUI = "DownedGUI"
local TAG_DOWNED_PROMPT_GUI = "DownedPrompt"
local resetBindable = Instance.new("BindableEvent")

local refs = {
	gui = nil,
	root = nil,
	autoReviveLabel = nil,
	bleedoutLabel = nil,
	promptGui = nil,
	reviveButton = nil,
	carryButton = nil,
	killButton = nil,
	reviveButtonLabel = nil,
	carryButtonLabel = nil,
	killButtonLabel = nil,
}

local shownPrompts = {
	RevivePrompt = nil,
	CarryPrompt = nil,
	StompPrompt = nil,
}

local resolveDownedGui

local buttonConnections = setmetatable({}, { __mode = "k" })
local targetDownedConnections = setmetatable({}, { __mode = "k" })
local promptStateConnections = setmetatable({}, { __mode = "k" })
local carryDropOverride = false

local DEFAULT_BUTTON_TEXT = {
	ReviveButton = "Revive (R)",
	CarryButton = "Carry(E)",
	KillButton = "Kill(T)",
}

local CONSOLE_BUTTON_TEXT = {
	ReviveButton = "Revive (Y)",
	CarryButton = "Carry(Y)",
	KillButton = "Kill(Y)",
}

local function setUiVisible(visible)
	if refs.gui and refs.gui:IsA("ScreenGui") and not refs.root then
		refs.gui.Enabled = visible
	end
	if refs.root and refs.root:IsA("GuiObject") then
		refs.root.Visible = visible
		local parentScreenGui = refs.root:FindFirstAncestorWhichIsA("ScreenGui")
		if visible and parentScreenGui and not parentScreenGui.Enabled then
			parentScreenGui.Enabled = true
		end
	end
end

local function pinScreenGui(screenGui)
	if screenGui and screenGui:IsA("ScreenGui") then
		screenGui.ResetOnSpawn = false
	end
end

local function findTextByName(root, names)
	if not root then
		return nil
	end
	for _, candidate in ipairs(names) do
		local descendant = root:FindFirstChild(candidate, true)
		if descendant and descendant:IsA("TextLabel") then
			return descendant
		end
	end
	return nil
end

local function findButtonLabel(root, buttonName)
	if not root then
		return nil
	end
	local button = root:FindFirstChild(buttonName, true)
	if not button then
		return nil
	end
	if button:IsA("TextLabel") then
		return button
	end
	return button:FindFirstChildWhichIsA("TextLabel", true)
end

local function findButtonRoot(root, buttonName)
	if not root then
		return nil
	end
	local button = root:FindFirstChild(buttonName, true)
	if not button then
		return nil
	end
	if button:IsA("GuiButton") or button:IsA("GuiObject") then
		return button
	end
	return button:FindFirstChildWhichIsA("GuiObject", true)
end

local function isConsoleLayout()
	return UserInputService.GamepadEnabled
		and not UserInputService.KeyboardEnabled
		and not UserInputService.TouchEnabled
end

local function isLiveGuiInstance(instance)
	return instance ~= nil and instance.Parent ~= nil and instance:IsDescendantOf(playerGui)
end

local function clearShownPrompts()
	shownPrompts.RevivePrompt = nil
	shownPrompts.CarryPrompt = nil
	shownPrompts.StompPrompt = nil
	carryDropOverride = false
end

local function disconnectTargetDownedConnections()
	for targetPlayer, connection in pairs(targetDownedConnections) do
		if connection then
			connection:Disconnect()
		end
		targetDownedConnections[targetPlayer] = nil
	end
end

local function disconnectPromptStateConnections()
	for prompt, connection in pairs(promptStateConnections) do
		if connection then
			connection:Disconnect()
		end
		promptStateConnections[prompt] = nil
	end
end

local function hasLiveResolvedGui()
	return isLiveGuiInstance(refs.gui) or isLiveGuiInstance(refs.root) or isLiveGuiInstance(refs.promptGui)
end

local function updatePromptButtonLabels()
	if refs.promptGui and not isLiveGuiInstance(refs.promptGui) then
		refs.promptGui = nil
		refs.reviveButton = nil
		refs.carryButton = nil
		refs.killButton = nil
		refs.reviveButtonLabel = nil
		refs.carryButtonLabel = nil
		refs.killButtonLabel = nil
	end
	local textSet = isConsoleLayout() and CONSOLE_BUTTON_TEXT or DEFAULT_BUTTON_TEXT
	local carryPrompt = shownPrompts.CarryPrompt
	if (carryPrompt and carryPrompt.ActionText == "Drop") or carryDropOverride then
		textSet = {
			ReviveButton = textSet.ReviveButton,
			CarryButton = isConsoleLayout() and "Drop(Y)" or "Drop(E)",
			KillButton = textSet.KillButton,
		}
	end
	if refs.reviveButtonLabel then
		refs.reviveButtonLabel.Text = textSet.ReviveButton
	end
	if refs.carryButtonLabel then
		refs.carryButtonLabel.Text = textSet.CarryButton
	end
	if refs.killButtonLabel then
		refs.killButtonLabel.Text = textSet.KillButton
	end
end

local function setPromptButtonVisible(button, visible)
	if button and button:IsA("GuiObject") then
		button.Visible = visible
	end
end

local function resolvePromptTargetUserId(prompt)
	if not prompt then
		return nil
	end
	local promptParent = prompt.Parent
	local character = promptParent and promptParent.Parent
	if not character then
		return nil
	end
	local targetPlayer = Players:GetPlayerFromCharacter(character)
	return targetPlayer and targetPlayer.UserId or nil
end

local function isPromptStillUsable(prompt)
	if not prompt or prompt.Parent == nil then
		return false
	end
	if prompt:IsA("ProximityPrompt") and not prompt.Enabled then
		return false
	end
	local targetUserId = resolvePromptTargetUserId(prompt)
	if typeof(targetUserId) ~= "number" then
		return false
	end
	local targetPlayer = Players:GetPlayerByUserId(targetUserId)
	if not targetPlayer then
		return false
	end
	return targetPlayer:GetAttribute("IsDowned") == true
end

local function sanitizeShownPrompts()
	for promptName, prompt in pairs(shownPrompts) do
		if not isPromptStillUsable(prompt) then
			shownPrompts[promptName] = nil
		end
	end
end

local function updatePromptButtons()
	if not isLiveGuiInstance(refs.promptGui) then
		resolveDownedGui()
	end
	sanitizeShownPrompts()
	local carryPrompt = shownPrompts.CarryPrompt
	local isDropState = (carryPrompt ~= nil and carryPrompt.ActionText == "Drop") or carryDropOverride
	local anyVisible = false
	setPromptButtonVisible(refs.reviveButton, shownPrompts.RevivePrompt ~= nil and not isDropState)
	setPromptButtonVisible(refs.carryButton, shownPrompts.CarryPrompt ~= nil)
	setPromptButtonVisible(refs.killButton, shownPrompts.StompPrompt ~= nil and not isDropState)
	anyVisible = (shownPrompts.RevivePrompt ~= nil and not isDropState)
		or shownPrompts.CarryPrompt ~= nil
		or (shownPrompts.StompPrompt ~= nil and not isDropState)
	updatePromptButtonLabels()
	if refs.promptGui and refs.promptGui:IsA("ScreenGui") then
		refs.promptGui.Enabled = anyVisible
	end
	if refs.promptGui and not refs.promptGui:IsA("ScreenGui") and refs.promptGui:IsA("GuiObject") then
		refs.promptGui.Visible = anyVisible
	end
	if not anyVisible then
		clearShownPrompts()
	end
	return anyVisible
end

local function watchPromptTargetDownedState(prompt)
	local targetUserId = resolvePromptTargetUserId(prompt)
	if typeof(targetUserId) ~= "number" then
		return
	end
	local targetPlayer = Players:GetPlayerByUserId(targetUserId)
	if not targetPlayer or targetDownedConnections[targetPlayer] then
		return
	end
	targetDownedConnections[targetPlayer] = targetPlayer:GetAttributeChangedSignal("IsDowned"):Connect(function()
		updatePromptButtons()
	end)
	if targetPlayer.Parent == nil then
		local existing = targetDownedConnections[targetPlayer]
		if existing then
			existing:Disconnect()
			targetDownedConnections[targetPlayer] = nil
		end
	end
end

local function watchPromptState(prompt)
	if not prompt or promptStateConnections[prompt] then
		return
	end
	promptStateConnections[prompt] = prompt.Changed:Connect(function(propertyName)
		if propertyName == "ActionText" then
			if prompt == shownPrompts.CarryPrompt then
				carryDropOverride = prompt.ActionText == "Drop"
			end
			updatePromptButtons()
		elseif propertyName == "Enabled" then
			updatePromptButtons()
		end
	end)
	prompt.Destroying:Connect(function()
		local existing = promptStateConnections[prompt]
		if existing then
			existing:Disconnect()
			promptStateConnections[prompt] = nil
		end
	end)
end

local function bindGuiButton(button, callback)
	if not button or buttonConnections[button] then
		return
	end
	local connection = nil
	if button:IsA("GuiButton") then
		connection = button.Activated:Connect(callback)
	elseif button:IsA("GuiObject") then
		button.Active = true
		connection = button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				callback()
			end
		end)
	end
	if connection then
		buttonConnections[button] = connection
		button.Destroying:Connect(function()
			local existing = buttonConnections[button]
			if existing then
				existing:Disconnect()
				buttonConnections[button] = nil
			end
		end)
	end
	end

local function firePromptAction(actionName, prompt)
	if not actionRemote or not prompt or not prompt.Parent then
		return
	end
	local targetUserId = resolvePromptTargetUserId(prompt)
	if typeof(targetUserId) ~= "number" then
		return
	end
	actionRemote:FireServer({
		action = actionName,
		targetUserId = targetUserId,
	})
	if actionName == "ReviveTarget" or actionName == "Stomp" then
		clearShownPrompts()
		updatePromptButtons()
		return
	end
	if actionName == "ToggleCarryTarget" then
		carryDropOverride = not carryDropOverride
		if carryDropOverride then
			shownPrompts.RevivePrompt = nil
			shownPrompts.StompPrompt = nil
		end
		updatePromptButtons()
		task.defer(updatePromptButtons)
	end
	end

local function bindPromptButtons()
	bindGuiButton(refs.reviveButton, function()
		firePromptAction("ReviveTarget", shownPrompts.RevivePrompt)
	end)
	bindGuiButton(refs.carryButton, function()
		firePromptAction("ToggleCarryTarget", shownPrompts.CarryPrompt)
	end)
	bindGuiButton(refs.killButton, function()
		firePromptAction("Stomp", shownPrompts.StompPrompt)
	end)
	end

local function resolveTaggedPromptGui()
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_DOWNED_PROMPT_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			if tagged:IsA("ScreenGui") then
				pinScreenGui(tagged)
				return tagged
			end
			local parentScreenGui = tagged:FindFirstAncestorWhichIsA("ScreenGui")
			pinScreenGui(parentScreenGui)
			return parentScreenGui
		end
	end
	local named = playerGui:FindFirstChild(TAG_DOWNED_PROMPT_GUI)
	if named and named:IsA("ScreenGui") then
		pinScreenGui(named)
		return named
	end
	return nil
end

resolveDownedGui = function()
	disconnectTargetDownedConnections()
	disconnectPromptStateConnections()
	clearShownPrompts()
	refs.gui = nil
	refs.root = nil
	refs.autoReviveLabel = nil
	refs.bleedoutLabel = nil
	refs.promptGui = nil
	refs.reviveButton = nil
	refs.carryButton = nil
	refs.killButton = nil
	refs.reviveButtonLabel = nil
	refs.carryButtonLabel = nil
	refs.killButtonLabel = nil

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_DOWNED_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			if tagged:IsA("ScreenGui") then
				refs.gui = tagged
				pinScreenGui(refs.gui)
				refs.root = tagged:FindFirstChildWhichIsA("GuiObject", true)
			elseif tagged:IsA("GuiObject") then
				refs.root = tagged
				refs.gui = tagged:FindFirstAncestorWhichIsA("ScreenGui")
				pinScreenGui(refs.gui)
			end
			break
		end
	end

	refs.autoReviveLabel = findTextByName(refs.root or refs.gui, { "ReviveTime", "AutoRevive", "AutoReviveLabel", "AutoReviveTimer", "Data1" })
	refs.bleedoutLabel = findTextByName(refs.root or refs.gui, { "Downed", "OfficialDeath", "Bleedout", "BleedoutLabel", "OfficialDeathTimer", "Data2" })
	refs.promptGui = resolveTaggedPromptGui()
	if refs.promptGui then
		refs.reviveButton = findButtonRoot(refs.promptGui, "ReviveButton")
		refs.carryButton = findButtonRoot(refs.promptGui, "CarryButton")
		refs.killButton = findButtonRoot(refs.promptGui, "KillButton")
		refs.reviveButtonLabel = findButtonLabel(refs.promptGui, "ReviveButton")
		refs.carryButtonLabel = findButtonLabel(refs.promptGui, "CarryButton")
		refs.killButtonLabel = findButtonLabel(refs.promptGui, "KillButton")
		bindPromptButtons()
		setPromptButtonVisible(refs.reviveButton, false)
		setPromptButtonVisible(refs.carryButton, false)
		setPromptButtonVisible(refs.killButton, false)
		updatePromptButtonLabels()
	end

	setUiVisible(false)
	return refs.gui ~= nil or refs.root ~= nil
end

local function secondsText(value)
	if value == nil then
		return "--"
	end
	if value < 0 then
		return "disabled"
	end
	return string.format("%.1fs", math.max(0, value))
end

local function applySnapshot(snapshot)
	if not hasLiveResolvedGui() then
		resolveDownedGui()
	end

	if typeof(snapshot) ~= "table" or not snapshot.isDowned then
		setUiVisible(false)
		return
	end

	setUiVisible(true)
	if refs.autoReviveLabel then
		refs.autoReviveLabel.Text = "Auto Revive: " .. secondsText(snapshot.autoReviveRemaining)
	end
	if refs.bleedoutLabel then
		if snapshot.officialDeathRemaining ~= nil and snapshot.officialDeathRemaining >= 0 then
			refs.bleedoutLabel.Text = "Official Death: " .. secondsText(snapshot.officialDeathRemaining)
		else
			refs.bleedoutLabel.Text = "Official Death: stomp or use Give Up"
		end
	end
end

local function refreshSnapshot()
	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok then
		applySnapshot(snapshot)
	end
end

local function refreshDownedUi()
	resolveDownedGui()
	updatePromptButtons()
	refreshSnapshot()
end

local function bindResetButton()
	task.spawn(function()
		while true do
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", resetBindable)
			end)
			if ok then
				break
			end
			task.wait(1)
		end
	end)

	resetBindable.Event:Connect(function()
		if actionRemote then
			actionRemote:FireServer({ action = "SystemReset" })
		end
	end)
end

updatedRemote.OnClientEvent:Connect(applySnapshot)

bindResetButton()

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applySnapshot(snapshot)
end

CollectionService:GetInstanceAddedSignal(TAG_DOWNED_GUI):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) then
		refreshDownedUi()
	end
end)

CollectionService:GetInstanceAddedSignal(TAG_DOWNED_PROMPT_GUI):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) then
		refreshDownedUi()
	end
end)

playerGui.ChildAdded:Connect(function(child)
	if child.Name == TAG_DOWNED_PROMPT_GUI or child.Name == TAG_DOWNED_GUI then
		refreshDownedUi()
	end
end)

playerGui.DescendantAdded:Connect(function(descendant)
	if descendant.Name == TAG_DOWNED_PROMPT_GUI or descendant.Name == TAG_DOWNED_GUI then
		refreshDownedUi()
		return
	end
	if CollectionService:HasTag(descendant, TAG_DOWNED_PROMPT_GUI) or CollectionService:HasTag(descendant, TAG_DOWNED_GUI) then
		refreshDownedUi()
	end
end)

localPlayer.CharacterAdded:Connect(function()
	clearShownPrompts()
	task.defer(refreshDownedUi)
end)

localPlayer:GetAttributeChangedSignal("IsDowned"):Connect(function()
	updatePromptButtonLabels()
end)

UserInputService.LastInputTypeChanged:Connect(function()
	updatePromptButtonLabels()
end)

ProximityPromptService.PromptShown:Connect(function(prompt)
	if prompt.Name == "RevivePrompt" or prompt.Name == "CarryPrompt" or prompt.Name == "StompPrompt" then
		shownPrompts[prompt.Name] = prompt
		watchPromptTargetDownedState(prompt)
		watchPromptState(prompt)
		updatePromptButtons()
	end
end)

ProximityPromptService.PromptHidden:Connect(function(prompt)
	if prompt.Name == "RevivePrompt" or prompt.Name == "CarryPrompt" or prompt.Name == "StompPrompt" then
		if shownPrompts[prompt.Name] == prompt then
			shownPrompts[prompt.Name] = nil
		end
		updatePromptButtons()
	end
end)

-- K key self-kill: ProximityPrompts on the local character cannot be triggered by
-- the owning player, so we use direct input instead.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.KeyCode ~= Enum.KeyCode.K then return end
	if localPlayer:GetAttribute("IsDowned") ~= true then return end
	if actionRemote then
		actionRemote:FireServer({ action = "GiveUp" })
	end
end)
