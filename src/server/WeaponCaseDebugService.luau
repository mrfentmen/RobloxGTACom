local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local InventoryService = require(script.Parent.InventoryService)

local WeaponCaseDebugService = {}

local WEAPON_CASE_TAG = "WeaponCase"
local PROMPT_NAME = "WeaponCaseDebugPrompt"
local LATCHES_TAG = "Latches"
local TOP_TAG = "Top"
local SPAWN_LOCATION_TAG = "SpawnLocation"
local PREVIEW_TOOLS_FOLDER_NAME = "WeaponCasePreviewTools"
local PROMPT_ROLL_LOCK_SECONDS = 4

local promptConnections = {}
local promptSourceByPrompt = {}
local focusRemote = nil

local function ensurePreviewToolsFolder()
	local folder = ReplicatedStorage:FindFirstChild(PREVIEW_TOOLS_FOLDER_NAME)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = PREVIEW_TOOLS_FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	return folder
end

local function findToolTemplateByItemId(itemId)
	if typeof(itemId) ~= "string" or itemId == "" then
		return nil
	end

	local wanted = string.lower(itemId)
	local roots = {
		ServerStorage:FindFirstChild("Tools"),
		ReplicatedStorage:FindFirstChild("Tools"),
	}

	for _, root in ipairs(roots) do
		if root then
			local direct = root:FindFirstChild(itemId, true)
			if direct and direct:IsA("Tool") then
				return direct
			end

			for _, descendant in ipairs(root:GetDescendants()) do
				if descendant:IsA("Tool") then
					local attrItemId = descendant:GetAttribute("ItemId")
					if typeof(attrItemId) == "string" and string.lower(attrItemId) == wanted then
						return descendant
					end

					local attrInventoryItemId = descendant:GetAttribute("InventoryItemId")
					if typeof(attrInventoryItemId) == "string" and string.lower(attrInventoryItemId) == wanted then
						return descendant
					end

					if string.lower(descendant.Name) == wanted then
						return descendant
					end
				end
			end
		end
	end

	return nil
end

local function ensurePreviewToolsForCases()
	local previewFolder = ensurePreviewToolsFolder()
	local uniqueItemIds = {}

	for _, caseDef in pairs(InventoryConfig.WeaponCases) do
		if typeof(caseDef) == "table" and typeof(caseDef.rewards) == "table" then
			for _, reward in ipairs(caseDef.rewards) do
				if typeof(reward) == "table" and typeof(reward.itemId) == "string" then
					uniqueItemIds[reward.itemId] = true
				end
			end
		end
	end

	for itemId in pairs(uniqueItemIds) do
		if not previewFolder:FindFirstChild(itemId) then
			local template = findToolTemplateByItemId(itemId)
			if template then
				local clone = template:Clone()
				clone.Name = itemId
				clone.Parent = previewFolder
			else
				warn(string.format("[WeaponCase Debug] Missing tool template for preview itemId=%s", itemId))
			end
		end
	end
end

local function ensureFocusRemote()
	if focusRemote and focusRemote.Parent then
		return focusRemote
	end

	local folder = ReplicatedStorage:FindFirstChild(InventoryRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = InventoryRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local remote = folder:FindFirstChild(InventoryRemotes.WeaponCaseFocus)
	if remote and not remote:IsA("RemoteEvent") then
		remote:Destroy()
		remote = nil
	end
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = InventoryRemotes.WeaponCaseFocus
		remote.Parent = folder
	end

	focusRemote = remote
	return remote
end

local function disconnectPrompt(prompt)
	local connection = promptConnections[prompt]
	if connection then
		connection:Disconnect()
		promptConnections[prompt] = nil
	end
	promptSourceByPrompt[prompt] = nil
end

local function resolvePromptParent(instance)
	if not instance or not instance.Parent then
		return nil
	end

	if instance:IsA("BasePart") then
		return instance
	end

	if instance:IsA("Model") then
		if instance.PrimaryPart then
			return instance.PrimaryPart
		end
		return instance:FindFirstChildWhichIsA("BasePart", true)
	end

	local model = instance:FindFirstAncestorWhichIsA("Model")
	if model then
		if model.PrimaryPart then
			return model.PrimaryPart
		end
		return model:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function tagCaseParts(caseInstance)
	if not caseInstance or not caseInstance.Parent then
		return
	end

	local caseModel = caseInstance:IsA("Model") and caseInstance or caseInstance:FindFirstAncestorOfClass("Model")
	if not caseModel then
		return
	end

	local latches = caseModel:FindFirstChild("Latches")
	if latches and latches:IsA("BasePart") then
		CollectionService:AddTag(latches, LATCHES_TAG)
	end

	local top = caseModel:FindFirstChild("Top")
	if top and top:IsA("BasePart") then
		CollectionService:AddTag(top, TOP_TAG)
	end

	local spawnLocation = caseModel:FindFirstChild("SpawnLocation")
	if spawnLocation and spawnLocation:IsA("BasePart") then
		CollectionService:AddTag(spawnLocation, SPAWN_LOCATION_TAG)
	end
end

local function pickWeightedReward(rewards)
	local totalWeight = 0
	for _, r in ipairs(rewards) do
		totalWeight += r.weight
	end
	local roll = math.random(1, totalWeight)
	local cumulative = 0
	for i, r in ipairs(rewards) do
		cumulative += r.weight
		if roll <= cumulative then
			return i, r
		end
	end
	return #rewards, rewards[#rewards]
end

local function resolveCaseModel(instance)
	if not instance then return nil end
	if instance:IsA("Model") then return instance end
	return instance:FindFirstAncestorOfClass("Model")
end

local function ensurePrompt(caseInstance)
	local promptParent = resolvePromptParent(caseInstance)
	if not promptParent then
		return
	end

	local prompt = promptParent:FindFirstChild(PROMPT_NAME)
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end

	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = PROMPT_NAME
		prompt.ActionText = "Debug Weapon Case"
		prompt.ObjectText = "Weapon Case"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptParent
	end

	promptSourceByPrompt[prompt] = caseInstance
	if promptConnections[prompt] then
		return
	end

	tagCaseParts(caseInstance)

	promptConnections[prompt] = prompt.Triggered:Connect(function(player)
		-- Hide the prompt for everyone while this roll sequence is active.
		prompt.Enabled = false
		task.delay(PROMPT_ROLL_LOCK_SECONDS, function()
			if prompt and prompt.Parent then
				prompt.Enabled = true
			end
		end)

		local sourceInstance = promptSourceByPrompt[prompt]
		local sourcePath = sourceInstance and sourceInstance:GetFullName() or "unknown"
		local parentPath = promptParent:GetFullName()
		warn(string.format("[WeaponCase Debug Prompt] player=%s source=%s promptParent=%s", player.Name, sourcePath, parentPath))

		-- Resolve rewards from the CaseId attribute on the model
		local caseModel = resolveCaseModel(sourceInstance)
		local rewards = nil
		local winnerIndex = nil
		local caseId = nil
		local winnerItemId = nil
		if caseModel then
			caseId = caseModel:GetAttribute("CaseId")
			if not InventoryConfig.isWeaponCaseId(caseId) then
				caseId = "streetcase"
				warn(string.format("[WeaponCase Debug Prompt] Missing/invalid CaseId on %s, defaulting to %s", caseModel:GetFullName(), caseId))
			end
			local caseDef = InventoryConfig.getWeaponCaseDefinition(caseId)
			if caseDef and caseDef.rewards then
				rewards = caseDef.rewards
				winnerIndex = pickWeightedReward(rewards)
				local winnerReward = rewards[winnerIndex]
				if winnerReward then
					winnerItemId = winnerReward.itemId
				end
			end
		end

		-- Actually grant the winning item to the player.
		if winnerItemId then
			local ok, destination = InventoryService.GrantCaseRewardItem(player, winnerItemId, 1)
			local rewardName = InventoryConfig.getDisplayName(winnerItemId)
			if ok and destination == "inventory" then
				InventoryService.SendNotice(player, string.format("Case reward: %s", rewardName))
			elseif ok and destination == "safe" then
				InventoryService.SendNotice(player, string.format("Case reward: %s (sent to safe)", rewardName))
			else
				InventoryService.SendNotice(player, "Case reward failed")
			end
		end

		local remote = ensureFocusRemote()
		if remote then
			remote:FireClient(player, {
				focusInstance = prompt.Parent,
				sourceInstance = sourceInstance,
				focusPrompt = prompt,
				caseId = caseId,
				rewards = rewards,
				winnerIndex = winnerIndex,
				winnerItemId = winnerItemId,
			})
		end
	end)

	prompt.Destroying:Connect(function()
		disconnectPrompt(prompt)
	end)
end

function WeaponCaseDebugService.Init()
	ensureFocusRemote()
	ensurePreviewToolsForCases()

	for _, caseInstance in ipairs(CollectionService:GetTagged(WEAPON_CASE_TAG)) do
		ensurePrompt(caseInstance)
	end

	CollectionService:GetInstanceAddedSignal(WEAPON_CASE_TAG):Connect(function(caseInstance)
		ensurePrompt(caseInstance)
	end)
end

return WeaponCaseDebugService
