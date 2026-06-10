-- Hides carry/stomp prompts on the local player's own character.
-- Hides the revive prompt on self unless the player is downed AND carries a bandage.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local localPlayer = Players.LocalPlayer

-- These are never shown to the owning player
local ALWAYS_HIDDEN = { CarryPrompt = true, StompPrompt = true, RevivePrompt = true, PickpocketPrompt = true }

local currentInventory = {} -- { [itemId] = amount }

local function hasSelfReviveItem()
	return (currentInventory.bandage or 0) > 0
end

local function isPromptOnLocalCharacter(prompt)
	local character = localPlayer.Character
	return character ~= nil and prompt ~= nil and prompt:IsDescendantOf(character)
end

-- Decide the correct Enabled state for the local player's own RevivePrompt.
-- Only show it when the player is downed AND has a bandage.
local function evaluateRevivePrompt(prompt)
	local isDowned = localPlayer:GetAttribute("IsDowned") == true
	local humanoid = localPlayer.Character and localPlayer.Character:FindFirstChildOfClass("Humanoid")
	local isInDownedHealthWindow = humanoid ~= nil and humanoid.Health > 0 and humanoid.Health <= 1
	local shouldShow = isDowned and isInDownedHealthWindow and hasSelfReviveItem()
	if prompt.Enabled ~= shouldShow then
		prompt.Enabled = shouldShow
	end
end

local function reEvaluateCharacterRevivePrompt()
	local character = localPlayer.Character
	if not character then return end
	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("ProximityPrompt") and desc.Name == "RevivePrompt" then
			evaluateRevivePrompt(desc)
		end
	end
end

local function watchRevivePrompt(prompt)
	-- Re-evaluate each time the server changes Enabled
	prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
		evaluateRevivePrompt(prompt)
	end)
	evaluateRevivePrompt(prompt)
end

local function watchHiddenPrompt(prompt)
	-- Force-hide whenever server re-enables it
	prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
		if prompt.Enabled then
			prompt.Enabled = false
		end
	end)
	prompt.Enabled = false
end

local function evaluateSelfKillPrompt(prompt)
	local shouldShow = isPromptOnLocalCharacter(prompt) and localPlayer:GetAttribute("IsDowned") == true
	if prompt.Enabled ~= shouldShow then
		prompt.Enabled = shouldShow
	end
end

local function watchSelfKillPrompt(prompt)
	prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
		evaluateSelfKillPrompt(prompt)
	end)
	evaluateSelfKillPrompt(prompt)
end

local function filterPromptsOnCharacter(character)
	character.DescendantAdded:Connect(function(descendant)
		if not descendant:IsA("ProximityPrompt") then return end
		if ALWAYS_HIDDEN[descendant.Name] then
			watchHiddenPrompt(descendant)
		elseif descendant.Name == "SelfKillPrompt" then
			watchSelfKillPrompt(descendant)
		end
	end)

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("ProximityPrompt") then
			if ALWAYS_HIDDEN[descendant.Name] then
				watchHiddenPrompt(descendant)
			elseif descendant.Name == "SelfKillPrompt" then
				watchSelfKillPrompt(descendant)
			end
		end
	end
end

-- Re-evaluate RevivePrompt when downed state changes (in case bandage status is already set)
localPlayer:GetAttributeChangedSignal("IsDowned"):Connect(reEvaluateCharacterRevivePrompt)
localPlayer:GetAttributeChangedSignal("IsDowned"):Connect(function()
	local character = localPlayer.Character
	if not character then return end
	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("ProximityPrompt") and desc.Name == "SelfKillPrompt" then
			evaluateSelfKillPrompt(desc)
		end
	end
end)

-- Track inventory via the existing InventoryUpdated remote
local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(InventoryRemotes.Updated)

local function onInventoryUpdated(snapshot)
	if typeof(snapshot) ~= "table" or typeof(snapshot.carried) ~= "table" then return end
	currentInventory = snapshot.carried
	reEvaluateCharacterRevivePrompt()
end

updatedRemote.OnClientEvent:Connect(onInventoryUpdated)

-- Request initial inventory snapshot
task.spawn(function()
	local snapshot = getSnapshotRemote:InvokeServer()
	if snapshot then
		onInventoryUpdated(snapshot)
	end
end)

localPlayer.CharacterAdded:Connect(filterPromptsOnCharacter)
if localPlayer.Character then
	filterPromptsOnCharacter(localPlayer.Character)
end

ProximityPromptService.PromptShown:Connect(function(prompt)
	if prompt.Name == "SelfKillPrompt" and not isPromptOnLocalCharacter(prompt) then
		prompt.Enabled = false
	end
end)
