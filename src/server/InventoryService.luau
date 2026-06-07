local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local FishingConfig = require(ReplicatedStorage.Shared.FishingConfig)
local BurglaryConfig = require(ReplicatedStorage.Shared.BurglaryConfig)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local AdminConfig = require(ReplicatedStorage.Shared.AdminConfig)
local DownedService = require(script.Parent.DownedService)
local MoneyService = require(script.Parent.MoneyService)
local JobService = require(script.Parent.JobService)
local ShieldService = require(script.Parent.ShieldService)
local CarService = require(script.Parent.CarService)

local InventoryService = {}

local DATASTORE_NAME = "PlayerInventory_v1"
local AUTOSAVE_SECONDS = 60
local PICKUP_TOUCH_COOLDOWN_SECONDS = 0.15
local BANDAGE_HEAL_AMOUNT = 50
local BANDAGE_ITEM_ID = "bandage"
local BODY_ARMOR_ITEM_ID = "bodyarmor"
local MAX_DROP_STACK = 10
local MAX_EQUIPPED_TOOL_SLOTS = 4
local SAFE_TAG = "Safe"
local SAFE_TEST_TAG = "TestSafe"
local WEAPON_VENDOR_TAG = "WeaponVendor"
local DEBUG_WEAPON_VENDOR_FLOW = false
local WEAPON_CASE_PUSH_DELAY_SECONDS = 6.5  -- delay inventory update until after roulette + close animation
local REPAIR_TABLE_TAG = "RepairTable"
local PAWN_SHOP_TAG = "PawnShop"
local SHOP_TAG = "shop"
local LEGACY_STORE_TAG = "Store"
local SHOP_TYPE_AMMO_TAG = "ammo"
local SHOP_TYPE_FISHING_TAG = "fishing"
local SHOP_TYPE_HACKING_TAG = "hacking"

local inventoryStore = require(script.Parent:WaitForChild("DataStoreAdapter")).GetDataStore(DATASTORE_NAME)
local playerData = {}
local isDirty = {}
local deathConnections = {}
local safeAccessUntil = {}
local safeAccessTarget = {}
local safeExternalAccessUntil = {}
local safeExternalAccessTarget = {}
local safeOwnerByInstance = {}
local safePromptConnections = {}
local vendorAccessUntil = {}
local vendorAccessTarget = {}
local vendorPromptConnections = {}
local vendorPromptInstances = {}
local repairAccessUntil = {}
local repairAccessTarget = {}
local repairPromptConnections = {}
local pawnAccessUntil = {}
local pawnAccessTarget = {}
local pawnPromptConnections = {}
local storeAccessUntil = {}
local storeAccessTarget = {}
local storeAccessType = {}
local storePromptConnections = {}
local runtimeToolTemplatesByItemId = {}
local caseIdByProductId = {}
local remotes: any = {}

local function logWeaponVendor(message)
	if not DEBUG_WEAPON_VENDOR_FLOW then
		return
	end
	print(string.format("[WeaponVendorFlow][Server] %s", tostring(message)))
end

local function shallowCopyMap(source)
	local result = {}
	for key, value in pairs(source) do
		result[key] = value
	end
	return result
end

local function _totalCount(map)
	local total = 0
	for _, amount in pairs(map) do
		total += amount
	end
	return total
end

local function occupiedSlotCount(map)
	local total = 0
	for _, amount in pairs(map) do
		if typeof(amount) == "number" and amount > 0 then
			total += 1
		end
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

local function clampAmountForItem(itemId, value)
	if typeof(value) ~= "number" then
		return 0
	end
	local result = math.floor(value)
	if result < 0 then
		return 0
	end

	local maxForItem = InventoryConfig.getMaxStack(itemId)
	if result > maxForItem then
		return maxForItem
	end

	return result
end

local function getPositiveWholeAmount(value)
	if typeof(value) ~= "number" then
		return 0
	end
	local result = math.floor(value)
	if result < 0 then
		return 0
	end
	return result
end

local function clampRemovalAmountForItem(itemId, value)
	local result = getPositiveWholeAmount(value)
	if result <= 0 then
		return 0
	end
	if InventoryConfig.getCategory(itemId) == "ammo" then
		return result
	end
	local maxForItem = InventoryConfig.getMaxStack(itemId)
	if result > maxForItem then
		return maxForItem
	end
	return result
end

local function sanitizeInventoryMap(rawMap)
	local output = {}
	if typeof(rawMap) ~= "table" then
		return output
	end

	for itemId, amount in pairs(rawMap) do
		if typeof(itemId) == "string" and InventoryConfig.isValidItem(itemId) then
			local clamped = clampAmountForItem(itemId, amount)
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
		weaponMeta = {},
		fishSizeMeta = {},
	}
end

local function sanitizeFishSizeMeta(rawMeta, carriedMap)
	local output = {}
	if typeof(rawMeta) ~= "table" then
		return output
	end

	for itemId, entries in pairs(rawMeta) do
		if typeof(itemId) == "string" and InventoryConfig.getCategory(itemId) == "fish" and typeof(entries) == "table" then
			local carriedAmount = clampAmountForItem(itemId, carriedMap[itemId] or 0)
			if carriedAmount > 0 then
				local queue = {}
				for _, value in ipairs(entries) do
					if #queue >= carriedAmount then
						break
					end
					local multiplier = tonumber(value)
					if multiplier then
						multiplier = math.clamp(math.floor(multiplier), 1, 5)
						table.insert(queue, multiplier)
					end
				end
				if #queue > 0 then
					output[itemId] = queue
				end
			end
		end
	end

	return output
end

local function sanitizeWeaponMeta(rawMeta)
	local output = {}
	if typeof(rawMeta) ~= "table" then
		return output
	end

	local function isDurableItem(itemId)
		return InventoryConfig.isWeaponItem(itemId) or FishingConfig.isRodItemId(itemId)
	end

	local function getDurableMax(itemId)
		if InventoryConfig.isWeaponItem(itemId) then
			return InventoryConfig.getWeaponMaxDurability(itemId)
		end
		if FishingConfig.isRodItemId(itemId) then
			return FishingConfig.getRodMaxDurability(itemId)
		end
		return 100
	end

	local function clampLocal(itemId, durability, maxDurability)
		local maxDur = maxDurability
		if typeof(maxDur) ~= "number" or maxDur <= 0 then
			maxDur = InventoryConfig.getWeaponMaxDurability(itemId)
		end
		local value = durability
		if typeof(value) ~= "number" then
			value = maxDur
		end
		value = math.floor(value)
		if value < 0 then
			return 0
		end
		if value > maxDur then
			return maxDur
		end
		return value
	end

	for itemId, meta in pairs(rawMeta) do
		if typeof(itemId) == "string" and isDurableItem(itemId) and typeof(meta) == "table" then
			local maxDurability = clampLocal(itemId, meta.maxDurability, getDurableMax(itemId))
			local durability = clampLocal(itemId, meta.durability, maxDurability)
			output[itemId] = {
				maxDurability = maxDurability,
				durability = durability,
			}
		end
	end

	return output
end

local function sanitizeData(rawData)
	if typeof(rawData) ~= "table" then
		return defaultData()
	end

	local data = defaultData()
	data.carried = sanitizeInventoryMap(rawData.carried)
	data.safe = sanitizeInventoryMap(rawData.safe)
	data.weaponMeta = sanitizeWeaponMeta(rawData.weaponMeta)
	data.fishSizeMeta = sanitizeFishSizeMeta(rawData.fishSizeMeta, data.carried)
	return data
end

local function ensureFishSizeQueue(state, itemId)
	if not state or InventoryConfig.getCategory(itemId) ~= "fish" then
		return nil
	end
	state.fishSizeMeta = state.fishSizeMeta or {}
	local queue = state.fishSizeMeta[itemId]
	if typeof(queue) ~= "table" then
		queue = {}
		state.fishSizeMeta[itemId] = queue
	end
	return queue
end

local function normalizeFishSizeQueueToCarried(state, itemId)
	if not state or InventoryConfig.getCategory(itemId) ~= "fish" then
		return
	end
	local queue = ensureFishSizeQueue(state, itemId)
	if not queue then
		return
	end
	local carriedAmount = clampAmountForItem(itemId, state.carried[itemId] or 0)
	for i = #queue, 1, -1 do
		if i > carriedAmount then
			table.remove(queue, i)
		else
			local multiplier = tonumber(queue[i])
			if not multiplier then
				queue[i] = 1
			else
				queue[i] = math.clamp(math.floor(multiplier), 1, 5)
			end
		end
	end
	if #queue <= 0 then
		state.fishSizeMeta[itemId] = nil
	end
end

local function appendFishSizeEntries(state, itemId, count, multiplier)
	if not state or InventoryConfig.getCategory(itemId) ~= "fish" then
		return
	end
	local queue = ensureFishSizeQueue(state, itemId)
	if not queue then
		return
	end
	local amount = math.max(0, math.floor(tonumber(count) or 0))
	if amount <= 0 then
		return
	end
	local resolvedMultiplier = tonumber(multiplier)
	if not resolvedMultiplier then
		resolvedMultiplier = 1
	end
	resolvedMultiplier = math.clamp(math.floor(resolvedMultiplier), 1, 5)
	for _ = 1, amount do
		table.insert(queue, resolvedMultiplier)
	end
	normalizeFishSizeQueueToCarried(state, itemId)
end

local function popFishSizeEntries(state, itemId, count)
	local multipliers = {}
	if not state or InventoryConfig.getCategory(itemId) ~= "fish" then
		return multipliers
	end
	local queue = ensureFishSizeQueue(state, itemId)
	if not queue then
		return multipliers
	end
	local amount = math.max(0, math.floor(tonumber(count) or 0))
	for _ = 1, amount do
		if #queue <= 0 then
			break
		end
		table.insert(multipliers, table.remove(queue, 1))
	end
	if #queue <= 0 then
		state.fishSizeMeta[itemId] = nil
	end
	return multipliers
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

local function normalizeItemId(raw)
	if typeof(raw) ~= "string" then
		return nil
	end
	-- exact match first
	if InventoryConfig.isValidItem(raw) then
		return raw
	end
	-- try lowercase with spaces stripped (e.g. "Pistol Ammo" -> "pistolammo")
	local folded = string.lower(raw):gsub("%s+", "")
	if InventoryConfig.isValidItem(folded) then
		return folded
	end
	return nil
end

local function inferItemIdFromTool(tool)
	local resolved

	resolved = normalizeItemId(tool:GetAttribute("ItemId"))
	if resolved then return resolved end

	resolved = normalizeItemId(tool:GetAttribute("InventoryItemId"))
	if resolved then return resolved end

	resolved = normalizeItemId(tool.Name)
	if resolved then return resolved end

	return nil
end

local function getToolContainers(player)
	local containers = {}
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	return containers
end

local function resolveToolImageId(tool)
	if not tool or not tool:IsA("Tool") then
		return ""
	end

	if typeof(tool.TextureId) == "string" and tool.TextureId ~= "" then
		return tool.TextureId
	end

	for _, descendant in ipairs(tool:GetDescendants()) do
		if descendant:IsA("Decal") or descendant:IsA("Texture") then
			if typeof(descendant.Texture) == "string" and descendant.Texture ~= "" then
				return descendant.Texture
			end
		elseif descendant:IsA("SpecialMesh") then
			if typeof(descendant.TextureId) == "string" and descendant.TextureId ~= "" then
				return descendant.TextureId
			end
		end
	end

	return ""
end

local function normalizeAssetId(raw)
	if typeof(raw) ~= "string" then
		return ""
	end
	if raw == "" then
		return ""
	end
	if string.find(raw, "rbxassetid://", 1, true) == 1 then
		return raw
	end
	if tonumber(raw) ~= nil then
		return "rbxassetid://" .. raw
	end
	return raw
end

local function resolveImageId(instance)
	if not instance then
		return ""
	end

	if instance:IsA("Tool") then
		local toolImage = resolveToolImageId(instance)
		if toolImage ~= "" then
			return normalizeAssetId(toolImage)
		end
	end

	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		if typeof(instance.Image) == "string" and instance.Image ~= "" then
			return normalizeAssetId(instance.Image)
		end
	end

	for _, descendant in ipairs(instance:GetDescendants()) do
		if descendant:IsA("Decal") or descendant:IsA("Texture") then
			if typeof(descendant.Texture) == "string" and descendant.Texture ~= "" then
				return normalizeAssetId(descendant.Texture)
			end
		elseif descendant:IsA("SpecialMesh") then
			if typeof(descendant.TextureId) == "string" and descendant.TextureId ~= "" then
				return normalizeAssetId(descendant.TextureId)
			end
		elseif descendant:IsA("ImageLabel") or descendant:IsA("ImageButton") then
			if typeof(descendant.Image) == "string" and descendant.Image ~= "" then
				return normalizeAssetId(descendant.Image)
			end
		end
	end

	return ""
end

local function findInventoryResourceTemplate(itemId)
	local inventoryResources = ServerStorage:FindFirstChild("InventoryResources")
	if not inventoryResources then
		return nil
	end

	local category = InventoryConfig.getCategory(itemId)
	if category == "fish" then
		local fishTemplate = inventoryResources:FindFirstChild("FishTemplate", true)
		if fishTemplate then
			return fishTemplate
		end
	end

	local direct = inventoryResources:FindFirstChild(itemId, true)
	if direct then
		return direct
	end

	return nil
end

local function ensureReplicatedInventoryResources()
	local sourceResources = ServerStorage:FindFirstChild("InventoryResources")
	if not sourceResources then
		return
	end

	local replicatedResources = ReplicatedStorage:FindFirstChild("InventoryResources")
	if replicatedResources and not replicatedResources:IsA("Folder") then
		replicatedResources:Destroy()
		replicatedResources = nil
	end
	if not replicatedResources then
		replicatedResources = Instance.new("Folder")
		replicatedResources.Name = "InventoryResources"
		replicatedResources.Parent = ReplicatedStorage
	end

	local fishTemplate = sourceResources:FindFirstChild("FishTemplate", true)
	if fishTemplate then
		local existing = replicatedResources:FindFirstChild("FishTemplate", true)
		if existing then
			existing:Destroy()
		end

		local ok, cloned = pcall(function()
			return fishTemplate:Clone()
		end)
		if ok and cloned then
			cloned.Name = "FishTemplate"
			cloned.Parent = replicatedResources
		end
	end
end

local findToolByItemId -- forward declaration; assigned below
local resolveToolTemplate -- forward declaration; assigned below

local function getSnapshotItemImage(player, itemId)
	local liveTool = findToolByItemId(player, itemId)
	local liveImage = resolveImageId(liveTool)
	if liveImage ~= "" then
		return liveImage
	end

	local template = resolveToolTemplate(itemId)
	local templateImage = resolveImageId(template)
	if templateImage ~= "" then
		return templateImage
	end

	local resourceTemplate = findInventoryResourceTemplate(itemId)
	local resourceImage = resolveImageId(resourceTemplate)
	if resourceImage ~= "" then
		return resourceImage
	end

	return ""
end

local function countEquippedInventoryTools(player)
	local count = 0
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local itemId = inferItemIdFromTool(child)
				if itemId and InventoryConfig.isValidItem(itemId) then
					count += 1
				end
			end
		end
	end
	return count
end

local function getEquippedItemMap(player)
	local equipped = {}
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local itemId = inferItemIdFromTool(child)
				if itemId and InventoryConfig.isValidItem(itemId) then
					equipped[itemId] = true
				end
			end
		end
	end
	return equipped
end

local function clampWeaponDurability(itemId, durability, maxDurability)
	local maxDur = maxDurability
	if typeof(maxDur) ~= "number" or maxDur <= 0 then
		if InventoryConfig.isWeaponItem(itemId) then
			maxDur = InventoryConfig.getWeaponMaxDurability(itemId)
		elseif FishingConfig.isRodItemId(itemId) then
			maxDur = FishingConfig.getRodMaxDurability(itemId)
		else
			maxDur = 100
		end
	end

	local value = durability
	if typeof(value) ~= "number" then
		value = maxDur
	end
	value = math.floor(value)
	if value < 0 then
		return 0
	end
	if value > maxDur then
		return maxDur
	end
	return value
end

local function applyWeaponStatsToTool(tool, itemId, durability, maxDurability)
	if not InventoryConfig.isWeaponItem(itemId) and not FishingConfig.isRodItemId(itemId) then
		return
	end

	local maxDur = maxDurability
	if typeof(maxDur) ~= "number" or maxDur <= 0 then
		maxDur = InventoryConfig.getWeaponMaxDurability(itemId)
	end
	local currentDur = clampWeaponDurability(itemId, durability, maxDur)

	tool:SetAttribute("MaxDurability", maxDur)
	tool:SetAttribute("Durability", currentDur)
	tool:SetAttribute("Broken", currentDur <= 0)

	if InventoryConfig.isWeaponItem(itemId) then
		local currentValue = InventoryConfig.getWeaponValueForDurability(itemId, currentDur, maxDur)
		tool:SetAttribute("BaseValue", InventoryConfig.getWeaponBaseValue(itemId))
		tool:SetAttribute("CurrentValue", currentValue)
	end
end

local function getDurableItemMaxDurability(itemId)
	if InventoryConfig.isWeaponItem(itemId) then
		return InventoryConfig.getWeaponMaxDurability(itemId)
	end
	if FishingConfig.isRodItemId(itemId) then
		return FishingConfig.getRodMaxDurability(itemId)
	end
	return nil
end

local function forceUnequipTool(player, tool)
	if not player then
		return
	end
	local character = player.Character
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid:UnequipTools()
		end
	end

	local backpack = player:FindFirstChildOfClass("Backpack")
	if tool and backpack and tool.Parent == character then
		tool.Parent = backpack
	end
end

local function bindDurabilityEquipGuard(player, tool, itemId)
	if not tool or not tool:IsA("Tool") then
		return
	end
	local maxDurabilityDefault = getDurableItemMaxDurability(itemId)
	if not maxDurabilityDefault then
		return
	end
	if tool:GetAttribute("DurabilityEquipGuardBound") == true then
		return
	end
	tool:SetAttribute("DurabilityEquipGuardBound", true)

	tool.Equipped:Connect(function()
		if not player or not player.Parent then
			return
		end
		local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), maxDurabilityDefault)
		local durability = clampWeaponDurability(itemId, tool:GetAttribute("Durability"), maxDurability)
		if durability <= 0 then
			applyWeaponStatsToTool(tool, itemId, durability, maxDurability)
			task.defer(function()
				forceUnequipTool(player, tool)
			end)
			sendNotice(player, string.format("%s is broken. Repair it before equipping.", InventoryConfig.getDisplayName(itemId)))
		end
	end)
end

local function getWeaponMetaFromTool(tool, itemId)
	if not InventoryConfig.isWeaponItem(itemId) and not FishingConfig.isRodItemId(itemId) then
		return nil
	end

	local defaultMaxDurability = InventoryConfig.isWeaponItem(itemId)
		and InventoryConfig.getWeaponMaxDurability(itemId)
		or FishingConfig.getRodMaxDurability(itemId)
	local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), defaultMaxDurability)
	local durability = clampWeaponDurability(itemId, tool:GetAttribute("Durability"), maxDurability)
	return {
		maxDurability = maxDurability,
		durability = durability,
	}
end

local function serializeWeaponMetaFromPlayer(player)
	local output = {}
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local itemId = inferItemIdFromTool(child)
				if itemId and (InventoryConfig.isWeaponItem(itemId) or FishingConfig.isRodItemId(itemId)) then
					local meta = getWeaponMetaFromTool(child, itemId)
					if meta then
						output[itemId] = meta
					end
				end
			end
		end
	end
	return output
end

findToolByItemId = function(player, itemId)
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and inferItemIdFromTool(child) == itemId then
				return child
			end
		end
	end
	return nil
end

local function playerHasToolItemId(player, requiredItemId)
	local wanted = string.lower(requiredItemId)
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local toolItemId = inferItemIdFromTool(child)
				if toolItemId and string.lower(toolItemId) == wanted then
					return true
				end
			end
		end
	end
	return false
end

-- resolveToolTemplate forward-declared above

local function getCarriedMapFromTools(player)
	local carried = {}
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				local itemId = inferItemIdFromTool(child)
				if itemId then
					local amount = clampAmountForItem(itemId, child:GetAttribute("Amount") or 1)
					if amount <= 0 then
						amount = 1
					end
					carried[itemId] = (carried[itemId] or 0) + amount
				end
			end
		end
	end
	return carried
end

local function getCombinedCarriedMap(player, state)
	local carried = {}
	if state and typeof(state.carried) == "table" then
		for itemId, amount in pairs(state.carried) do
			local clamped = InventoryConfig.getCategory(itemId) == "ammo"
				and getPositiveWholeAmount(amount)
				or clampAmountForItem(itemId, amount)
			if clamped > 0 then
				carried[itemId] = clamped
			end
		end
	end

	local toolsMap = getCarriedMapFromTools(player)
	for itemId, amount in pairs(toolsMap) do
		local nextAmount = (carried[itemId] or 0) + amount
		carried[itemId] = InventoryConfig.getCategory(itemId) == "ammo"
			and getPositiveWholeAmount(nextAmount)
			or clampAmountForItem(itemId, nextAmount)
	end

	return carried
end

local function getTotalCarriedAmountForItem(player, state, itemId)
	local total = 0
	if state and typeof(state.carried) == "table" then
		total += getPositiveWholeAmount(state.carried[itemId])
	end

	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and inferItemIdFromTool(child) == itemId then
				local toolAmount = getPositiveWholeAmount(child:GetAttribute("Amount"))
				if toolAmount <= 0 then
					toolAmount = 1
				end
				total += toolAmount
			end
		end
	end

	return total
end

local function availableCarrySpaceForPlayer(player, state)
	local carried = getCombinedCarriedMap(player, state)
	return math.max(0, InventoryConfig.MAX_CARRIED_TOTAL - occupiedSlotCount(carried))
end

local function availableCarryAmountForItem(player, state, itemId)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local carried = getCombinedCarriedMap(player, state)
	local currentAmount = clampAmountForItem(itemId, carried[itemId] or 0)
	local freeSlots = availableCarrySpaceForPlayer(player, state)
	if InventoryConfig.requiresFreeSlotForAdd(itemId) and freeSlots <= 0 then
		return 0
	end
	local remainingInStack = math.max(0, InventoryConfig.getMaxStack(itemId) - currentAmount)
	if remainingInStack <= 0 then
		return 0
	end

	if currentAmount > 0 then
		return remainingInStack
	end

	if freeSlots <= 0 then
		return 0
	end

	return remainingInStack
end

local function itemUsesToolRepresentation(itemId)
	if not InventoryConfig.usesTool(itemId) then
		return false
	end
	return resolveToolTemplate(itemId) ~= nil
end

local function buildPlaceholderToolTemplate(itemId)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return nil
	end
	if not InventoryConfig.usesTool(itemId) then
		return nil
	end

	local tool = Instance.new("Tool")
	tool.Name = InventoryConfig.getDisplayName(itemId)
	tool.RequiresHandle = true
	tool.CanBeDropped = true
	tool:SetAttribute("ItemId", itemId)
	tool:SetAttribute("InventoryItemId", itemId)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Material = Enum.Material.SmoothPlastic
	handle.Color = InventoryConfig.getDropColor(itemId)
	handle.CanCollide = false
	handle.CanTouch = false
	handle.CanQuery = false
	handle.Massless = true
	handle.Parent = tool

	if itemId == BANDAGE_ITEM_ID then
		handle.Size = Vector3.new(1, 0.35, 1)
		return tool
	end

	if itemId == "grenade" then
		tool.GripForward = Vector3.new(0, 0, -1)
		tool.GripRight = Vector3.new(1, 0, 0)
		tool.GripUp = Vector3.new(0, 1, 0)
		tool.GripPos = Vector3.new(0, -0.12, 0.05)
		tool:SetAttribute("WeaponCategory", "grenade")

		handle.Shape = Enum.PartType.Ball
		handle.Material = Enum.Material.Metal
		handle.Size = Vector3.new(0.85, 0.85, 0.85)

		local pin = Instance.new("Part")
		pin.Name = "Pin"
		pin.Size = Vector3.new(0.08, 0.32, 0.08)
		pin.Material = Enum.Material.Metal
		pin.Color = Color3.fromRGB(220, 220, 220)
		pin.CanCollide = false
		pin.CanTouch = false
		pin.CanQuery = false
		pin.Massless = true
		pin.CFrame = handle.CFrame * CFrame.new(0, 0.52, 0)
		pin.Parent = tool

		local ring = Instance.new("Part")
		ring.Name = "Ring"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.04, 0.28, 0.28)
		ring.Material = Enum.Material.Metal
		ring.Color = Color3.fromRGB(210, 210, 210)
		ring.CanCollide = false
		ring.CanTouch = false
		ring.CanQuery = false
		ring.Massless = true
		ring.CFrame = handle.CFrame * CFrame.new(0.19, 0.52, 0) * CFrame.Angles(0, 0, math.rad(90))
		ring.Parent = tool

		for _, extraPart in ipairs({ pin, ring }) do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = extraPart
			weld.Parent = handle
		end

		return tool
	end

	if itemId == "pistol" then
		tool.GripForward = Vector3.new(0, 0, -1)
		tool.GripRight = Vector3.new(1, 0, 0)
		tool.GripUp = Vector3.new(0, 1, 0)
		tool.GripPos = Vector3.new(0.1, -0.15, -0.2)
		tool:SetAttribute("WeaponCategory", "pistol")
		handle.Size = Vector3.new(1.2, 0.7, 1.8)

		local barrel = Instance.new("Part")
		barrel.Name = "Barrel"
		barrel.Size = Vector3.new(0.35, 0.35, 1.2)
		barrel.Material = Enum.Material.Metal
		barrel.Color = Color3.fromRGB(34, 37, 46)
		barrel.CanCollide = false
		barrel.CanTouch = false
		barrel.CanQuery = false
		barrel.Massless = true
		barrel.CFrame = handle.CFrame * CFrame.new(0, 0.15, -1.2)
		barrel.Parent = tool

		local grip = Instance.new("Part")
		grip.Name = "Grip"
		grip.Size = Vector3.new(0.45, 0.9, 0.45)
		grip.Material = Enum.Material.SmoothPlastic
		grip.Color = Color3.fromRGB(64, 49, 40)
		grip.CanCollide = false
		grip.CanTouch = false
		grip.CanQuery = false
		grip.Massless = true
		grip.CFrame = handle.CFrame * CFrame.new(0, -0.55, 0.3) * CFrame.Angles(0, 0, math.rad(18))
		grip.Parent = tool

		local muzzle = Instance.new("Attachment")
		muzzle.Name = "MuzzleAttachment"
		muzzle.Position = Vector3.new(0, 0.15, -1.75)
		muzzle.Parent = handle

		for _, extraPart in ipairs({ barrel, grip }) do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = extraPart
			weld.Parent = handle
		end

		return tool
	end

	if itemId == "pump" then
		tool:SetAttribute("WeaponCategory", "pump")
		return tool
	end

	if itemId == "tactical" then
		tool:SetAttribute("WeaponCategory", "tactical")
		return tool
	end

	if itemId == "doublebarrel" then
		tool:SetAttribute("WeaponCategory", "doublebarrel")
		return tool
	end

	if itemId == "shotgun" then
		tool.GripForward = Vector3.new(0, 0, -1)
		tool.GripRight = Vector3.new(1, 0, 0)
		tool.GripUp = Vector3.new(0, 1, 0)
		tool.GripPos = Vector3.new(0, -0.12, 0.4)
		tool:SetAttribute("WeaponCategory", "pump")
		handle.Size = Vector3.new(1.4, 0.7, 4.2)

		local barrel = Instance.new("Part")
		barrel.Name = "Barrel"
		barrel.Size = Vector3.new(0.55, 0.55, 1.8)
		barrel.Material = Enum.Material.Metal
		barrel.Color = Color3.fromRGB(34, 37, 46)
		barrel.CanCollide = false
		barrel.CanTouch = false
		barrel.CanQuery = false
		barrel.Massless = true
		barrel.CFrame = handle.CFrame * CFrame.new(0, 0.1, -2.8)
		barrel.Parent = tool

		local stock = Instance.new("Part")
		stock.Name = "Stock"
		stock.Size = Vector3.new(0.5, 1.0, 1.4)
		stock.Material = Enum.Material.Wood
		stock.Color = Color3.fromRGB(120, 80, 50)
		stock.CanCollide = false
		stock.CanTouch = false
		stock.CanQuery = false
		stock.Massless = true
		stock.CFrame = handle.CFrame * CFrame.new(0, -0.1, 2.4) * CFrame.Angles(0, 0, math.rad(6))
		stock.Parent = tool

		local pistolGrip = Instance.new("Part")
		pistolGrip.Name = "PistolGrip"
		pistolGrip.Size = Vector3.new(0.5, 0.9, 0.5)
		pistolGrip.Material = Enum.Material.SmoothPlastic
		pistolGrip.Color = Color3.fromRGB(64, 49, 40)
		pistolGrip.CanCollide = false
		pistolGrip.CanTouch = false
		pistolGrip.CanQuery = false
		pistolGrip.Massless = true
		pistolGrip.CFrame = handle.CFrame * CFrame.new(0, -0.6, 0.6) * CFrame.Angles(0, 0, math.rad(14))
		pistolGrip.Parent = tool

		local muzzle = Instance.new("Attachment")
		muzzle.Name = "MuzzleAttachment"
		muzzle.Position = Vector3.new(0, 0.1, -3.6)
		muzzle.Parent = handle

		for _, extraPart in ipairs({ barrel, stock, pistolGrip }) do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = extraPart
			weld.Parent = handle
		end

		return tool
	end

	if itemId == "ar" then
		tool.GripForward = Vector3.new(0, 0, -1)
		tool.GripRight = Vector3.new(1, 0, 0)
		tool.GripUp = Vector3.new(0, 1, 0)
		tool.GripPos = Vector3.new(0, -0.1, 0.2)
		tool:SetAttribute("WeaponCategory", "ar")
		handle.Size = Vector3.new(1.3, 0.65, 3.6)

		local barrel = Instance.new("Part")
		barrel.Name = "Barrel"
		barrel.Size = Vector3.new(0.42, 0.42, 1.4)
		barrel.Material = Enum.Material.Metal
		barrel.Color = Color3.fromRGB(34, 40, 34)
		barrel.CanCollide = false ; barrel.CanTouch = false ; barrel.CanQuery = false ; barrel.Massless = true
		barrel.CFrame = handle.CFrame * CFrame.new(0, 0.08, -2.4)
		barrel.Parent = tool

		local mag = Instance.new("Part")
		mag.Name = "Magazine"
		mag.Size = Vector3.new(0.55, 1.1, 0.55)
		mag.Material = Enum.Material.SmoothPlastic
		mag.Color = Color3.fromRGB(50, 60, 50)
		mag.CanCollide = false ; mag.CanTouch = false ; mag.CanQuery = false ; mag.Massless = true
		mag.CFrame = handle.CFrame * CFrame.new(0, -0.65, 0.3) * CFrame.Angles(0, 0, math.rad(4))
		mag.Parent = tool

		local stock = Instance.new("Part")
		stock.Name = "Stock"
		stock.Size = Vector3.new(0.45, 0.7, 1.0)
		stock.Material = Enum.Material.SmoothPlastic
		stock.Color = Color3.fromRGB(55, 65, 55)
		stock.CanCollide = false ; stock.CanTouch = false ; stock.CanQuery = false ; stock.Massless = true
		stock.CFrame = handle.CFrame * CFrame.new(0, -0.05, 2.1)
		stock.Parent = tool

		local muzzle = Instance.new("Attachment")
		muzzle.Name = "MuzzleAttachment"
		muzzle.Position = Vector3.new(0, 0.08, -3.1)
		muzzle.Parent = handle

		for _, extraPart in ipairs({ barrel, mag, stock }) do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = extraPart
			weld.Parent = handle
		end

		return tool
	end

	if itemId == "sniper" then
		tool.GripForward = Vector3.new(0, 0, -1)
		tool.GripRight = Vector3.new(1, 0, 0)
		tool.GripUp = Vector3.new(0, 1, 0)
		tool.GripPos = Vector3.new(0, -0.08, 0.6)
		tool:SetAttribute("WeaponCategory", "sniper")
		handle.Size = Vector3.new(1.1, 0.6, 5.0)

		local barrel = Instance.new("Part")
		barrel.Name = "Barrel"
		barrel.Size = Vector3.new(0.3, 0.3, 2.4)
		barrel.Material = Enum.Material.Metal
		barrel.Color = Color3.fromRGB(25, 28, 36)
		barrel.CanCollide = false ; barrel.CanTouch = false ; barrel.CanQuery = false ; barrel.Massless = true
		barrel.CFrame = handle.CFrame * CFrame.new(0, 0.06, -3.4)
		barrel.Parent = tool

		local scope = Instance.new("Part")
		scope.Name = "Scope"
		scope.Size = Vector3.new(0.38, 0.7, 1.5)
		scope.Material = Enum.Material.SmoothPlastic
		scope.Color = Color3.fromRGB(30, 30, 30)
		scope.CanCollide = false ; scope.CanTouch = false ; scope.CanQuery = false ; scope.Massless = true
		scope.CFrame = handle.CFrame * CFrame.new(0, 0.45, 0)
		scope.Parent = tool

		local stock = Instance.new("Part")
		stock.Name = "Stock"
		stock.Size = Vector3.new(0.5, 0.85, 1.6)
		stock.Material = Enum.Material.Wood
		stock.Color = Color3.fromRGB(100, 70, 45)
		stock.CanCollide = false ; stock.CanTouch = false ; stock.CanQuery = false ; stock.Massless = true
		stock.CFrame = handle.CFrame * CFrame.new(0, -0.05, 2.8)
		stock.Parent = tool

		local bipodL = Instance.new("Part")
		bipodL.Name = "BipodL"
		bipodL.Size = Vector3.new(0.12, 0.9, 0.12)
		bipodL.Material = Enum.Material.Metal
		bipodL.Color = Color3.fromRGB(40, 40, 40)
		bipodL.CanCollide = false ; bipodL.CanTouch = false ; bipodL.CanQuery = false ; bipodL.Massless = true
		bipodL.CFrame = handle.CFrame * CFrame.new(-0.3, -0.42, -1.6) * CFrame.Angles(0, 0, math.rad(16))
		bipodL.Parent = tool

		local bipodR = Instance.new("Part")
		bipodR.Name = "BipodR"
		bipodR.Size = Vector3.new(0.12, 0.9, 0.12)
		bipodR.Material = Enum.Material.Metal
		bipodR.Color = Color3.fromRGB(40, 40, 40)
		bipodR.CanCollide = false ; bipodR.CanTouch = false ; bipodR.CanQuery = false ; bipodR.Massless = true
		bipodR.CFrame = handle.CFrame * CFrame.new(0.3, -0.42, -1.6) * CFrame.Angles(0, 0, math.rad(-16))
		bipodR.Parent = tool

		local muzzle = Instance.new("Attachment")
		muzzle.Name = "MuzzleAttachment"
		muzzle.Position = Vector3.new(0, 0.06, -4.55)
		muzzle.Parent = handle

		for _, extraPart in ipairs({ barrel, scope, stock, bipodL, bipodR }) do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = extraPart
			weld.Parent = handle
		end

		return tool
	end

	-- Remaining gun itemIds: just needs the correct WeaponCategory attribute set so
	-- inferWeaponCategoryFromTool returns the right profile (instead of falling into blunt).
	-- ensureMuzzleAttachment in CombatService will add MuzzleAttachment at runtime if missing.
	local GUN_PLACEHOLDER_CATEGORIES = {
		glock = "glock",           deserteagle = "deserteagle",
		revolver = "revolver",     m1911 = "m1911",
		silencedpistol = "silencedpistol",
		uzi = "uzi",               mp5 = "mp5",               tec9 = "tec9",
		m4a1 = "m4a1",             ak47 = "ak47",              scarl = "scarl",
	}
	if GUN_PLACEHOLDER_CATEGORIES[itemId] then
		tool:SetAttribute("WeaponCategory", GUN_PLACEHOLDER_CATEGORIES[itemId])
		return tool
	end

	if InventoryConfig.isWeaponItem(itemId) then
		local lowered = string.lower(itemId)
		if string.find(lowered, "knife", 1, true) then
			tool:SetAttribute("WeaponCategory", "knife")
			handle.Size = Vector3.new(0.25, 0.9, 2.1)
		elseif string.find(lowered, "sword", 1, true) then
			tool:SetAttribute("WeaponCategory", "sword")
			handle.Size = Vector3.new(0.3, 1, 3.8)
		elseif string.find(lowered, "sandal", 1, true) then
			tool:SetAttribute("WeaponCategory", "sandal")
			handle.Size = Vector3.new(0.9, 0.3, 1.1)
		elseif string.find(lowered, "brick", 1, true) then
			tool:SetAttribute("WeaponCategory", "brick")
			handle.Shape = Enum.PartType.Block
			handle.Size = Vector3.new(0.85, 0.4, 0.45)
			handle.Material = Enum.Material.SmoothPlastic
			handle.Color = Color3.fromRGB(160, 90, 60)
		elseif string.find(lowered, "molotov", 1, true) or string.find(lowered, "cocktail", 1, true) then
			tool:SetAttribute("WeaponCategory", "molotov")
			handle.Shape = Enum.PartType.Ball
			handle.Size = Vector3.new(0.45, 0.9, 0.45)
			handle.Material = Enum.Material.Glass
			handle.Color = Color3.fromRGB(220, 100, 30)
		elseif string.find(lowered, "rpg", 1, true) or string.find(lowered, "launcher", 1, true) then
			tool:SetAttribute("WeaponCategory", "rpg")
			handle.Size = Vector3.new(0.5, 0.5, 3.5)
			handle.Material = Enum.Material.Metal
			handle.Color = Color3.fromRGB(80, 80, 80)
		else
			tool:SetAttribute("WeaponCategory", "blunt")
			handle.Size = Vector3.new(0.45, 1.1, 3)
		end
		return tool
	end

	handle.Size = Vector3.new(1, 1, 1)
	return tool
end

local function addStateCarriedItems(state, itemId, amount, fishSizeMultiplier)
	local addAmount = clampAmountForItem(itemId, amount)
	if addAmount <= 0 then
		return 0
	end
	local currentAmount = clampAmountForItem(itemId, state.carried[itemId] or 0)
	local nextAmount = clampAmountForItem(itemId, currentAmount + addAmount)
	local granted = math.max(0, nextAmount - currentAmount)
	if granted <= 0 then
		return 0
	end
	state.carried[itemId] = nextAmount
	appendFishSizeEntries(state, itemId, granted, fishSizeMultiplier)
	return granted
end

local function removeStateCarriedItems(state, itemId, requestAmount)
	local amount = clampRemovalAmountForItem(itemId, requestAmount)
	if amount <= 0 then
		return 0, {}
	end

	local have = clampAmountForItem(itemId, state.carried[itemId] or 0)
	if have <= 0 then
		return 0, {}
	end

	local removed = math.min(have, amount)
	local removedFishMultipliers = popFishSizeEntries(state, itemId, removed)
	have -= removed
	if have > 0 then
		state.carried[itemId] = have
	else
		state.carried[itemId] = nil
	end
	normalizeFishSizeQueueToCarried(state, itemId)
	return removed, removedFishMultipliers
end

local function cleanupZeroQuantityItems(state)
	if not state or typeof(state.carried) ~= "table" then
		return
	end
	-- Remove any items with 0 or nil quantity from the carried inventory
	for itemId, amount in pairs(state.carried) do
		local clamped = clampAmountForItem(itemId, amount)
		if clamped <= 0 then
			state.carried[itemId] = nil
			if state.fishSizeMeta then
				state.fishSizeMeta[itemId] = nil
			end
		end
	end
end

resolveToolTemplate = function(itemId)
	local cachedTemplate = runtimeToolTemplatesByItemId[itemId]
	if cachedTemplate and cachedTemplate:IsA("Tool") then
		return cachedTemplate
	end

	local folders = {
		ServerStorage:FindFirstChild("Tools"),
		ReplicatedStorage:FindFirstChild("Tools"),
	}
	local wanted = string.lower(itemId)

	for _, folder in ipairs(folders) do
		if folder then
			local found = folder:FindFirstChild(itemId, true)
			if found and found:IsA("Tool") then
				return found
			end

			for _, descendant in ipairs(folder:GetDescendants()) do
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

	local placeholder = buildPlaceholderToolTemplate(itemId)
	if placeholder then
		runtimeToolTemplatesByItemId[itemId] = placeholder
		return placeholder
	end

	return nil
end

local pushUpdate -- forward declaration; assigned below

local function cacheToolTemplate(itemId, tool)
	if not tool or not tool:IsA("Tool") then
		return
	end

	local ok, cloned = pcall(function()
		return tool:Clone()
	end)
	if not ok or not cloned or not cloned:IsA("Tool") then
		return
	end

	cloned.Parent = nil
	runtimeToolTemplatesByItemId[itemId] = cloned
end

local function giveToolItem(player, itemId, amount, weaponMeta, skipCarryCapacityCheck)
	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 10)
	if not backpack then
		return 0
	end

	local requestAmount = clampAmountForItem(itemId, amount)
	if not skipCarryCapacityCheck then
		requestAmount = math.min(requestAmount, availableCarryAmountForItem(player, getState(player), itemId))
	end
	if requestAmount <= 0 then
		return 0
	end

	local granted = 0
	local maxStack = InventoryConfig.getMaxStack(itemId)
	local existingTool = findToolByItemId(player, itemId)
	if existingTool and maxStack > 1 and not InventoryConfig.isWeaponItem(itemId) then
		local existingAmount = clampAmountForItem(itemId, existingTool:GetAttribute("Amount") or 1)
		if existingAmount <= 0 then
			existingAmount = 1
		end
		local canAdd = math.max(0, maxStack - existingAmount)
		if canAdd > 0 then
			local addToExisting = math.min(requestAmount, canAdd)
			existingTool:SetAttribute("Amount", existingAmount + addToExisting)
			granted += addToExisting
		end
		if granted >= requestAmount then
			return granted
		end
	end

	local giveAmount = requestAmount - granted
	if giveAmount <= 0 then
		return granted
	end

	if countEquippedInventoryTools(player) >= MAX_EQUIPPED_TOOL_SLOTS then
		return granted
	end

	local template = resolveToolTemplate(itemId)
	if not template then
		return granted
	end

	local tool = template:Clone()

	tool:SetAttribute("ItemId", itemId)
	tool:SetAttribute("Amount", giveAmount)
	if InventoryConfig.isWeaponItem(itemId) or FishingConfig.isRodItemId(itemId) then
		local maxDurability = weaponMeta and weaponMeta.maxDurability or InventoryConfig.getWeaponMaxDurability(itemId)
		if FishingConfig.isRodItemId(itemId) then
			maxDurability = weaponMeta and weaponMeta.maxDurability or FishingConfig.getRodMaxDurability(itemId)
		end
		local durability = weaponMeta and weaponMeta.durability or maxDurability
		applyWeaponStatsToTool(tool, itemId, durability, maxDurability)
		bindDurabilityEquipGuard(player, tool, itemId)
		-- All guns always start with 0 ammo; player must reload first
		if InventoryConfig.isWeaponItem(itemId) then
			tool:SetAttribute("AmmoInMag", 0)
		end
	end
	tool.Parent = backpack
	if itemId == BANDAGE_ITEM_ID then
		tool.Activated:Connect(function()
			local toolParent = tool.Parent
			local backpackRef = player:FindFirstChildOfClass("Backpack")
			local characterRef = player.Character
			if toolParent ~= backpackRef and toolParent ~= characterRef then
				return
			end

			local isDowned = player:GetAttribute("IsDowned") == true

			if isDowned then
				local revived = DownedService.reviveSelf(player)
				if revived then
					local amt = math.floor(tool:GetAttribute("Amount") or 1)
					if amt <= 1 then
						tool:Destroy()
					else
						tool:SetAttribute("Amount", amt - 1)
					end
				end
			else
				local humanoid = characterRef and characterRef:FindFirstChildOfClass("Humanoid")
				if not humanoid or humanoid.Health <= 0 then return end
				if humanoid.Health >= humanoid.MaxHealth then return end

				local amt = math.floor(tool:GetAttribute("Amount") or 1)
				if amt <= 1 then
					tool:Destroy()
				else
					tool:SetAttribute("Amount", amt - 1)
				end
				humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + BANDAGE_HEAL_AMOUNT)
				pushUpdate(player)
			end
		end)
	end

	return granted + giveAmount
end

local function addCarriedItem(player, itemId, amount, fishSizeMultiplier)
	local state = getState(player)
	if not state then
		return 0
	end

	local addAmount = math.min(clampAmountForItem(itemId, amount), availableCarryAmountForItem(player, state, itemId))
	if addAmount <= 0 then
		return 0
	end

	if itemUsesToolRepresentation(itemId) then
		local stateMeta = state.weaponMeta and state.weaponMeta[itemId] or nil
		local granted = giveToolItem(player, itemId, addAmount, stateMeta)
		local remaining = addAmount - granted
		if remaining > 0 then
			granted += addStateCarriedItems(state, itemId, remaining, fishSizeMultiplier)
		end
		if granted > 0 then
			markDirty(player)
		end
		return granted
	end

	local granted = addStateCarriedItems(state, itemId, addAmount, fishSizeMultiplier)
	if granted > 0 then
		markDirty(player)
	end
	return granted
end

local function removeToolItems(player, itemId, requestAmount)
	local remaining = clampRemovalAmountForItem(itemId, requestAmount)
	if remaining <= 0 then
		return 0
	end
	local state = getState(player)

	local removed = 0
	for _, container in ipairs(getToolContainers(player)) do
		for _, child in ipairs(container:GetChildren()) do
			if remaining <= 0 then
				break
			end
			if child:IsA("Tool") then
				local toolItemId = inferItemIdFromTool(child)
				if toolItemId == itemId then
					if state and (InventoryConfig.isWeaponItem(itemId) or FishingConfig.isRodItemId(itemId)) then
						local meta = getWeaponMetaFromTool(child, itemId)
						if meta then
							state.weaponMeta[itemId] = meta
							markDirty(player)
						end
					end
					cacheToolTemplate(itemId, child)
					local toolAmount = clampAmountForItem(itemId, child:GetAttribute("Amount") or 1)
					if toolAmount <= 0 then
						toolAmount = 1
					end

					local take = math.min(toolAmount, remaining)
					removed += take
					remaining -= take

					if take >= toolAmount then
						child:Destroy()
					else
						child:SetAttribute("Amount", toolAmount - take)
					end
				end
			end
		end
	end

	return removed
end

local function removeCarriedItems(player, itemId, requestAmount)
	local state = getState(player)
	if not state then
		return 0
	end

	local amount = clampRemovalAmountForItem(itemId, requestAmount)
	if amount <= 0 then
		return 0
	end

	local removed = removeStateCarriedItems(state, itemId, amount)
	if removed > 0 then
		markDirty(player)
		cleanupZeroQuantityItems(state)
	end

	local remaining = amount - removed
	if remaining > 0 then
		removed += removeToolItems(player, itemId, remaining)
	end

	return removed
end

local function getSnapshot(player)
	local state = getState(player)
	if not state then
		return defaultData()
	end
	local carried = getCombinedCarriedMap(player, state)
	local weaponMeta = shallowCopyMap(state.weaponMeta)
	for itemId, meta in pairs(serializeWeaponMetaFromPlayer(player)) do
		weaponMeta[itemId] = meta
	end
	state.weaponMeta = weaponMeta
	local equippedMap = getEquippedItemMap(player)
	local equippedCount = countEquippedInventoryTools(player)
	local itemImages = {}
	for itemId, amount in pairs(carried) do
		if amount > 0 then
			local imageId = getSnapshotItemImage(player, itemId)
			if imageId ~= "" then
				itemImages[itemId] = imageId
			end
		end
	end
	for itemId, isEquipped in pairs(equippedMap) do
		if isEquipped and not itemImages[itemId] then
			local imageId = getSnapshotItemImage(player, itemId)
			if imageId ~= "" then
				itemImages[itemId] = imageId
			end
		end
	end
	return {
		carried = carried,
		safe = shallowCopyMap(state.safe),
		weaponMeta = shallowCopyMap(weaponMeta),
		equipped = equippedMap,
		equippedCount = equippedCount,
		itemImages = itemImages,
		ownedVehicles = CarService.GetOwnedVehiclesSnapshot(player),
	}
end

pushUpdate = function(player)
	if not remotes.updated then
		return
	end
	remotes.updated:FireClient(player, getSnapshot(player))
end

local function sendNotice(player, message)
	if not remotes.notice then
		return
	end
	remotes.notice:FireClient(player, message)
end

local function transferBetweenMaps(sourceMap, targetMap, itemId, requestAmount, maxTargetAddition)
	local amount = clampAmountForItem(itemId, requestAmount)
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
		carried = getCombinedCarriedMap(player, state),
		safe = shallowCopyMap(state.safe),
		weaponMeta = sanitizeWeaponMeta(state.weaponMeta),
		fishSizeMeta = sanitizeFishSizeMeta(state.fishSizeMeta, getCombinedCarriedMap(player, state)),
	}
	for itemId, meta in pairs(serializeWeaponMetaFromPlayer(player)) do
		payload.weaponMeta[itemId] = meta
	end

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

	local restoredCarried = shallowCopyMap(playerData[player.UserId].carried)
	for itemId, amount in pairs(restoredCarried) do
		if itemUsesToolRepresentation(itemId) then
			local granted = giveToolItem(player, itemId, amount, playerData[player.UserId].weaponMeta[itemId])
			local remaining = amount - granted
			if remaining > 0 then
				playerData[player.UserId].carried[itemId] = remaining
			else
				playerData[player.UserId].carried[itemId] = nil
			end
		end
	end
	markDirty(player)
	savePlayer(player)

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

local function _addToCarried(state, itemId, amount)
	local currentAmount = clampAmountForItem(itemId, state.carried[itemId] or 0)
	local hasItemAlready = currentAmount > 0
	local freeSlots = math.max(0, InventoryConfig.MAX_CARRIED_TOTAL - occupiedSlotCount(state.carried))
	if not hasItemAlready and freeSlots <= 0 then
		return 0
	end
	local addAmount = math.min(clampAmountForItem(itemId, amount), InventoryConfig.getMaxStack(itemId) - currentAmount)
	if addAmount <= 0 then
		return 0
	end
	state.carried[itemId] = currentAmount + addAmount
	return addAmount
end

local function canUseCarriedItem(player, itemId)
	local useRule = InventoryConfig.getUseRule(itemId)
	if useRule == "requires_equipped_weapon" then
		local requiredWeaponItemIds = InventoryConfig.getRequiredWeaponItemIds(itemId)
		if requiredWeaponItemIds then
			for _, requiredWeaponItemId in ipairs(requiredWeaponItemIds) do
				if playerHasToolItemId(player, requiredWeaponItemId) then
					return true
				end
			end
			return false
		end

		local requiredWeaponItemId = InventoryConfig.getRequiredWeaponItemId(itemId)
		if requiredWeaponItemId and not playerHasToolItemId(player, requiredWeaponItemId) then
			return false
		end
	end
	return true
end

local function getWeaponCurrentValueFromTool(tool, itemId)
	local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), InventoryConfig.getWeaponMaxDurability(itemId))
	local durability = clampWeaponDurability(itemId, tool:GetAttribute("Durability"), maxDurability)
	local value = InventoryConfig.getWeaponValueForDurability(itemId, durability, maxDurability)
	return value, durability, maxDurability
end

local function getFreshWeaponMeta(itemId)
	local maxDurability = InventoryConfig.getWeaponMaxDurability(itemId)
	return {
		maxDurability = maxDurability,
		durability = maxDurability,
	}
end

local function rollWeaponCaseRewardItem(caseId)
	local rewardItemId = InventoryConfig.rollWeaponCaseReward(caseId, Random.new())
	if typeof(rewardItemId) ~= "string" or not InventoryConfig.isValidItem(rewardItemId) then
		return nil, "Weapon case reward table is invalid"
	end
	return rewardItemId, nil
end

local function grantWeaponCaseReward(player, caseId, fixedRewardItemId)
	local state = getState(player)
	if not state then
		return false, nil, nil, "Inventory state unavailable"
	end

	local rewardItemId = fixedRewardItemId
	if typeof(rewardItemId) ~= "string" or not InventoryConfig.isValidItem(rewardItemId) then
		local rollError = nil
		rewardItemId, rollError = rollWeaponCaseRewardItem(caseId)
		if not rewardItemId then
			return false, nil, nil, rollError or "Weapon case reward table is invalid"
		end
	end

	local rewardMeta = nil
	if InventoryConfig.isWeaponItem(rewardItemId) then
		rewardMeta = getFreshWeaponMeta(rewardItemId)
	end

	-- Pre-store meta so addCarriedItem picks it up when falling back to state.carried
	if rewardMeta then
		state.weaponMeta[rewardItemId] = rewardMeta
	end

	-- addCarriedItem tries tool slot first; if full it stores in state.carried
	local granted = addCarriedItem(player, rewardItemId, 1)

	if granted > 0 then
		markDirty(player)
		return true, rewardItemId, "inventory"
	end

	state.safe[rewardItemId] = (state.safe[rewardItemId] or 0) + 1
	markDirty(player)
	return true, rewardItemId, "safe"
end

local function sendWeaponCaseRewardNotice(player, caseId, rewardItemId, destination, paidText)
	local rewardName = InventoryConfig.getDisplayName(rewardItemId)
	local caseName = InventoryConfig.getWeaponCaseDisplayName(caseId)
	if destination == "safe" then
		sendNotice(player, string.format("%s %s and rolled %s. Inventory full, reward sent to safe.", caseName, paidText, rewardName))
		return
	end
	sendNotice(player, string.format("%s %s and rolled %s.", caseName, paidText, rewardName))
end

local function fireWeaponCasePurchased(player, caseId, rewardItemId, destination)
	if not remotes.weaponCasePurchased then
		return
	end
	remotes.weaponCasePurchased:FireClient(player, {
		caseId = caseId,
		rewardItemId = rewardItemId,
		destination = destination,
	})
end

local function buyWeaponCaseWithWallet(player, caseId)
	if not InventoryConfig.isWeaponCaseId(caseId) then
		sendNotice(player, "Invalid weapon case")
		return
	end

	local cost = InventoryConfig.getWeaponCaseWalletPrice(caseId)
	if cost <= 0 then
		sendNotice(player, "That case is not priced yet")
		return
	end

	local spent = MoneyService.TrySpendMoney(player, cost)
	if typeof(spent) ~= "number" or spent < cost then
		local walletMoney = 0
		if MoneyService.GetMoney then
			walletMoney = select(1, MoneyService.GetMoney(player)) or 0
		end
		local shortfall = math.max(0, cost - walletMoney)
		sendNotice(player, string.format("%s costs $%d. Wallet: $%d. Need $%d more.", InventoryConfig.getWeaponCaseDisplayName(caseId), cost, walletMoney, shortfall))
		return
	end

	local rewardItemId, rollError = rollWeaponCaseRewardItem(caseId)
	if not rewardItemId then
		MoneyService.AddMoney(player, spent)
		sendNotice(player, rollError or "Weapon case purchase failed")
		return
	end

	-- Fire winner immediately so the client can animate to the landed item,
	-- then grant the actual reward after the roulette completes.
	fireWeaponCasePurchased(player, caseId, rewardItemId, "pending")
	task.delay(WEAPON_CASE_PUSH_DELAY_SECONDS, function()
		if not player or not player.Parent then
			return
		end

		local success, _, destination, errorMessage = grantWeaponCaseReward(player, caseId, rewardItemId)
		if not success then
			MoneyService.AddMoney(player, spent)
			sendNotice(player, errorMessage or "Weapon case purchase failed")
			logWeaponVendor(string.format("Delayed reward grant failed for %s case=%s item=%s error=%s", player.Name, caseId, rewardItemId, tostring(errorMessage)))
			return
		end

		sendWeaponCaseRewardNotice(player, caseId, rewardItemId, destination, string.format("opened for $%d", cost))
		logWeaponVendor(string.format("Delayed reward granted for %s case=%s item=%s destination=%s", player.Name, caseId, rewardItemId, destination))
		pushUpdate(player)
	end)
end

local function rebuildWeaponCaseProductMap()
	caseIdByProductId = {}
	for _, caseId in ipairs(InventoryConfig.getWeaponCaseIds()) do
		local productId = InventoryConfig.getWeaponCaseDeveloperProductId(caseId)
		if productId then
			caseIdByProductId[productId] = caseId
		end
	end
	return caseIdByProductId
end

local function processWeaponCaseReceipt(receiptInfo)
	local caseId = caseIdByProductId[receiptInfo.ProductId]
	if not caseId then
		warn("Unhandled developer product receipt", receiptInfo.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local success, rewardItemId, destination, errorMessage = grantWeaponCaseReward(player, caseId)
	if not success then
		warn("Weapon case receipt grant failed", receiptInfo.ProductId, errorMessage)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	sendWeaponCaseRewardNotice(player, caseId, rewardItemId, destination, "opened through Robux")
	fireWeaponCasePurchased(player, caseId, rewardItemId, destination)
	task.delay(WEAPON_CASE_PUSH_DELAY_SECONDS, function()
		if player and player.Parent then
			pushUpdate(player)
		end
	end)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function repairWeaponTool(player, itemId)
	if not InventoryConfig.isWeaponItem(itemId) then
		sendNotice(player, "That item is not repairable")
		return
	end

	local tool = findToolByItemId(player, itemId)
	if not tool then
		sendNotice(player, "Weapon must be in your inventory to repair")
		return
	end

	local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), InventoryConfig.getWeaponMaxDurability(itemId))
	local durability = clampWeaponDurability(itemId, tool:GetAttribute("Durability"), maxDurability)
	if durability >= maxDurability then
		sendNotice(player, "Weapon is already fully repaired")
		return
	end

	local cost = InventoryConfig.getWeaponRepairCost(itemId)
	if cost <= 0 then
		cost = 1
	end

	local spent = MoneyService.TrySpendMoney(player, cost)
	if typeof(spent) ~= "number" or spent < cost then
		local walletMoney = 0
		if MoneyService.GetMoney then
			walletMoney = select(1, MoneyService.GetMoney(player)) or 0
		end
		local shortfall = math.max(0, cost - walletMoney)
		sendNotice(player, string.format("Repair costs $%d. Wallet: $%d. Need $%d more.", cost, walletMoney, shortfall))
		return
	end

	applyWeaponStatsToTool(tool, itemId, maxDurability, maxDurability)
	local state = getState(player)
	if state then
		state.weaponMeta[itemId] = {
			maxDurability = maxDurability,
			durability = maxDurability,
		}
	end
	markDirty(player)
	pushUpdate(player)
	sendNotice(player, string.format("Repaired %s for $%d", InventoryConfig.getDisplayName(itemId), cost))
end

local function sellWeaponTool(player, itemId)
	if not InventoryConfig.isWeaponItem(itemId) then
		sendNotice(player, "That item is not a weapon")
		return
	end

	local tool = findToolByItemId(player, itemId)
	if not tool then
		sendNotice(player, "Weapon must be in your inventory to sell")
		return
	end

	local value = getWeaponCurrentValueFromTool(tool, itemId)
	if value <= 0 then
		sendNotice(player, "This weapon is broken and has no sale value")
		return
	end

	local removed = removeCarriedItems(player, itemId, 1)
	if removed <= 0 then
		sendNotice(player, "Failed to sell weapon")
		return
	end

	if getState(player) and getState(player).weaponMeta then
		getState(player).weaponMeta[itemId] = nil
	end

	MoneyService.AddMoney(player, value, "sell")
	markDirty(player)
	pushUpdate(player)
	sendNotice(player, string.format("Pawned %s for $%d", InventoryConfig.getDisplayName(itemId), value))
end

local function buyPawnItem(player, itemId)
	if itemId ~= "lockpick" then
		sendNotice(player, "That item is not sold here")
		return
	end

	local cost = InventoryConfig.getItemBaseValue(itemId)
	if cost <= 0 then
		sendNotice(player, "That item is not available for purchase")
		return
	end

	local spent = MoneyService.TrySpendMoney(player, cost)
	if typeof(spent) ~= "number" or spent < cost then
		local walletMoney = 0
		if MoneyService.GetMoney then
			walletMoney = select(1, MoneyService.GetMoney(player)) or 0
		end
		local shortfall = math.max(0, cost - walletMoney)
		sendNotice(player, string.format("%s costs $%d. Wallet: $%d. Need $%d more.", InventoryConfig.getDisplayName(itemId), cost, walletMoney, shortfall))
		return
	end

	local granted = addCarriedItem(player, itemId, 1)
	if granted <= 0 then
		MoneyService.AddMoney(player, spent)
		sendNotice(player, "Inventory full")
		return
	end

	pushUpdate(player)
	sendNotice(player, string.format("Bought %s for $%d", InventoryConfig.getDisplayName(itemId), cost))
end

local function buyStoreRod(player, itemId)
	if not FishingConfig.isRodItemId(itemId) then
		sendNotice(player, "That item is not a fishing rod")
		return
	end

	local requiredLevel = FishingConfig.getRodRequiredLevel(itemId)
	local fishingLevel = JobService.GetJobLevel(player, "fishing")
	if fishingLevel < requiredLevel then
		sendNotice(player, string.format("Requires fishing level %d", requiredLevel))
		return
	end

	local cost = InventoryConfig.getItemBaseValue(itemId)
	if cost < 0 then
		sendNotice(player, "That rod is not available for purchase")
		return
	end

	local spent = 0
	if cost > 0 then
		spent = MoneyService.TrySpendMoney(player, cost)
		if typeof(spent) ~= "number" or spent < cost then
			local walletMoney = 0
			if MoneyService.GetMoney then
				walletMoney = select(1, MoneyService.GetMoney(player)) or 0
			end
			local shortfall = math.max(0, cost - walletMoney)
			sendNotice(player, string.format("%s costs $%d. Wallet: $%d. Need $%d more.", InventoryConfig.getDisplayName(itemId), cost, walletMoney, shortfall))
			return
		end
	end

	local granted = addCarriedItem(player, itemId, 1)
	if granted <= 0 then
		MoneyService.AddMoney(player, spent)
		sendNotice(player, "Inventory full")
		return
	end

	pushUpdate(player)
	sendNotice(player, string.format("Bought %s for $%d", InventoryConfig.getDisplayName(itemId), cost))
end

local function buyStoreHackingItem(player, itemId)
	if InventoryConfig.getCategory(itemId) ~= "hacking" then
		sendNotice(player, "That item is not a hacking item")
		return
	end

	local cost = InventoryConfig.getItemBaseValue(itemId)
	if cost <= 0 then
		sendNotice(player, "That hacking item is not available for purchase")
		return
	end

	local spent = MoneyService.TrySpendMoney(player, cost)
	if typeof(spent) ~= "number" or spent < cost then
		local walletMoney = 0
		if MoneyService.GetMoney then
			walletMoney = select(1, MoneyService.GetMoney(player)) or 0
		end
		local shortfall = math.max(0, cost - walletMoney)
		sendNotice(player, string.format("%s costs $%d. Wallet: $%d. Need $%d more.", InventoryConfig.getDisplayName(itemId), cost, walletMoney, shortfall))
		return
	end

	local granted = addCarriedItem(player, itemId, 1)
	if granted <= 0 then
		MoneyService.AddMoney(player, spent)
		sendNotice(player, "Inventory full")
		return
	end

	pushUpdate(player)
	sendNotice(player, string.format("Bought %s for $%d", InventoryConfig.getDisplayName(itemId), cost))
end

local AMMO_BUNDLE_SIZES = { shotgunammo = 8, pistolammo = 50, rifleammo = 30, smgammo = 30, sniperAmmo = 10, explosiveammo = 3 }

local function buyStoreAmmo(player, itemId)
	if InventoryConfig.getCategory(itemId) ~= "ammo" then
		sendNotice(player, "That item is not ammo")
		return
	end

	local cost = InventoryConfig.getItemBaseValue(itemId)
	if cost <= 0 then
		sendNotice(player, "That ammo is not available for purchase")
		return
	end

	local bundleSize = AMMO_BUNDLE_SIZES[itemId] or 1

	local spent = MoneyService.TrySpendMoney(player, cost)
	if typeof(spent) ~= "number" or spent < cost then
		local walletMoney = 0
		if MoneyService.GetMoney then
			walletMoney = select(1, MoneyService.GetMoney(player)) or 0
		end
		local shortfall = math.max(0, cost - walletMoney)
		sendNotice(player, string.format("%s costs $%d. Wallet: $%d. Need $%d more.", InventoryConfig.getDisplayName(itemId), cost, walletMoney, shortfall))
		return
	end

	local granted = addCarriedItem(player, itemId, bundleSize)
	if granted <= 0 then
		MoneyService.AddMoney(player, spent)
		sendNotice(player, "Inventory full")
		return
	end

	pushUpdate(player)
	sendNotice(player, string.format("Bought %s x%d for $%d", InventoryConfig.getDisplayName(itemId), granted, cost))
end

local function sellFishItem(player, itemId, amount)
	if InventoryConfig.getCategory(itemId) ~= "fish" then
		sendNotice(player, "Only fish can be sold here")
		return
	end

	local state = getState(player)
	if not state then
		sendNotice(player, "Inventory state unavailable")
		return
	end

	local requestAmount = clampAmountForItem(itemId, amount)
	if requestAmount <= 0 then
		requestAmount = 1
	end

	local removed, removedFishMultipliers = removeStateCarriedItems(state, itemId, requestAmount)
	if removed <= 0 then
		sendNotice(player, "You do not have that fish")
		return
	end
	markDirty(player)
	cleanupZeroQuantityItems(state)

	local unitValue = InventoryConfig.getItemBaseValue(itemId)
	if unitValue <= 0 then
		unitValue = 1
	end

	local payout = 0
	for index = 1, removed do
		local multiplier = removedFishMultipliers[index] or 1
		multiplier = math.clamp(math.floor(tonumber(multiplier) or 1), 1, 5)
		local fishValue = math.floor((unitValue * multiplier) + 0.5)
		payout += math.min(5000, math.max(1, fishValue))
	end
	MoneyService.AddMoney(player, payout, "fishing")
	markDirty(player)
	pushUpdate(player)

	if removed == 1 then
		sendNotice(player, string.format("Sold %s for $%d", InventoryConfig.getDisplayName(itemId), payout))
	else
		sendNotice(player, string.format("Sold %s x%d for $%d", InventoryConfig.getDisplayName(itemId), removed, payout))
	end
end

local function resolveSafePromptPart(safeInstance)
	if safeInstance:IsA("BasePart") then
		return safeInstance
	end

	if safeInstance:IsA("Model") then
		if safeInstance.PrimaryPart then
			return safeInstance.PrimaryPart
		end
		return safeInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function getSafeOwnerUserId(safeInstance)
	if CollectionService:HasTag(safeInstance, SAFE_TEST_TAG) then
		local testSafeOwnerUserId = BurglaryConfig["TEST_SAFE_OWNER_USER_ID"] or 123456789
		safeOwnerByInstance[safeInstance] = testSafeOwnerUserId
		return testSafeOwnerUserId
	end

	local ownedBy = safeOwnerByInstance[safeInstance]
	if typeof(ownedBy) == "number" and ownedBy > 0 then
		return ownedBy
	end

	local attributeValue = safeInstance:GetAttribute("owner")
	if typeof(attributeValue) == "number" and attributeValue > 0 then
		safeOwnerByInstance[safeInstance] = attributeValue
		return attributeValue
	end

	if typeof(attributeValue) == "string" then
		local asNumber = tonumber(attributeValue)
		if asNumber and asNumber > 0 then
			safeOwnerByInstance[safeInstance] = asNumber
			return asNumber
		end

		local targetName = string.lower(attributeValue)
		for _, candidate in ipairs(Players:GetPlayers()) do
			if string.lower(candidate.Name) == targetName then
				safeOwnerByInstance[safeInstance] = candidate.UserId
				return candidate.UserId
			end
		end
	end

	return nil
end

local function _requiresPurchaseClaim(instance)
	local current = instance
	while current do
		if current:GetAttribute("RequirePurchaseForOwnership") == true then
			return true
		end
		current = current.Parent
	end
	return false
end

local function claimSafeOwnership(player, safeInstance)
	if CollectionService:HasTag(safeInstance, SAFE_TEST_TAG) then
		return false, "test_safe_fixed_owner"
	end

	local existingOwnerUserId = getSafeOwnerUserId(safeInstance)
	if existingOwnerUserId and existingOwnerUserId ~= player.UserId then
		return false, "owned_by_other"
	end

	if not existingOwnerUserId then
		return false, "requires_purchase_claim"
	end

	safeOwnerByInstance[safeInstance] = player.UserId
	safeInstance:SetAttribute("owner", player.UserId)
	safeInstance:SetAttribute("OwnerName", player.Name)
	return true, "claimed"
end

local function grantSafeAccess(player, safeInstance)
	safeAccessUntil[player.UserId] = os.clock() + 120
	safeAccessTarget[player.UserId] = safeInstance
end

local function grantExternalSafeAccess(player, safeInstance, durationSeconds)
	if not player or not safeInstance then
		return
	end
	local duration = durationSeconds
	if typeof(duration) ~= "number" or duration <= 0 then
		duration = 120
	end
	safeExternalAccessUntil[player.UserId] = os.clock() + duration
	safeExternalAccessTarget[player.UserId] = safeInstance
end

local function revokeSafeAccess(player)
	safeAccessUntil[player.UserId] = nil
	safeAccessTarget[player.UserId] = nil
	safeExternalAccessUntil[player.UserId] = nil
	safeExternalAccessTarget[player.UserId] = nil
end

local function _hasSafeAccess(player)
	local expiresAt = safeAccessUntil[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end

	local safeInstance = safeAccessTarget[player.UserId]
	if not safeInstance then
		return false
	end

	local externalExpiresAt = safeExternalAccessUntil[player.UserId]
	if typeof(externalExpiresAt) == "number" and os.clock() <= externalExpiresAt then
		if safeExternalAccessTarget[player.UserId] == safeInstance then
			return true
		end
	end

	local ownerUserId = getSafeOwnerUserId(safeInstance)
	if ownerUserId ~= player.UserId then
		return false
	end

	return true
end

local function ensureSafePrompt(safeInstance)
	local promptPart = resolveSafePromptPart(safeInstance)
	if not promptPart then
		return
	end

	if CollectionService:HasTag(safeInstance, SAFE_TEST_TAG) then
		local testSafeOwnerUserId = BurglaryConfig["TEST_SAFE_OWNER_USER_ID"] or 123456789
		local testSafeOwnerName = BurglaryConfig["TEST_SAFE_OWNER_NAME"] or "testsafe"
		safeOwnerByInstance[safeInstance] = testSafeOwnerUserId
		safeInstance:SetAttribute("owner", testSafeOwnerUserId)
		safeInstance:SetAttribute("OwnerName", testSafeOwnerName)
		safeInstance:SetAttribute("OwnerUserId", testSafeOwnerUserId)

		local existingPrompt = promptPart:FindFirstChild("SafeOpenPrompt")
		if existingPrompt and existingPrompt:IsA("ProximityPrompt") then
			existingPrompt:Destroy()
		end

		local existingConnection = safePromptConnections[safeInstance]
		if existingConnection then
			existingConnection:Disconnect()
			safePromptConnections[safeInstance] = nil
		end

		return
	end

	local prompt = promptPart:FindFirstChild("SafeOpenPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SafeOpenPrompt"
		prompt.ActionText = "Open Safe"
		prompt.ObjectText = "Safe"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	if safePromptConnections[safeInstance] then
		return
	end

	safePromptConnections[safeInstance] = prompt.Triggered:Connect(function(player)
		local claimed, reason = claimSafeOwnership(player, safeInstance)
		if not claimed then
			if reason == "requires_purchase_claim" then
				sendNotice(player, "This property must be rented or purchased before you can use this safe")
			elseif reason == "test_safe_fixed_owner" then
				sendNotice(player, "Test safe uses fixed owner identity")
			else
				sendNotice(player, "Safe is currently owned by another player")
			end
			return
		end

		grantSafeAccess(player, safeInstance)
		pushUpdate(player)
		if remotes.safeOpened then
			remotes.safeOpened:FireClient(player, safeInstance.Name)
		end
	end)
end

local function ensureSafes()
	for _, safeInstance in ipairs(CollectionService:GetTagged(SAFE_TAG)) do
		ensureSafePrompt(safeInstance)
	end
	for _, safeInstance in ipairs(CollectionService:GetTagged(SAFE_TEST_TAG)) do
		ensureSafePrompt(safeInstance)
	end

	CollectionService:GetInstanceAddedSignal(SAFE_TAG):Connect(function(safeInstance)
		ensureSafePrompt(safeInstance)
	end)
	CollectionService:GetInstanceAddedSignal(SAFE_TEST_TAG):Connect(function(safeInstance)
		ensureSafePrompt(safeInstance)
	end)
end

local function releaseOwnedSafes(player)
	for safeInstance, ownerUserId in pairs(safeOwnerByInstance) do
		if ownerUserId == player.UserId then
			safeOwnerByInstance[safeInstance] = nil
			if safeInstance.Parent then
				safeInstance:SetAttribute("owner", 0)
				safeInstance:SetAttribute("OwnerName", "")
			end
		end
	end

	revokeSafeAccess(player)
end

local function resolveVendorPromptPart(vendorInstance)
	if vendorInstance:IsA("BasePart") then
		return vendorInstance
	end

	if vendorInstance:IsA("Model") then
		if vendorInstance.PrimaryPart then
			return vendorInstance.PrimaryPart
		end
		return vendorInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function grantVendorAccess(player, vendorInstance)
	vendorAccessUntil[player.UserId] = os.clock() + 120
	vendorAccessTarget[player.UserId] = vendorInstance
	local prompt = vendorPromptInstances[vendorInstance]
	if prompt and prompt.Parent then
		prompt.Enabled = false
		logWeaponVendor(string.format("Disabled prompt for vendor '%s' while UI is open", vendorInstance:GetFullName()))
	end
end

local function revokeVendorAccess(player)
	local vendorInstance = vendorAccessTarget[player.UserId]
	vendorAccessUntil[player.UserId] = nil
	vendorAccessTarget[player.UserId] = nil
	if vendorInstance then
		local prompt = vendorPromptInstances[vendorInstance]
		if prompt and prompt.Parent then
			prompt.Enabled = true
			logWeaponVendor(string.format("Re-enabled prompt for vendor '%s' after UI close", vendorInstance:GetFullName()))
		end
	end
end

local function _hasVendorAccess(player)
	local expiresAt = vendorAccessUntil[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end

	local vendorInstance = vendorAccessTarget[player.UserId]
	if not vendorInstance then
		return false
	end

	if not vendorInstance:IsDescendantOf(workspace) then
		return false
	end

	return true
end

local function ensureVendorPrompt(vendorInstance)
	local promptPart = resolveVendorPromptPart(vendorInstance)
	if not promptPart then
		logWeaponVendor(string.format("Skipped vendor '%s': no prompt part", vendorInstance:GetFullName()))
		return
	end

	local prompt = promptPart:FindFirstChild("WeaponVendorPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "WeaponVendorPrompt"
		prompt.Parent = promptPart
		logWeaponVendor(string.format("Created prompt for vendor '%s' on '%s'", vendorInstance:GetFullName(), promptPart:GetFullName()))
	end
	prompt.ActionText = "Open Vendor"
	prompt.ObjectText = "Weapon Vendor"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Default
	vendorPromptInstances[vendorInstance] = prompt

	if vendorPromptConnections[vendorInstance] then
		return
	end

	vendorPromptConnections[vendorInstance] = prompt.Triggered:Connect(function(player)
		logWeaponVendor(string.format("Prompt triggered by %s on vendor '%s'", player.Name, vendorInstance:GetFullName()))
		grantVendorAccess(player, vendorInstance)
		pushUpdate(player)
		if remotes.vendorOpened then
			logWeaponVendor(string.format("Firing VendorOpened to %s with payload '%s'", player.Name, tostring(vendorInstance.Name)))
			remotes.vendorOpened:FireClient(player, vendorInstance.Name)
		else
			logWeaponVendor("VendorOpened remote missing at trigger time")
		end
	end)
end

local function ensureWeaponVendors()
	local tagged = CollectionService:GetTagged(WEAPON_VENDOR_TAG)
	logWeaponVendor(string.format("Scanning tagged vendors: %d", #tagged))
	for _, vendorInstance in ipairs(tagged) do
		ensureVendorPrompt(vendorInstance)
	end

	CollectionService:GetInstanceAddedSignal(WEAPON_VENDOR_TAG):Connect(function(vendorInstance)
		logWeaponVendor(string.format("Tagged vendor added: %s", vendorInstance:GetFullName()))
		ensureVendorPrompt(vendorInstance)
	end)
end

local function resolveRepairPromptPart(repairInstance)
	if repairInstance:IsA("BasePart") then
		return repairInstance
	end

	if repairInstance:IsA("Model") then
		if repairInstance.PrimaryPart then
			return repairInstance.PrimaryPart
		end
		return repairInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function getOwnerUserIdFromHierarchy(instance)
	local current = instance
	while current and current ~= workspace do
		local ownerUserId = current:GetAttribute("OwnerUserId")
		if typeof(ownerUserId) == "number" and ownerUserId > 0 then
			return ownerUserId
		end
		if typeof(ownerUserId) == "string" then
			local asNumber = tonumber(ownerUserId)
			if asNumber and asNumber > 0 then
				return asNumber
			end
		end

		local owner = current:GetAttribute("owner")
		if typeof(owner) == "number" and owner > 0 then
			return owner
		end
		if typeof(owner) == "string" then
			local asNumber = tonumber(owner)
			if asNumber and asNumber > 0 then
				return asNumber
			end
		end

		current = current.Parent
	end
	return nil
end

local function grantRepairAccess(player, repairInstance)
	repairAccessUntil[player.UserId] = os.clock() + 120
	repairAccessTarget[player.UserId] = repairInstance
end

local function revokeRepairAccess(player)
	repairAccessUntil[player.UserId] = nil
	repairAccessTarget[player.UserId] = nil
end

local function grantPawnAccess(player, pawnInstance)
	pawnAccessUntil[player.UserId] = os.clock() + 120
	pawnAccessTarget[player.UserId] = pawnInstance
end

local function revokePawnAccess(player)
	pawnAccessUntil[player.UserId] = nil
	pawnAccessTarget[player.UserId] = nil
end

local function revokeStoreAccess(player)
	storeAccessUntil[player.UserId] = nil
	storeAccessTarget[player.UserId] = nil
	storeAccessType[player.UserId] = nil
end

local function getStoreType(storeInstance)
	if not storeInstance then
		return "ammo"
	end

	if CollectionService:HasTag(storeInstance, SHOP_TYPE_FISHING_TAG) then
		return "fishing"
	end
	if CollectionService:HasTag(storeInstance, SHOP_TYPE_HACKING_TAG) then
		return "hacking"
	end
	if CollectionService:HasTag(storeInstance, SHOP_TYPE_AMMO_TAG) then
		return "ammo"
	end

	local loweredName = string.lower(storeInstance.Name)
	if string.find(loweredName, "fishing", 1, true) then
		return "fishing"
	end
	if string.find(loweredName, "hack", 1, true) then
		return "hacking"
	end

	return "ammo"
end

local function getStoreDisplayLabel(storeType)
	if storeType == "fishing" then
		return "Fishing Shop"
	end
	if storeType == "hacking" then
		return "Hacking Shop"
	end
	return "Ammo Shop"
end

local function grantStoreAccess(player, storeInstance)
	storeAccessUntil[player.UserId] = os.clock() + 120
	storeAccessTarget[player.UserId] = storeInstance
	storeAccessType[player.UserId] = getStoreType(storeInstance)
end

local function _hasRepairAccess(player)
	local expiresAt = repairAccessUntil[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end

	local repairInstance = repairAccessTarget[player.UserId]
	if not repairInstance then
		return false
	end

	if not repairInstance:IsDescendantOf(workspace) then
		return false
	end

	local ownerUserId = getOwnerUserIdFromHierarchy(repairInstance)
	if ownerUserId ~= player.UserId then
		return false
	end

	return true
end

local function ensureRepairPrompt(repairInstance)
	local promptPart = resolveRepairPromptPart(repairInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("RepairTablePrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RepairTablePrompt"
		prompt.ActionText = "Open Repair Table"
		prompt.ObjectText = "Repair Table"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	if repairPromptConnections[repairInstance] then
		return
	end

	repairPromptConnections[repairInstance] = prompt.Triggered:Connect(function(player)
		local ownerUserId = getOwnerUserIdFromHierarchy(repairInstance)
		if ownerUserId ~= player.UserId then
			sendNotice(player, "Only the property owner can use this repair table")
			return
		end

		grantRepairAccess(player, repairInstance)
		pushUpdate(player)
		if remotes.repairOpened then
			remotes.repairOpened:FireClient(player, repairInstance.Name)
		end
	end)
end

local function ensureRepairTables()
	for _, repairInstance in ipairs(CollectionService:GetTagged(REPAIR_TABLE_TAG)) do
		ensureRepairPrompt(repairInstance)
	end

	CollectionService:GetInstanceAddedSignal(REPAIR_TABLE_TAG):Connect(function(repairInstance)
		ensureRepairPrompt(repairInstance)
	end)
end

local function resolvePawnPromptPart(pawnInstance)
	if pawnInstance:IsA("BasePart") then
		return pawnInstance
	end

	if pawnInstance:IsA("Model") then
		if pawnInstance.PrimaryPart then
			return pawnInstance.PrimaryPart
		end
		return pawnInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function _hasPawnAccess(player)
	local expiresAt = pawnAccessUntil[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end

	local pawnInstance = pawnAccessTarget[player.UserId]
	if not pawnInstance then
		return false
	end

	if not pawnInstance:IsDescendantOf(workspace) then
		return false
	end

	return true
end

local function ensurePawnPrompt(pawnInstance)
	local promptPart = resolvePawnPromptPart(pawnInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("PawnShopPrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "PawnShopPrompt"
		prompt.ActionText = "Open Pawn Shop"
		prompt.ObjectText = "Pawn Shop"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	if pawnPromptConnections[pawnInstance] then
		return
	end

	pawnPromptConnections[pawnInstance] = prompt.Triggered:Connect(function(player)
		grantPawnAccess(player, pawnInstance)
		pushUpdate(player)
		if remotes.pawnOpened then
			remotes.pawnOpened:FireClient(player, pawnInstance.Name)
		end
	end)
end

local function ensurePawnShops()
	for _, pawnInstance in ipairs(CollectionService:GetTagged(PAWN_SHOP_TAG)) do
		ensurePawnPrompt(pawnInstance)
	end

	CollectionService:GetInstanceAddedSignal(PAWN_SHOP_TAG):Connect(function(pawnInstance)
		ensurePawnPrompt(pawnInstance)
	end)
end

local function resolveStorePromptPart(storeInstance)
	if storeInstance:IsA("BasePart") then
		return storeInstance
	end

	if storeInstance:IsA("Model") then
		if storeInstance.PrimaryPart then
			return storeInstance.PrimaryPart
		end
		return storeInstance:FindFirstChildWhichIsA("BasePart", true)
	end

	return nil
end

local function _hasStoreAccess(player, expectedType)
	local expiresAt = storeAccessUntil[player.UserId]
	if not expiresAt or os.clock() > expiresAt then
		return false
	end

	local storeInstance = storeAccessTarget[player.UserId]
	if not storeInstance then
		return false
	end

	if not storeInstance:IsDescendantOf(workspace) then
		return false
	end

	if typeof(expectedType) == "string" and expectedType ~= "" then
		return storeAccessType[player.UserId] == expectedType
	end

	return true
end

local function isPlayerNearTaggedInstance(player, tagName, maxDistance)
	local character = player.Character
	if not character then
		return false
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not (rootPart and rootPart:IsA("BasePart")) then
		return false
	end

	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(workspace) then
			local taggedPart = nil
			if tagged:IsA("BasePart") then
				taggedPart = tagged
			elseif tagged:IsA("Model") then
				taggedPart = tagged.PrimaryPart or tagged:FindFirstChildWhichIsA("BasePart", true)
			else
				taggedPart = tagged:FindFirstChildWhichIsA("BasePart", true)
			end
			if taggedPart and (rootPart.Position - taggedPart.Position).Magnitude <= maxDistance then
				return true
			end
		end
	end

	return false
end

local function ensureStorePrompt(storeInstance)
	local promptPart = resolveStorePromptPart(storeInstance)
	if not promptPart then
		return
	end

	local prompt = promptPart:FindFirstChild("StorePrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "StorePrompt"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptPart
	end

	local storeType = getStoreType(storeInstance)
	prompt.ActionText = "Open Shop"
	prompt.ObjectText = getStoreDisplayLabel(storeType)
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	if storePromptConnections[storeInstance] then
		return
	end

	storePromptConnections[storeInstance] = prompt.Triggered:Connect(function(player)
		grantStoreAccess(player, storeInstance)
		pushUpdate(player)
		if remotes.storeOpened then
			remotes.storeOpened:FireClient(player, {
				name = storeInstance.Name,
				storeType = getStoreType(storeInstance),
			})
		end
	end)
end

local function ensureStores()
	for _, storeInstance in ipairs(CollectionService:GetTagged(SHOP_TAG)) do
		ensureStorePrompt(storeInstance)
	end
	for _, storeInstance in ipairs(CollectionService:GetTagged(LEGACY_STORE_TAG)) do
		ensureStorePrompt(storeInstance)
	end

	CollectionService:GetInstanceAddedSignal(SHOP_TAG):Connect(function(storeInstance)
		ensureStorePrompt(storeInstance)
	end)
	CollectionService:GetInstanceAddedSignal(LEGACY_STORE_TAG):Connect(function(storeInstance)
		ensureStorePrompt(storeInstance)
	end)
end

local function tryPickupDrop(player, part)
	if not getState(player) then
		return
	end

	local droppedByUserId = part:GetAttribute("DroppedByUserId")
	local ownerPickupUnlockAt = part:GetAttribute("OwnerPickupUnlockAt")
	if typeof(droppedByUserId) == "number"
		and droppedByUserId == player.UserId
		and typeof(ownerPickupUnlockAt) == "number"
		and os.clock() < ownerPickupUnlockAt
	then
		return
	end

	local nextPickupAt = part:GetAttribute("NextPickupAt")
	if typeof(nextPickupAt) == "number" and os.clock() < nextPickupAt then
		return
	end

	if part:GetAttribute("Claimed") then
		return
	end
	part:SetAttribute("Claimed", true)

	local storedItemId = part:GetAttribute("ItemId")
	local storedAmount = typeof(storedItemId) == "string"
		and clampAmountForItem(storedItemId, part:GetAttribute("Amount"))
		or 0
	if typeof(storedItemId) ~= "string" or storedAmount <= 0 then
		part:Destroy()
		return
	end

	local added = addCarriedItem(player, storedItemId, storedAmount)
	if added > 0 then
		if InventoryConfig.isWeaponItem(storedItemId) or FishingConfig.isRodItemId(storedItemId) then
			local tool = findToolByItemId(player, storedItemId)
			if tool then
				applyWeaponStatsToTool(
					tool,
					storedItemId,
					part:GetAttribute("Durability"),
					part:GetAttribute("MaxDurability")
				)
			end
		end
		if added == storedAmount then
			part:Destroy()
		else
			local remaining = storedAmount - added
			part:SetAttribute("Amount", remaining)
			part:SetAttribute("Claimed", false)
			part:SetAttribute("NextPickupAt", os.clock() + PICKUP_TOUCH_COOLDOWN_SECONDS)
		end
		pushUpdate(player)
	else
		part:SetAttribute("Claimed", false)
		part:SetAttribute("NextPickupAt", os.clock() + PICKUP_TOUCH_COOLDOWN_SECONDS)
	end
end

local function createDropPart(player, itemId, amount, basePosition, weaponMeta)
	local part = nil

	-- Try to use the tool's Handle for any item that has a tool template
	local template = resolveToolTemplate(itemId)
	if template then
		local handle = template:FindFirstChild("Handle") or template:FindFirstChildWhichIsA("BasePart", true)
		if handle and handle:IsA("BasePart") then
			part = handle:Clone()
			part.Name = InventoryConfig.getDisplayName(itemId)
			part.CanCollide = true
			part.CanTouch = true
			part.CanQuery = true
		end
	end

	if not part then
		part = Instance.new("Part")
		part.Name = InventoryConfig.getDisplayName(itemId)
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.SmoothPlastic
		part.Size = Vector3.new(1.2, 1.2, 1.2)
		part.Color = InventoryConfig.getDropColor(itemId)
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
	end

	local lateralOffset = Vector3.new(math.random(-5, 5), 0, math.random(-5, 5))
	local targetPos = basePosition + lateralOffset

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local rayOrigin = targetPos + Vector3.new(0, 50, 0)
	local rayDirection = Vector3.new(0, -150, 0)
	local hit = workspace:Raycast(rayOrigin, rayDirection, rayParams)

	if hit then
		part.Position = Vector3.new(targetPos.X, hit.Position.Y + (part.Size.Y * 0.5) + 0.35, targetPos.Z)
	else
		part.Position = targetPos + Vector3.new(0, 3, 0)
	end

	part.Anchored = false
	part.Parent = workspace
	part:SetAttribute("ItemId", itemId)
	part:SetAttribute("Amount", amount)
	local droppedByUserId = player and player.UserId or nil
	part:SetAttribute("DroppedByUserId", droppedByUserId)
	part:SetAttribute("OwnerPickupUnlockAt", os.clock() + 0.75)
	if weaponMeta and (InventoryConfig.isWeaponItem(itemId) or FishingConfig.isRodItemId(itemId)) then
		local defaultMaxDurability = InventoryConfig.isWeaponItem(itemId)
			and InventoryConfig.getWeaponMaxDurability(itemId)
			or FishingConfig.getRodMaxDurability(itemId)
		local maxDurability = clampWeaponDurability(itemId, weaponMeta.maxDurability, defaultMaxDurability)
		local durability = clampWeaponDurability(itemId, weaponMeta.durability, maxDurability)
		part:SetAttribute("MaxDurability", maxDurability)
		part:SetAttribute("Durability", durability)
	end
	part.Touched:Connect(function(hit)
		local character = hit:FindFirstAncestorOfClass("Model")
		if not character then
			return
		end

		local player = Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end

		tryPickupDrop(player, part)
	end)
end

local function dropItemStacks(player, itemId, amount, weaponMeta)
	local basePosition = getDropPosition(player)
	if not basePosition then
		return 0
	end

	if InventoryConfig.getCategory(itemId) == "ammo" then
		local ammoAmount = getPositiveWholeAmount(amount)
		if ammoAmount <= 0 then
			return 0
		end
		createDropPart(player, itemId, ammoAmount, basePosition, weaponMeta)
		return ammoAmount
	end

	local dropped = 0
	local remaining = clampAmount(amount)
	while remaining > 0 do
		local stack = math.min(remaining, MAX_DROP_STACK)
		createDropPart(player, itemId, stack, basePosition, weaponMeta)
		dropped += stack
		remaining -= stack
	end
	return dropped
end

local function dropCarriedItem(player, itemId, amount)
	local state = getState(player)
	if not state then
		return 0
	end
	if not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local requested = clampRemovalAmountForItem(itemId, amount)
	if requested <= 0 then
		pushUpdate(player)
		return 0
	end

	local available = 0
	if InventoryConfig.getCategory(itemId) == "ammo" then
		available = getTotalCarriedAmountForItem(player, state, itemId)
	else
		local combinedCarried = getCombinedCarriedMap(player, state)
		available = clampAmountForItem(itemId, combinedCarried[itemId] or 0)
	end
	if available <= 0 then
		pushUpdate(player)
		return 0
	end

	local basePosition = getDropPosition(player)
	if not basePosition then
		pushUpdate(player)
		return 0
	end

	local removed = removeCarriedItems(player, itemId, math.min(requested, available))
	if removed > 0 then
		local weaponMeta = nil
		if state and state.weaponMeta then
			weaponMeta = state.weaponMeta[itemId]
		end
		local dropped = dropItemStacks(player, itemId, removed, weaponMeta)
		if dropped < removed then
			addCarriedItem(player, itemId, removed - dropped)
			removed = dropped
		end
		if weaponMeta and state and state.weaponMeta then
			state.weaponMeta[itemId] = nil
		end
		pushUpdate(player)
	else
		pushUpdate(player)
	end
	return removed
end

local function dropAllCarried(player)
	if not getState(player) then
		return
	end

	local state = getState(player)
	if not state then
		return
	end

	local carried = getCombinedCarriedMap(player, state)
	local hadDrops = false
	for itemId, amount in pairs(carried) do
		if amount > 0 then
			dropItemStacks(player, itemId, amount, state.weaponMeta[itemId])
			if state.weaponMeta[itemId] then
				state.weaponMeta[itemId] = nil
			end
			hadDrops = true
		end
	end

	if hadDrops then
		for itemId, amount in pairs(carried) do
			removeCarriedItems(player, itemId, amount)
		end
		pushUpdate(player)
	end
end

local function forfeitAllCarriedOnDownedLeave(player)
	local state = getState(player)
	if not state then
		return
	end

	-- Try normal death-drop behavior first.
	dropAllCarried(player)

	-- If dropping failed (no character/root during disconnect), purge inventory anyway.
	local carried = getCombinedCarriedMap(player, state)
	local removedAny = false
	for itemId, amount in pairs(carried) do
		if amount > 0 then
			local removed = removeCarriedItems(player, itemId, amount)
			if removed > 0 then
				removedAny = true
			end
		end
	end

	for itemId in pairs(state.weaponMeta) do
		state.weaponMeta[itemId] = nil
	end

	if removedAny then
		markDirty(player)
	end
end

local function findPlayerByName(name)
	if typeof(name) ~= "string" then
		return nil
	end

	local lowered = string.lower(name)
	if lowered == "" or lowered == "me" then
		return nil
	end

	for _, candidate in ipairs(Players:GetPlayers()) do
		if string.lower(candidate.Name) == lowered then
			return candidate
		end
	end

	for _, candidate in ipairs(Players:GetPlayers()) do
		if string.sub(string.lower(candidate.Name), 1, #lowered) == lowered then
			return candidate
		end
	end

	return nil
end

local function resolveTargetPlayer(requestingPlayer, payload)
	if typeof(payload) ~= "table" then
		return requestingPlayer
	end

	if typeof(payload.targetUserId) == "number" then
		local byUserId = Players:GetPlayerByUserId(payload.targetUserId)
		if byUserId then
			return byUserId
		end
	end

	local byName = findPlayerByName(payload.targetName)
	if byName then
		return byName
	end

	return requestingPlayer
end

function InventoryService._applyPlayerState(targetPlayer, stateName)
	if typeof(stateName) ~= "string" or not targetPlayer then
		return false
	end

	local character = targetPlayer.Character
	if not character then
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid then
		return false
	end

	local key = string.lower(stateName)
	humanoid.PlatformStand = false
	if root then
		root.Anchored = false
	end
	targetPlayer:SetAttribute("ForceOfficialDeath", false)

	if key == "normal" then
		humanoid.Health = humanoid.MaxHealth
		targetPlayer:SetAttribute("IsDowned", false)
		targetPlayer:SetAttribute("DevState", "normal")
		return true
	end

	if key == "injured" then
		humanoid.Health = math.max(10, math.min(humanoid.MaxHealth, math.floor(humanoid.MaxHealth * 0.35)))
		targetPlayer:SetAttribute("IsDowned", false)
		targetPlayer:SetAttribute("DevState", "injured")
		return true
	end

	if key == "downed" then
		humanoid.Health = math.max(1, math.min(humanoid.Health > 0 and humanoid.Health or humanoid.MaxHealth, 5))
		targetPlayer:SetAttribute("IsDowned", true)
		targetPlayer:SetAttribute("DevState", "downed")
		return true
	end

	if key == "frozen" then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		if root then
			root.Anchored = true
		end
		targetPlayer:SetAttribute("DevState", "frozen")
		return true
	end

	if key == "kill" then
		targetPlayer:SetAttribute("ForceOfficialDeath", true)
		humanoid.Health = 0
		targetPlayer:SetAttribute("DevState", "killed")
		return true
	end

	return false
end

function InventoryService._handleDepositAction(player, itemId, payload, state)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		sendNotice(player, "Invalid item")
		return true
	end

	local amount = clampAmountForItem(itemId, payload.amount or 1)
	local moved = removeCarriedItems(player, itemId, amount)
	if moved > 0 then
		state.safe[itemId] = (state.safe[itemId] or 0) + moved
		markDirty(player)
		pushUpdate(player)
		sendNotice(player, string.format("Deposited %s x%d", InventoryConfig.getDisplayName(itemId), moved))
	else
		sendNotice(player, "You do not have that item in inventory")
	end

	return true
end

function InventoryService._handleWithdrawAction(player, itemId, payload, state)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		sendNotice(player, "Invalid item")
		return true
	end

	local amount = clampAmountForItem(itemId, payload.amount or 1)
	local moved = transferBetweenMaps(state.safe, {}, itemId, amount, availableCarryAmountForItem(player, state, itemId))
	if moved > 0 then
		local granted = addCarriedItem(player, itemId, moved)
		if granted < moved then
			state.safe[itemId] = (state.safe[itemId] or 0) + (moved - granted)
		end
		markDirty(player)
		pushUpdate(player)
		if granted <= 0 then
			sendNotice(player, "Inventory full")
			return true
		end
		if granted > 0 then
			sendNotice(player, string.format("Withdrew %s x%d", InventoryConfig.getDisplayName(itemId), granted))
		end
		if granted < moved then
			sendNotice(player, "Inventory full: partial withdraw")
		end
	else
		sendNotice(player, "No item available to withdraw")
	end

	return true
end

function InventoryService._handleCloseAccessAction(player, action)
	if action == "CloseSafe" then
		revokeSafeAccess(player)
		return true
	end

	if action == "CloseVendor" then
		revokeVendorAccess(player)
		return true
	end

	if action == "CloseRepair" then
		revokeRepairAccess(player)
		return true
	end

	if action == "ClosePawn" then
		revokePawnAccess(player)
		return true
	end

	if action == "CloseStore" then
		revokeStoreAccess(player)
		return true
	end

	return false
end

function InventoryService._handleStorageAction(player, action, itemId, payload, state)
	if action == "Deposit" then
		return InventoryService._handleDepositAction(player, itemId, payload, state)
	end

	if action == "Withdraw" then
		return InventoryService._handleWithdrawAction(player, itemId, payload, state)
	end

	return InventoryService._handleCloseAccessAction(player, action)
end

function InventoryService._handleCarryAction(player, action, itemId, payload, state)
	if action == "DropItem" then
		if typeof(itemId) == "string" then
			dropCarriedItem(player, itemId, clampAmount(payload.amount or 1))
		end
		return true
	end

	if action == "DropAll" then
		dropAllCarried(player)
		return true
	end

	if action == "ConsumeCarried" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return true
		end
		if not canUseCarriedItem(player, itemId) then
			return true
		end
		if itemId == BODY_ARMOR_ITEM_ID then
			local canUseArmor, reason = ShieldService.CanUseBodyArmor(player)
			if not canUseArmor then
				sendNotice(player, reason or "Shield is already full")
				return true
			end

			local removedArmor = removeCarriedItems(player, itemId, 1)
			if removedArmor <= 0 then
				return true
			end

			local applied, applyReason = ShieldService.ApplyBodyArmor(player)
			if not applied then
				addCarriedItem(player, itemId, removedArmor)
				sendNotice(player, applyReason or "Could not equip body armor")
				return true
			end

			pushUpdate(player)
			sendNotice(player, "Body armor equipped")
			return true
		end

		local amount = clampAmountForItem(itemId, payload.amount or 1)
		local removed = removeCarriedItems(player, itemId, amount)
		if removed > 0 then
			pushUpdate(player)
		end
		return true
	end

	if action == "EquipItem" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		if not itemUsesToolRepresentation(itemId) then
			sendNotice(player, "That item cannot be equipped")
			return true
		end

		local amount = clampAmountForItem(itemId, payload.amount or 1)
		local availableInState = clampAmountForItem(itemId, state.carried[itemId] or 0)
		if availableInState <= 0 then
			sendNotice(player, "Item is already equipped")
			return true
		end

		if InventoryConfig.isWeaponItem(itemId) or FishingConfig.isRodItemId(itemId) then
			local defaultMaxDurability = getDurableItemMaxDurability(itemId)
			local weaponMeta = state.weaponMeta and state.weaponMeta[itemId] or nil
			local maxDurability = clampWeaponDurability(itemId, weaponMeta and weaponMeta.maxDurability or defaultMaxDurability, defaultMaxDurability)
			local durability = clampWeaponDurability(itemId, weaponMeta and weaponMeta.durability or maxDurability, maxDurability)
			if durability <= 0 then
				sendNotice(player, string.format("%s is broken. Repair it before equipping.", InventoryConfig.getDisplayName(itemId)))
				return true
			end
		end

		if countEquippedInventoryTools(player) >= MAX_EQUIPPED_TOOL_SLOTS then
			sendNotice(player, string.format("Only %d items can be equipped. Unequip one first.", MAX_EQUIPPED_TOOL_SLOTS))
			return true
		end

		local equipAmount = math.min(amount, availableInState)
		local granted = giveToolItem(player, itemId, equipAmount, state.weaponMeta and state.weaponMeta[itemId] or nil, true)
		if granted <= 0 then
			sendNotice(player, "Could not equip item")
			return true
		end

		local remainingState = availableInState - granted
		if remainingState > 0 then
			state.carried[itemId] = remainingState
		else
			state.carried[itemId] = nil
		end
		markDirty(player)
		pushUpdate(player)
		sendNotice(player, string.format("Equipped %s", InventoryConfig.getDisplayName(itemId)))
		return true
	end

	if action == "UnequipItem" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		if not itemUsesToolRepresentation(itemId) then
			sendNotice(player, "That item cannot be unequipped")
			return true
		end

		local amount = clampAmountForItem(itemId, payload.amount or 1)
		local removed = removeToolItems(player, itemId, amount)
		if removed <= 0 then
			sendNotice(player, "Item is not equipped")
			return true
		end

		local added = addStateCarriedItems(state, itemId, removed)
		if added < removed then
			giveToolItem(player, itemId, removed - added, state.weaponMeta and state.weaponMeta[itemId] or nil)
		end

		markDirty(player)
		pushUpdate(player)
		sendNotice(player, string.format("Unequipped %s", InventoryConfig.getDisplayName(itemId)))
		return true
	end

	return false
end

function InventoryService._handleCommerceAction(player, action, itemId, payload)
	if action == "RepairWeapon" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		local targetPlayer = player
		if RunService:IsStudio() or AdminConfig.isAdmin(player.UserId) then
			targetPlayer = resolveTargetPlayer(player, payload)
		elseif not _hasRepairAccess(player) then
			sendNotice(player, "Use a repair table first")
			return true
		end
		repairWeaponTool(targetPlayer, itemId)
		return true
	end

	if action == "SellWeapon" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		local targetPlayer = player
		if RunService:IsStudio() or AdminConfig.isAdmin(player.UserId) then
			targetPlayer = resolveTargetPlayer(player, payload)
		elseif not _hasPawnAccess(player) then
			sendNotice(player, "Use a pawn shop first")
			return true
		end
		sellWeaponTool(targetPlayer, itemId)
		return true
	end

	if action == "BuyPawnItem" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		local hasThiefGiverAccess = itemId == (BurglaryConfig.LOCKPICK_ITEM_ID or "lockpick")
			and JobService.HasClaimedStarterReward(player, "burglary")
			and isPlayerNearTaggedInstance(player, "ThiefJobGiver", 12)
		if not (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) and not (_hasPawnAccess(player) or hasThiefGiverAccess) then
			if itemId == (BurglaryConfig.LOCKPICK_ITEM_ID or "lockpick") then
				sendNotice(player, "Visit the thief giver or use a pawn shop first")
			else
				sendNotice(player, "Use a pawn shop first")
			end
			return true
		end
		buyPawnItem(player, itemId)
		return true
	end

	if action == "BuyWeaponCase" then
		local caseId = payload.caseId
		if typeof(caseId) ~= "string" or not InventoryConfig.isWeaponCaseId(caseId) then
			sendNotice(player, "Invalid weapon case")
			return true
		end
		if not (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) and not _hasVendorAccess(player) then
			sendNotice(player, "Use a weapon vendor first")
			return true
		end
		buyWeaponCaseWithWallet(player, caseId)
		return true
	end

	if action == "BuyStoreItem" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		local category = InventoryConfig.getCategory(itemId)
		local requiredStoreType = nil
		if category == "ammo" then
			requiredStoreType = "ammo"
		elseif category == "fishing" then
			requiredStoreType = "fishing"
		elseif category == "hacking" then
			requiredStoreType = "hacking"
		end
		if not (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) and not _hasStoreAccess(player, requiredStoreType) then
			sendNotice(player, "Use a store first")
			return true
		end
		if category == "ammo" then
			buyStoreAmmo(player, itemId)
		elseif category == "fishing" then
			buyStoreRod(player, itemId)
		elseif category == "hacking" then
			buyStoreHackingItem(player, itemId)
		else
			sendNotice(player, "That item is not sold here")
		end
		return true
	end

	if action == "SellFish" then
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			sendNotice(player, "Invalid item")
			return true
		end
		if not (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) and not _hasStoreAccess(player, "fishing") then
			sendNotice(player, "Use a fishing shop first")
			return true
		end
		sellFishItem(player, itemId, clampAmount(payload.amount or 1))
		return true
	end

	if action == "CallVehicle" then
		local vehicleKey = payload.vehicleId
		if typeof(vehicleKey) ~= "string" or vehicleKey == "" then
			vehicleKey = payload.templateName
		end
		local ok, message = CarService.CallOwnedVehicle(player, vehicleKey)
		if not ok and typeof(message) == "string" then
			sendNotice(player, message)
		end
		pushUpdate(player)
		return true
	end

	return false
end

function InventoryService._handleDebugAction(player, action, itemId, payload)
	if not (RunService:IsStudio() or AdminConfig.isAdmin(player.UserId)) then
		return false
	end

	if action == "DebugGrant" then
		local targetPlayer = resolveTargetPlayer(player, payload)
		if not getState(targetPlayer) then
			return true
		end
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return true
		end
		local granted = addCarriedItem(targetPlayer, itemId, clampAmount(payload.amount or 1))
		if granted > 0 then
			pushUpdate(targetPlayer)
			sendNotice(targetPlayer, string.format("Received %s (x%d)", InventoryConfig.getDisplayName(itemId), granted))
		else
			sendNotice(targetPlayer, "Inventory full")
		end
		return true
	end

	if action == "DebugSetState" then
		local targetPlayer = resolveTargetPlayer(player, payload)
		if InventoryService._applyPlayerState(targetPlayer, payload.stateName) then
			pushUpdate(targetPlayer)
		end
		return true
	end

	if action == "DebugTakeDamage" then
		local targetPlayer = resolveTargetPlayer(player, payload)
		local requested = payload.amount
		if typeof(requested) ~= "number" then
			requested = 25
		end
		local damageAmount = math.clamp(math.floor(requested), 1, 1000)
		local healthDamage, absorbedByShield = ShieldService.ApplyDamage(targetPlayer, damageAmount)
		sendNotice(player, string.format("Debug damage -> %s | requested:%d absorbed:%d health:%d", targetPlayer.Name, damageAmount, absorbedByShield, healthDamage))
		return true
	end

	if action == "DebugAddShield" then
		local targetPlayer = resolveTargetPlayer(player, payload)
		local requested = payload.amount
		if typeof(requested) ~= "number" then
			requested = 25
		end
		local shieldAmount = math.clamp(math.floor(requested), 1, 1000)
		local added, currentShield, maxShield = ShieldService.AddShield(targetPlayer, shieldAmount)
		sendNotice(player, string.format("Debug shield -> %s | +%d (%d/%d)", targetPlayer.Name, added, currentShield, maxShield))
		return true
	end

	if action == "DebugSetWeaponDurability" then
		local targetPlayer = resolveTargetPlayer(player, payload)
		local targetState = getState(targetPlayer)
		if not targetState then
			return true
		end
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
			sendNotice(player, "Invalid weapon item")
			return true
		end
		local tool = findToolByItemId(targetPlayer, itemId)
		if not tool then
			sendNotice(player, "Target does not have that weapon equipped/in inventory")
			return true
		end

		local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), InventoryConfig.getWeaponMaxDurability(itemId))
		local desiredDurability = payload.durability
		if typeof(desiredDurability) ~= "number" then
			desiredDurability = maxDurability
		end
		desiredDurability = clampWeaponDurability(itemId, desiredDurability, maxDurability)
		applyWeaponStatsToTool(tool, itemId, desiredDurability, maxDurability)
		targetState.weaponMeta[itemId] = {
			maxDurability = maxDurability,
			durability = desiredDurability,
		}
		markDirty(targetPlayer)
		pushUpdate(targetPlayer)
		sendNotice(player, string.format("Set %s durability to %d/%d for %s", InventoryConfig.getDisplayName(itemId), desiredDurability, maxDurability, targetPlayer.Name))
		return true
	end

	if action == "DebugInspectWeapon" then
		local targetPlayer = resolveTargetPlayer(player, payload)
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
			sendNotice(player, "Invalid weapon item")
			return true
		end
		local tool = findToolByItemId(targetPlayer, itemId)
		if not tool then
			sendNotice(player, "Target does not have that weapon equipped/in inventory")
			return true
		end
		local value, durability, maxDurability = getWeaponCurrentValueFromTool(tool, itemId)
		sendNotice(player, string.format("%s (%s): durability %d/%d, value $%d", InventoryConfig.getDisplayName(itemId), targetPlayer.Name, durability, maxDurability, value))
		return true
	end

	return false
end

function InventoryService._handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	local itemId = payload.itemId
	local state = getState(player)
	if not state then
		return
	end

	if InventoryService._handleStorageAction(player, action, itemId, payload, state) then
		return
	end

	if InventoryService._handleCarryAction(player, action, itemId, payload, state) then
		return
	end

	if InventoryService._handleCommerceAction(player, action, itemId, payload) then
		return
	end

	InventoryService._handleDebugAction(player, action, itemId, payload)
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

function InventoryService._createRemotes()
	local function ensureRemote(folder, remoteName, className)
		local remote = folder:FindFirstChild(remoteName)
		if remote and remote.ClassName ~= className then
			remote:Destroy()
			remote = nil
		end
		if not remote then
			remote = Instance.new(className)
			remote.Name = remoteName
			remote.Parent = folder
		end
		return remote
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

	local remoteSpecs = {
		{ key = "getSnapshot", name = InventoryRemotes.GetSnapshot, className = "RemoteFunction" },
		{ key = "action", name = InventoryRemotes.Action, className = "RemoteEvent" },
		{ key = "updated", name = InventoryRemotes.Updated, className = "RemoteEvent" },
		{ key = "safeOpened", name = InventoryRemotes.SafeOpened, className = "RemoteEvent" },
		{ key = "vendorOpened", name = InventoryRemotes.VendorOpened, className = "RemoteEvent" },
		{ key = "weaponCasePurchased", name = InventoryRemotes.WeaponCasePurchased, className = "RemoteEvent" },
		{ key = "repairOpened", name = InventoryRemotes.RepairOpened, className = "RemoteEvent" },
		{ key = "pawnOpened", name = InventoryRemotes.PawnOpened, className = "RemoteEvent" },
		{ key = "storeOpened", name = InventoryRemotes.StoreOpened, className = "RemoteEvent" },
		{ key = "notice", name = InventoryRemotes.Notice, className = "RemoteEvent" },
	}

	for _, spec in ipairs(remoteSpecs) do
		remotes[spec.key] = ensureRemote(folder, spec.name, spec.className)
	end

	remotes.getSnapshot.OnServerInvoke = function(player)
		return getSnapshot(player)
	end
	remotes.action.OnServerEvent:Connect(InventoryService._handleAction)
end

function InventoryService._autosaveLoop()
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

function InventoryService.GetCarriedCount(player, itemId)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local state = getState(player)
	if not state then
		return 0
	end

	local carried = getCombinedCarriedMap(player, state)
	return clampAmountForItem(itemId, carried[itemId] or 0)
end

function InventoryService.GetCarried(player)
	local state = getState(player)
	if not state then
		return {}
	end
	return getCombinedCarriedMap(player, state)
end

function InventoryService.AddCarried(player, itemId, amount)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local requestAmount = clampAmountForItem(itemId, amount or 1)
	if requestAmount <= 0 then
		return 0
	end

	local granted = addCarriedItem(player, itemId, requestAmount)
	if granted > 0 then
		pushUpdate(player)
	end

	return granted
end

function InventoryService.TryConsumeCarried(player, itemId, amount)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return false
	end
	if not canUseCarriedItem(player, itemId) then
		return false
	end

	local requestAmount = clampAmountForItem(itemId, amount or 1)
	if requestAmount <= 0 then
		return false
	end

	local removed = removeCarriedItems(player, itemId, requestAmount)
	if removed <= 0 then
		return false
	end

	pushUpdate(player)
	return removed >= requestAmount
end

function InventoryService.TryConsumeCarriedUnchecked(player, itemId, amount)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return false
	end

	local requestAmount = clampAmountForItem(itemId, amount or 1)
	if requestAmount <= 0 then
		return false
	end

	local removed = removeCarriedItems(player, itemId, requestAmount)
	if removed <= 0 then
		return false
	end

	pushUpdate(player)
	return removed >= requestAmount
end

function InventoryService.GetEquippedWeaponDurability(player, itemId)
	if typeof(itemId) ~= "string" or not InventoryConfig.isWeaponItem(itemId) then
		return nil, nil, true
	end

	local tool = findToolByItemId(player, itemId)
	if not tool then
		return nil, nil, true
	end

	local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), InventoryConfig.getWeaponMaxDurability(itemId))
	local durability = clampWeaponDurability(itemId, tool:GetAttribute("Durability"), maxDurability)
	return durability, maxDurability, durability <= 0
end

function InventoryService.ConsumeEquippedWeaponDurability(player, itemId, amount)
	if typeof(itemId) ~= "string" or not InventoryConfig.isWeaponItem(itemId) then
		return false, nil, nil, true
	end

	local tool = findToolByItemId(player, itemId)
	if not tool then
		return false, nil, nil, true
	end

	local maxDurability = clampWeaponDurability(itemId, tool:GetAttribute("MaxDurability"), InventoryConfig.getWeaponMaxDurability(itemId))
	local durability = clampWeaponDurability(itemId, tool:GetAttribute("Durability"), maxDurability)
	if durability <= 0 then
		return false, durability, maxDurability, true
	end

	local wear = 1
	if typeof(amount) == "number" then
		wear = math.max(1, math.floor(amount))
	end

	local nextDurability = math.max(0, durability - wear)
	applyWeaponStatsToTool(tool, itemId, nextDurability, maxDurability)

	local state = getState(player)
	if state then
		state.weaponMeta[itemId] = {
			maxDurability = maxDurability,
			durability = nextDurability,
		}
	end

	markDirty(player)
	pushUpdate(player)

	if nextDurability <= 0 then
		forceUnequipTool(player, tool)
		sendNotice(player, string.format("%s broke. Repair it before using.", InventoryConfig.getDisplayName(itemId)))
		return false, nextDurability, maxDurability, true
	end

	return true, nextDurability, maxDurability, false
end

function InventoryService.GrantCarriedItem(player, itemId, amount, fishSizeMultiplier)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return 0
	end

	local requestAmount = clampAmountForItem(itemId, amount or 1)
	if requestAmount <= 0 then
		return 0
	end

	local granted = addCarriedItem(player, itemId, requestAmount, fishSizeMultiplier)
	if granted > 0 then
		pushUpdate(player)
	end

	return granted
end

function InventoryService.GrantCaseRewardItem(player, itemId, amount)
	if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
		return false, "invalid_item", 0
	end

	local state = getState(player)
	if not state then
		return false, "no_state", 0
	end

	local requestAmount = clampAmountForItem(itemId, amount or 1)
	if requestAmount <= 0 then
		return false, "invalid_amount", 0
	end

	local granted = addCarriedItem(player, itemId, requestAmount)
	if granted > 0 then
		pushUpdate(player)
		return true, "inventory", granted
	end

	local currentSafe = clampAmountForItem(itemId, state.safe[itemId] or 0)
	state.safe[itemId] = clampAmountForItem(itemId, currentSafe + requestAmount)
	if InventoryConfig.isWeaponItem(itemId) then
		state.weaponMeta[itemId] = getFreshWeaponMeta(itemId)
	end
	markDirty(player)
	pushUpdate(player)

	return true, "safe", requestAmount
end

function InventoryService.SendNotice(player, message)
	if not player or typeof(message) ~= "string" or message == "" then
		return
	end
	sendNotice(player, message)
end

function InventoryService.OpenSafeForPlayer(player, safeInstance, durationSeconds)
	if not player or not safeInstance or not getState(player) then
		return false
	end
	if not safeInstance:IsDescendantOf(workspace) then
		return false
	end

	grantSafeAccess(player, safeInstance)
	grantExternalSafeAccess(player, safeInstance, durationSeconds)
	pushUpdate(player)
	if remotes.safeOpened then
		remotes.safeOpened:FireClient(player, safeInstance.Name)
	end
	return true
end

function InventoryService.StealFromSafeOwner(thiefPlayer, ownerUserId, maxItemTypes)
	if typeof(ownerUserId) ~= "number" or ownerUserId <= 0 then
		return false, "Invalid safe owner", {}
	end
	if ownerUserId == thiefPlayer.UserId then
		return false, "Cannot steal from your own safe", {}
	end

	if ownerUserId == (BurglaryConfig["TEST_SAFE_OWNER_USER_ID"] or 123456789) then
		return false, "Safe is empty", {}
	end

	local ownerPlayer = Players:GetPlayerByUserId(ownerUserId)
	if not ownerPlayer then
		return false, "Safe owner is not online", {}
	end

	local ownerState = getState(ownerPlayer)
	local thiefState = getState(thiefPlayer)
	if not ownerState or not thiefState then
		return false, "Inventory data unavailable", {}
	end

	local candidates = {}
	for itemId, amount in pairs(ownerState.safe) do
		if typeof(itemId) == "string" and InventoryConfig.isValidItem(itemId) and typeof(amount) == "number" and amount > 0 then
			table.insert(candidates, itemId)
		end
	end

	if #candidates == 0 then
		return false, "Safe is empty", {}
	end

	local limit = 3
	if typeof(maxItemTypes) == "number" then
		limit = math.clamp(math.floor(maxItemTypes), 1, 8)
	end

	local randomSource = Random.new(math.floor(os.clock() * 1000) + thiefPlayer.UserId + ownerUserId)
	local stolen = {}
	local stoleAny = false

	while #candidates > 0 and limit > 0 do
		local pickIndex = randomSource:NextInteger(1, #candidates)
		local itemId = table.remove(candidates, pickIndex)
		local available = clampAmountForItem(itemId, ownerState.safe[itemId] or 0)
		if available > 0 then
			local desired = randomSource:NextInteger(1, math.max(1, available))
			local granted = addCarriedItem(thiefPlayer, itemId, desired)
			if granted > 0 then
				ownerState.safe[itemId] = available - granted
				if ownerState.safe[itemId] <= 0 then
					ownerState.safe[itemId] = nil
				end
				stolen[itemId] = granted
				stoleAny = true
				limit -= 1
			end
		end
	end

	if not stoleAny then
		return false, "Inventory full", {}
	end

	markDirty(ownerPlayer)
	markDirty(thiefPlayer)
	pushUpdate(ownerPlayer)
	pushUpdate(thiefPlayer)

	return true, nil, stolen
end

-- Returns a shallow copy of the player's current safe contents: {itemId = count}
function InventoryService.GetSafeSnapshot(player)
	local state = getState(player)
	if not state then
		return {}
	end
	local snapshot = {}
	for itemId, amount in pairs(state.safe) do
		if typeof(itemId) == "string" and typeof(amount) == "number" and amount > 0 then
			snapshot[itemId] = amount
		end
	end
	return snapshot
end

-- Merges a previously saved safe snapshot back into the player's safe contents.
-- Does not remove items that are already there; only adds the saved ones.
function InventoryService.RestoreSafeSnapshot(player, snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end
	local state = getState(player)
	if not state then
		return
	end
	for itemId, amount in pairs(snapshot) do
		if typeof(itemId) == "string" and InventoryConfig.isValidItem(itemId)
			and typeof(amount) == "number" and amount > 0 then
			state.safe[itemId] = (state.safe[itemId] or 0) + math.floor(amount)
		end
	end
	markDirty(player)
	pushUpdate(player)
end

function InventoryService.Init()
	rebuildWeaponCaseProductMap()
	do
		local ReceiptRouter = require(script.Parent.ReceiptRouter)
		for productId, caseId in pairs(caseIdByProductId) do
			local cid = caseId
			ReceiptRouter.RegisterHandler(productId, function(player, receiptInfo)
				local success, rewardItemId, destination, errorMessage = grantWeaponCaseReward(player, cid)
				if not success then
					warn("Weapon case receipt grant failed", receiptInfo.ProductId, errorMessage)
					return false
				end
				sendWeaponCaseRewardNotice(player, cid, rewardItemId, destination, "opened through Robux")
				fireWeaponCasePurchased(player, cid, rewardItemId, destination)
				task.delay(WEAPON_CASE_PUSH_DELAY_SECONDS, function()
					if player and player.Parent then pushUpdate(player) end
				end)
				return true
			end)
		end
	end
	InventoryService._createRemotes()
	ensureReplicatedInventoryResources()
	JobService.RegisterStarterRewardClaimHandler(function(player, jobId)
		if jobId ~= "burglary" then
			return false
		end
		local itemId = BurglaryConfig.LOCKPICK_ITEM_ID or "lockpick"
		if typeof(itemId) ~= "string" or not InventoryConfig.isValidItem(itemId) then
			return false
		end

		local maxStack = InventoryConfig.getMaxStack(itemId)
		if typeof(maxStack) ~= "number" or maxStack <= 0 then
			return false
		end

		local currentCount = math.max(0, InventoryService.GetCarriedCount(player, itemId) or 0)
		if currentCount >= maxStack then
			return true
		end

		local granted = math.max(0, InventoryService.GrantCarriedItem(player, itemId, maxStack - currentCount) or 0)
		return currentCount + granted >= maxStack
	end)
	CarService.SetInventoryChangedCallback(function(player)
		pushUpdate(player)
	end)
	CarService.SetNoticeCallback(function(player, message)
		sendNotice(player, message)
	end)
	ensureSafes()
	ensureWeaponVendors()
	ensureRepairTables()
	ensurePawnShops()
	ensureStores()

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
		hookCharacter(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		if player:GetAttribute("IsDowned") == true then
			forfeitAllCarriedOnDownedLeave(player)
		end
		savePlayer(player)
		releaseOwnedSafes(player)
		revokeVendorAccess(player)
		revokeRepairAccess(player)
		revokePawnAccess(player)
		revokeStoreAccess(player)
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

	InventoryService._autosaveLoop()
end

return InventoryService
