local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)

local ALLOWED_PROMPTS = {
	BurglaryDoorPrompt = true,
	MarketHomePrompt = true,
}

local watchedPrompts = {}

local function hasRobbableDoorMarker(instance)
	local current = instance
	while current do
		if current:GetAttribute("IsBurglaryDoor") == true
			or current:GetAttribute("IsHomeDoor") == true
			or CollectionService:HasTag(current, BurglaryConfig.Tags.Door)
			or CollectionService:HasTag(current, BurglaryConfig.Tags.TestDoor) then
			return true
		end

		current = current.Parent
	end

	return false
end

local function isRobbableDoorPrompt(prompt)
	if not (prompt and prompt:IsA("ProximityPrompt")) then
		return false
	end

	if ALLOWED_PROMPTS[prompt.Name] then
		return false
	end

	return hasRobbableDoorMarker(prompt.Parent)
end

local function evaluatePrompt(prompt)
	if isRobbableDoorPrompt(prompt) and prompt.Enabled then
		prompt.Enabled = false
	end
end

local function watchPrompt(prompt)
	if watchedPrompts[prompt] then
		return
	end
	watchedPrompts[prompt] = true

	prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
		evaluatePrompt(prompt)
	end)

	prompt.AncestryChanged:Connect(function(_, parent)
		if not parent then
			watchedPrompts[prompt] = nil
			return
		end
		evaluatePrompt(prompt)
	end)

	if prompt.Parent then
		evaluatePrompt(prompt)
	end
end

for _, descendant in ipairs(Workspace:GetDescendants()) do
	if descendant:IsA("ProximityPrompt") then
		watchPrompt(descendant)
	end
end

Workspace.DescendantAdded:Connect(function(descendant)
	if descendant:IsA("ProximityPrompt") then
		watchPrompt(descendant)
	end
end)

ProximityPromptService.PromptShown:Connect(function(prompt)
	evaluatePrompt(prompt)
end)