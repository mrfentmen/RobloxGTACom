local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local InventoryService = {}

local DATASTORE_NAME = "PlayerInventory_v1"
local AUTOSAVE_SECONDS = 60
local PICKUP_HOLD_SECONDS = 0.15
local MAX_DROP_STACK = 10

local inventoryStore = DataStoreService:GetDataStore(DATASTORE_NAME)
local playerData = {}
local isDirty = {}
local deathConnections = {}
local remotes: any = {}

local function shallowCopyMap(source)
	local result = {}
	for key, value in pairs(source) do
		result[key] = value
	end
	return result
end

local function totalCount(map)
	local total = 0
	for _, amount in pairs(map) do
		total += amount
	end
	return total
end

local function clampAmount(value)
	if typeof(value) ~= "number" then
		return 0
	end
	value = math.floor(value)
	if value < 0 then
		return 0
	end
	if value > InventoryConfig.MAX_STACK then
		return InventoryConfig.MAX_STACK
	end
	return value
end

local function sanitizeInventoryMap(rawMap)
	local output = {}
	if typeof(rawMap) ~= "table" then
		return output
	end

	for itemId, amount in pairs(rawMap) do
		if typeof(itemId) == "string" and InventoryConfig.isValidItem(itemId) then
			local clamped = clampAmount(amount)
			if clamped > 0 then
				output[itemId] = clamped
			end
		end
	end

	return output
end

local function defaultData()
	return {
		carried = {},
		safe = {},
	}
end

local function sanitizeData(rawData)
	if typeof(rawData) ~= "table" then
		return defaultData()
	end

	local data = defaultData()
	data.carried = sanitizeInventoryMap(rawData.carried)
	data.safe = sanitizeInventoryMap(rawData.safe)
	return data
end

local function keyForPlayer(player)
	return string.format("u_%d", player.UserId)
end

local function markDirty(player)
	isDirty[player.UserId] = true
end

local function getState(player)
	return playerData[player.UserId]
end

local function getSnapshot(player)
	local state = getState(player)
	if not state then
		return defaultData()
	end
	return {
		carried = shallowCopyMap(state.carried),
		safe = shallowCopyMap(state.safe),
	}
end

local function pushUpdate(player)
	if not remotes.updated then
		return
	end
	remotes.updated:FireClient(player, getSnapshot(player))
end

local function availableCarrySpace(state)
	return math.max(0, InventoryConfig.MAX_CARRIED_TOTAL - totalCount(state.carried))
end

local function transferBetweenMaps(sourceMap, targetMap, itemId, requestAmount, maxTargetAddition)
	local amount = clampAmount(requestAmount)
	if amount <= 0 then
		return 0
	end

	local sourceAmount = sourceMap[itemId] or 0
	if sourceAmount <= 0 then
		return 0
	end

	local moveAmount = math.min(amount, sourceAmount)
	if maxTargetAddition then
		moveAmount = math.min(moveAmount, math.max(0, maxTargetAddition))
	end
	if moveAmount <= 0 then
		return 0
	end

	sourceAmount -= moveAmount
	if sourceAmount > 0 then
		sourceMap[itemId] = sourceAmount
	else
		sourceMap[itemId] = nil
	end

	targetMap[itemId] = (targetMap[itemId] or 0) + moveAmount
	return moveAmount
end

local function savePlayer(player)
	local state = getState(player)
	if not state then
		return false
	end

	local payload = {
		carried = shallowCopyMap(state.carried),
		safe = shallowCopyMap(state.safe),
	}

	local key = keyForPlayer(player)
	for attempt = 1, 3 do
		local ok = pcall(function()
			inventoryStore:UpdateAsync(key, function()
				return payload
			end)
		end)
		if ok then
			isDirty[player.UserId] = nil
			return true
		end
		task.wait(attempt)
	end

	warn("Inventory save failed for", player.Name, player.UserId)
	return false
end

local function loadPlayer(player)
	local key = keyForPlayer(player)
	local data = nil

	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return inventoryStore:GetAsync(key)
		end)
		if ok then
			data = result
			break
		end
		task.wait(attempt)
	end

	playerData[player.UserId] = sanitizeData(data)
	pushUpdate(player)
end

local function getDropPosition(player)
	local character = player.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	return root.Position
end

local function addToCarried(state, itemId, amount)
	local space = availableCarrySpace(state)
	local addAmount = math.min(clampAmount(amount), space)
	if addAmount <= 0 then
		return 0
	end
	state.carried[itemId] = (state.carried[itemId] or 0) + addAmount
	return addAmount
end

local function createDropPart(itemId, amount, basePosition)
	local part = Instance.new("Part")
	part.Name = InventoryConfig.getDisplayName(itemId)
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.SmoothPlastic
	part.Size = Vector3.new(1.2, 1.2, 1.2)
	part.Color = InventoryConfig.getDropColor(itemId)
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Position = basePosition + Vector3.new(math.random(-5, 5), 3, math.random(-5, 5))
	part.Parent = workspace
	part:SetAttribute("ItemId", itemId)
	part:SetAttribute("Amount", amount)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick up"
	prompt.ObjectText = string.format("%s x%d", InventoryConfig.getDisplayName(itemId), amount)
	prompt.HoldDuration = PICKUP_HOLD_SECONDS
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	prompt.Triggered:Connect(function(player)
		local state = getState(player)
		if not state then
			return
		end
		if part:GetAttribute("Claimed") then
			return
		end
		part:SetAttribute("Claimed", true)

		local storedItemId = part:GetAttribute("ItemId")
		local storedAmount = clampAmount(part:GetAttribute("Amount"))
		if typeof(storedItemId) ~= "string" or storedAmount <= 0 then
			part:Destroy()
			return
		end

		local added = addToCarried(state, storedItemId, storedAmount)
		if added > 0 then
			markDirty(player)
			if added == storedAmount then
				part:Destroy()
			else
				local remaining = storedAmount - added
				part:SetAttribute("Amount", remaining)
				prompt.ObjectText = string.format("%s x%d", InventoryConfig.getDisplayName(storedItemId), remaining)
				part:SetAttribute("Claimed", false)
			end
			pushUpdate(player)
		else
			part:SetAttribute("Claimed", false)
		end
	end)
end

local function dropItemStacks(player, itemId, amount)
	local basePosition = getDropPosition(player)
	if not basePosition then
		return
	end

	local remaining = clampAmount(amount)
	while remaining > 0 do
		local stack = math.min(remaining, MAX_DROP_STACK)
		createDropPart(itemId, stack, basePosition)
		remaining -= stack
	end
end

local function dropCarriedItem(player, itemId, amount)
	local state = getState(player)
	if not state then
		return 0
	end
	if not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local removed = transferBetweenMaps(state.carried, {}, itemId, amount)
	if removed > 0 then
		dropItemStacks(player, itemId, removed)
		markDirty(player)
		pushUpdate(player)
	end
	return removed
end

local function dropAllCarried(player)
	local state = getState(player)
	if not state then
		return
	end

	local hadDrops = false
	for itemId, amount in pairs(state.carried) do
		if amount > 0 then
			dropItemStacks(player, itemId, amount)
			hadDrops = true
		end
	end

	if hadDrops then
		state.carried = {}
		markDirty(player)
		pushUpdate(player)
		savePlayer(player)
	end
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	local itemId = payload.itemId
	local amount = clampAmount(payload.amount or 1)
	local state = getState(player)
	if not state then
		return
	end

	if action == "Deposit" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return
		end
		local moved = transferBetweenMaps(state.carried, state.safe, itemId, amount)
		if moved > 0 then
			markDirty(player)
			pushUpdate(player)
		end
		return
	end

	if action == "Withdraw" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return
		end
		local moved = transferBetweenMaps(state.safe, state.carried, itemId, amount, availableCarrySpace(state))
		if moved > 0 then
			markDirty(player)
			pushUpdate(player)
		end
		return
	end

	if action == "DropItem" then
		if typeof(itemId) ~= "string" then
			return
		end
		dropCarriedItem(player, itemId, amount)
		return
	end

	if action == "DropAll" then
		dropAllCarried(player)
		return
	end

	if action == "DebugGrant" and RunService:IsStudio() then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return
		end
		local added = addToCarried(state, itemId, amount)
		if added > 0 then
			markDirty(player)
			pushUpdate(player)
		end
		return
	end
end

local function hookCharacter(player)
	if deathConnections[player.UserId] then
		deathConnections[player.UserId]:Disconnect()
		deathConnections[player.UserId] = nil
	end

	local function onCharacter(character)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end
		humanoid.Died:Connect(function()
			dropAllCarried(player)
		end)
	end

	if player.Character then
		onCharacter(player.Character)
	end
	deathConnections[player.UserId] = player.CharacterAdded:Connect(onCharacter)
end

local function createRemotes()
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

	local getSnapshotRemote = folder:FindFirstChild(InventoryRemotes.GetSnapshot)
	if getSnapshotRemote and not getSnapshotRemote:IsA("RemoteFunction") then
		getSnapshotRemote:Destroy()
		getSnapshotRemote = nil
	end
	if not getSnapshotRemote then
		getSnapshotRemote = Instance.new("RemoteFunction")
		getSnapshotRemote.Name = InventoryRemotes.GetSnapshot
		getSnapshotRemote.Parent = folder
	end

	local actionRemote = folder:FindFirstChild(InventoryRemotes.Action)
	if actionRemote and not actionRemote:IsA("RemoteEvent") then
		actionRemote:Destroy()
		actionRemote = nil
	end
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = InventoryRemotes.Action
		actionRemote.Parent = folder
	end

	local updatedRemote = folder:FindFirstChild(InventoryRemotes.Updated)
	if updatedRemote and not updatedRemote:IsA("RemoteEvent") then
		updatedRemote:Destroy()
		updatedRemote = nil
	end
	if not updatedRemote then
		updatedRemote = Instance.new("RemoteEvent")
		updatedRemote.Name = InventoryRemotes.Updated
		updatedRemote.Parent = folder
	end

	remotes.getSnapshot = getSnapshotRemote
	remotes.action = actionRemote
	remotes.updated = updatedRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return getSnapshot(player)
	end
	actionRemote.OnServerEvent:Connect(handleAction)
end

local function autosaveLoop()
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				if isDirty[player.UserId] then
					savePlayer(player)
				end
			end
		end
	end)
end

function InventoryService.Init()
	createRemotes()

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
		hookCharacter(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		savePlayer(player)
		if deathConnections[player.UserId] then
			deathConnections[player.UserId]:Disconnect()
			deathConnections[player.UserId] = nil
		end
		playerData[player.UserId] = nil
		isDirty[player.UserId] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		loadPlayer(player)
		hookCharacter(player)
	end

	game:BindToClose(function()
		for _, player in ipairs(Players:GetPlayers()) do
			savePlayer(player)
		end
	end)

	autosaveLoop()
end

return InventoryService
