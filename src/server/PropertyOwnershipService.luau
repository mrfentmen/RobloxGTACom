local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")

local BurglaryConfig   = require(game:GetService("ReplicatedStorage").Shared.BurglaryConfig)
local InventoryService = require(script.Parent.InventoryService)
local MoneyService     = require(script.Parent.MoneyService)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

local MARKET_TAG = BurglaryConfig.Tags.MarketHome

-- DataStores
-- Per-property: "prop_<homeName>" -> ownerUserId (number)
local propStore       = DataStoreAdapter.GetDataStore("PropertyOwnership_v1")
-- Per-player:   "player_<userId>" -> { tier, safeSnapshot }
local playerPropStore = DataStoreAdapter.GetDataStore("PlayerProperty_v1")

local PropertyOwnershipService = {}

-- In-memory state
local ownershipCache   = {}   -- homeName -> ownerUserId | nil
local playerOwnedHome  = {}   -- userId   -> home instance
local playerSavedData  = {}   -- userId   -> {tier, safeSnapshot} | false
local claimConnections = {}   -- home     -> RBXScriptConnection

local function normalizeDistrict(value)
	if typeof(value) ~= "string" then
		return nil
	end
	local token = string.lower(value)
	if token == "low" or token == "lowclass" or token == "low_class" then
		return "low"
	end
	if token == "middle" or token == "mid" or token == "midclass" or token == "mid_class" then
		return "middle"
	end
	if token == "high" or token == "highclass" or token == "high_class" then
		return "high"
	end
	return nil
end

local function getHomeDistrict(home)
	return normalizeDistrict(home:GetAttribute("BurglaryAreaType"))
		or normalizeDistrict(home:GetAttribute("District"))
		or normalizeDistrict(home:GetAttribute("AreaType"))
		or normalizeDistrict(home:GetAttribute("PropertyTier"))
		or "low"
end

local function isHomeDoorCandidate(descendant)
	if not descendant:IsA("BasePart") then
		return false
	end
	if CollectionService:HasTag(descendant, BurglaryConfig.Tags.Door)
		or CollectionService:HasTag(descendant, BurglaryConfig.Tags.TestDoor)
		or descendant:GetAttribute("IsBurglaryDoor") == true
		or descendant:GetAttribute("IsHomeDoor") == true then
		return true
	end

	local name = string.lower(descendant.Name)
	if string.find(name, "door", 1, true)
		and not string.find(name, "doormat", 1, true)
		and not string.find(name, "doorbell", 1, true)
		and descendant.Size.Y >= 3 then
		return true
	end

	return false
end

local function shouldSyncOwnershipToDescendant(descendant)
	if CollectionService:HasTag(descendant, BurglaryConfig.Tags.TestDoor)
		or CollectionService:HasTag(descendant, BurglaryConfig.Tags.TestSafe) then
		return false
	end
	return CollectionService:HasTag(descendant, BurglaryConfig.Tags.Door)
		or CollectionService:HasTag(descendant, BurglaryConfig.Tags.Safe)
		or CollectionService:HasTag(descendant, BurglaryConfig.Tags.Register)
		or descendant:GetAttribute("IsBurglaryDoor") == true
end

local function configureHomeForBurglary(home)
	local district = getHomeDistrict(home)
	home:SetAttribute("IsRobbableHome", true)
	home:SetAttribute("HomeDistrict", district)
	home:SetAttribute("BurglaryAreaType", district)
	home:SetAttribute("RequirePurchaseForOwnership", true)

	for _, descendant in ipairs(home:GetDescendants()) do
		descendant:SetAttribute("HomeDistrict", district)
		if descendant:GetAttribute("BurglaryAreaType") == nil then
			descendant:SetAttribute("BurglaryAreaType", district)
		end

		if isHomeDoorCandidate(descendant) then
			descendant:SetAttribute("IsBurglaryDoor", true)
			descendant:SetAttribute("RequirePurchaseForOwnership", true)
			descendant:SetAttribute("IsHomeDoor", true)
			if descendant:IsA("BasePart") then
				-- Keep doors physically blocking by default; owner/open-door scripts can still open them.
				descendant.CanCollide = true
				descendant.CanQuery = true
			end
		end
	end
end

-- Helpers

local function getHomeId(home)
	local attr = home:GetAttribute("PropertyId")
	if typeof(attr) == "string" and attr ~= "" then return attr end
	return home.Name
end

local function getHomeTier(home)
	local attr = home:GetAttribute("PropertyTier")
	if typeof(attr) == "string" and attr ~= "" then return string.lower(attr) end
	return "low"
end

local function isOnMarket(home)
	return home:GetAttribute("OnMarketHome") == true
end

local function setOnMarket(home, value)
	home:SetAttribute("OnMarketHome", value)
end

local function getClaimCost(home)
	local cost = home:GetAttribute("PropertyPrice")
	if typeof(cost) == "number" and cost > 0 then return math.floor(cost) end
	return 0
end

local function clearOwnership(home)
	home:SetAttribute("owner",       0)
	home:SetAttribute("OwnerUserId", 0)
	home:SetAttribute("OwnerName",   "")
	for _, d in ipairs(home:GetDescendants()) do
		if shouldSyncOwnershipToDescendant(d) then
			d:SetAttribute("owner",       0)
			d:SetAttribute("OwnerUserId", 0)
			d:SetAttribute("OwnerName",   "")
		end
	end
end

local function applyOwnership(home, userId, userName)
	home:SetAttribute("owner",       userId)
	home:SetAttribute("OwnerUserId", userId)
	home:SetAttribute("OwnerName",   userName or "")
	for _, d in ipairs(home:GetDescendants()) do
		if shouldSyncOwnershipToDescendant(d) then
			d:SetAttribute("owner",       userId)
			d:SetAttribute("OwnerUserId", userId)
			d:SetAttribute("OwnerName",   userName or "")
		end
	end
end

-- DataStore I/O

local function savePropOwnership(homeId, ownerUserId)
	ownershipCache[homeId] = ownerUserId
	task.spawn(function()
		local ok, err = pcall(function()
			if ownerUserId then
				propStore:SetAsync("prop_" .. homeId, ownerUserId)
			else
				propStore:RemoveAsync("prop_" .. homeId)
			end
		end)
		if not ok then warn("PropertyOwnershipService: prop save failed:", err) end
	end)
end

local function loadPropOwnership(homeId)  -- yields
	if ownershipCache[homeId] ~= nil then return ownershipCache[homeId] end
	local ok, result = pcall(function()
		return propStore:GetAsync("prop_" .. homeId)
	end)
	if ok then
		local v = (typeof(result) == "number" and result > 0) and result or nil
		ownershipCache[homeId] = v
		return v
	end
	warn("PropertyOwnershipService: prop load failed for", homeId)
	return nil
end

local function savePlayerData(userId, tier, safeSnapshot)
	task.spawn(function()
		local ok, err = pcall(function()
			playerPropStore:SetAsync("player_" .. userId, {
				tier         = tier,
				safeSnapshot = safeSnapshot or {},
			})
		end)
		if not ok then warn("PropertyOwnershipService: player save failed:", err) end
	end)
end

local function loadPlayerData(userId)  -- yields
	if playerSavedData[userId] ~= nil then
		return if playerSavedData[userId] == false then nil else playerSavedData[userId]
	end
	local ok, result = pcall(function()
		return playerPropStore:GetAsync("player_" .. userId)
	end)
	if ok and typeof(result) == "table" then
		playerSavedData[userId] = result
		return result
	end
	playerSavedData[userId] = false
	return nil
end

-- Prompt

local function resolvePromptPart(home)
	if home:IsA("BasePart") then return home end
	local cp = home:FindFirstChild("ClaimPart")
	if cp and cp:IsA("BasePart") then return cp end
	return home:FindFirstChildWhichIsA("BasePart", true)
end

local function refreshPrompt(prompt, home)
	if not isOnMarket(home) then
		prompt.Enabled = false
		local ownerName = home:GetAttribute("OwnerName") or ""
		prompt.ActionText = "Owned"
		prompt.ObjectText = string.format(
			"%s (%s)", home.Name,
			ownerName ~= "" and ownerName or "Someone"
		)
	else
		prompt.Enabled = true
		local cost = getClaimCost(home)
		prompt.ActionText = cost > 0
			and string.format("Claim Home ($%d)", cost)
			or  "Claim/Reclaim Home"
		prompt.ObjectText = home.Name
	end
end

local function setupClaimPrompt(home)
	local promptPart = resolvePromptPart(home)
	if not promptPart then return end

	local prompt = promptPart:FindFirstChild("MarketHomePrompt")
	if prompt and not prompt:IsA("ProximityPrompt") then
		prompt:Destroy()
		prompt = nil
	end
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name                  = "MarketHomePrompt"
		prompt.MaxActivationDistance = 10
		prompt.HoldDuration          = 1.0
		prompt.RequiresLineOfSight   = false
		prompt.Parent                = promptPart
	end
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY

	refreshPrompt(prompt, home)

	if claimConnections[home] then return end

	claimConnections[home] = prompt.Triggered:Connect(function(player)
		-- Already owned
		if not isOnMarket(home) then
			local ownerId = home:GetAttribute("OwnerUserId")
			if ownerId == player.UserId then
				InventoryService.SendNotice(player, "You already own " .. home.Name)
			else
				InventoryService.SendNotice(player, home.Name .. " is already owned")
			end
			return
		end

		-- One home per player
		if playerOwnedHome[player.UserId] then
			InventoryService.SendNotice(player, "You already own a home")
			return
		end

		local homeTier = getHomeTier(home)

		-- Load saved data (may be cached already)
		local saved = playerSavedData[player.UserId]
		if saved == nil then
			saved = loadPlayerData(player.UserId)
		end

		-- Tier restriction for returning players
		if saved and typeof(saved.tier) == "string" then
			if string.lower(saved.tier) ~= homeTier then
				InventoryService.SendNotice(player, string.format(
					"You can only reclaim a '%s' tier home (this is '%s')",
					saved.tier, homeTier
				))
				return
			end
		end

		-- First-time claim costs money; reclaim is free
		local isReclaim = saved and typeof(saved.tier) == "string"
		if not isReclaim then
			local cost = getClaimCost(home)
			if cost > 0 then
				local spent = MoneyService.TrySpendMoney(player, cost)
				if spent <= 0 then
					InventoryService.SendNotice(player,
						string.format("You are broke. Need $%d to claim this home", cost))
					return
				end
			end
		end

		-- Claim
		local homeId = getHomeId(home)
		setOnMarket(home, false)
		applyOwnership(home, player.UserId, player.Name)
		ownershipCache[homeId]         = player.UserId
		playerOwnedHome[player.UserId] = home
		savePropOwnership(homeId, player.UserId)
		refreshPrompt(prompt, home)

		-- Restore safe snapshot if returning player
		if saved and typeof(saved.safeSnapshot) == "table" and next(saved.safeSnapshot) ~= nil then
			InventoryService.RestoreSafeSnapshot(player, saved.safeSnapshot)
			savePlayerData(player.UserId, homeTier, {})
		else
			savePlayerData(player.UserId, homeTier, {})
		end

		if isReclaim then
			InventoryService.SendNotice(player, "Home reclaimed for free: " .. home.Name)
		else
			InventoryService.SendNotice(player, "You now own " .. home.Name .. "!")
		end
	end)
end

-- Player lifecycle

local function onPlayerRemoving(player)
	local home = playerOwnedHome[player.UserId]
	if home then
		local homeId   = getHomeId(home)
		local homeTier = getHomeTier(home)

		-- Snapshot safe contents
		local safeSnap = InventoryService.GetSafeSnapshot(player)
		savePlayerData(player.UserId, homeTier, safeSnap)

		-- Release property
		ownershipCache[homeId] = nil
		savePropOwnership(homeId, nil)
		setOnMarket(home, true)
		clearOwnership(home)

		local promptPart = resolvePromptPart(home)
		if promptPart then
			local prompt = promptPart:FindFirstChild("MarketHomePrompt")
			if prompt and prompt:IsA("ProximityPrompt") then
				refreshPrompt(prompt, home)
			end
		end
	end
	playerOwnedHome[player.UserId] = nil
	playerSavedData[player.UserId] = nil
end

-- Public API

function PropertyOwnershipService.Init()
	-- Run before BurglaryService so owner attributes are set first
	for _, home in ipairs(CollectionService:GetTagged(MARKET_TAG)) do
		task.spawn(function()
			configureHomeForBurglary(home)
			local homeId      = getHomeId(home)
			local ownerUserId = loadPropOwnership(homeId)  -- yields
			if ownerUserId then
				local p = Players:GetPlayerByUserId(ownerUserId)
				applyOwnership(home, ownerUserId, p and p.Name or "")
				setOnMarket(home, false)
				if p then playerOwnedHome[ownerUserId] = home end
			else
				setOnMarket(home, true)
				clearOwnership(home)
			end
			setupClaimPrompt(home)
		end)
	end

	CollectionService:GetInstanceAddedSignal(MARKET_TAG):Connect(function(home)
		task.spawn(function()
			configureHomeForBurglary(home)
			local homeId      = getHomeId(home)
			local ownerUserId = loadPropOwnership(homeId)  -- yields
			if ownerUserId then
				local p = Players:GetPlayerByUserId(ownerUserId)
				applyOwnership(home, ownerUserId, p and p.Name or "")
				setOnMarket(home, false)
				if p then playerOwnedHome[ownerUserId] = home end
			else
				setOnMarket(home, true)
				clearOwnership(home)
			end
			setupClaimPrompt(home)
		end)
	end)

	-- Pre-load per-player data for anyone already in-game
	local function preloadPlayer(player)
		task.spawn(function() loadPlayerData(player.UserId) end)
	end
	Players.PlayerAdded:Connect(preloadPlayer)
	for _, p in ipairs(Players:GetPlayers()) do preloadPlayer(p) end

	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

return PropertyOwnershipService
