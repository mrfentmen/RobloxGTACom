local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CodeConfig = require(ReplicatedStorage.Shared.CodeConfig)
local CodeRemotes = require(ReplicatedStorage.Shared.CodeRemotes)
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

local CodeService = {}

local PLAYER_STORE_NAME = "CodePlayerRedemptions_v1"
local GLOBAL_STORE_NAME = "CodeGlobalRedemptions_v1"
local ANALYTICS_STORE_NAME = "CodeRedemptionAnalytics_v1"
local PLAYER_ANALYTICS_RECENT_LIMIT = 25

local playerStore = DataStoreAdapter.GetDataStore(PLAYER_STORE_NAME)
local globalStore = DataStoreAdapter.GetDataStore(GLOBAL_STORE_NAME)
local analyticsStore = DataStoreAdapter.GetDataStore(ANALYTICS_STORE_NAME)

local playerData = {}
local serverUsesByCode = {}
local remotes: any = {}

local function keyPlayer(player)
	return string.format("u_%d", player.UserId)
end

local function keyGlobal(code)
	return "g_" .. tostring(code)
end

local function keyAnalyticsCode(code)
	return "code_" .. tostring(code)
end

local function keyAnalyticsPlayer(userId)
	return string.format("player_%d", userId)
end

local function defaultPlayerData()
	return {
		redeemedOnce = {},
	}
end

local function sanitizePlayerData(raw)
	local data = defaultPlayerData()
	if typeof(raw) ~= "table" then
		return data
	end
	if typeof(raw.redeemedOnce) == "table" then
		for code, value in pairs(raw.redeemedOnce) do
			if typeof(code) == "string" and value == true then
				data.redeemedOnce[code] = true
			end
		end
	end
	return data
end

local function loadPlayer(player)
	local ok, result = pcall(function()
		return playerStore:GetAsync(keyPlayer(player))
	end)
	playerData[player] = sanitizePlayerData(ok and result or nil)
end

local function savePlayer(player)
	local data = playerData[player]
	if not data then
		return
	end
	pcall(function()
		playerStore:SetAsync(keyPlayer(player), {
			redeemedOnce = data.redeemedOnce,
		})
	end)
end

local function applyHealth(player, amount)
	if amount <= 0 then
		return 0
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return 0
	end
	local before = humanoid.Health
	humanoid.Health = math.clamp(humanoid.Health + amount, 0, humanoid.MaxHealth)
	return humanoid.Health - before
end

local function applyRewardItems(player, entries)
	if typeof(entries) ~= "table" then
		return 0
	end
	local okInventory, InventoryService = pcall(function()
		return require(script.Parent.InventoryService)
	end)
	if not okInventory then
		return 0
	end

	local totalGranted = 0
	for _, entry in ipairs(entries) do
		if typeof(entry) == "table" and typeof(entry.itemId) == "string" then
			local amount = math.max(1, math.floor(tonumber(entry.amount) or 1))
			totalGranted += InventoryService.GrantCarriedItem(player, entry.itemId, amount)
		end
	end
	return totalGranted
end

local function buildRewardSummary(rewardResults)
	local parts = {}
	if rewardResults.money > 0 then
		table.insert(parts, string.format("$%d", rewardResults.money))
	end
	if rewardResults.itemCount > 0 then
		table.insert(parts, string.format("%d item(s)", rewardResults.itemCount))
	end
	if rewardResults.health > 0 then
		table.insert(parts, string.format("%d health", rewardResults.health))
	end
	if rewardResults.shield > 0 then
		table.insert(parts, string.format("%d shield", rewardResults.shield))
	end

	if #parts == 0 then
		return "Code redeemed."
	end
	return "Code redeemed: " .. table.concat(parts, ", ") .. "."
end

local function auditRedemption(player, code, ok, message)
	local timestamp = os.time()
	local auditCode = code ~= "" and code or "<EMPTY>"
	local success = ok == true
	local reason = tostring(message or (success and "ok" or "unknown"))

	print(string.format(
		"[CodeAnalytics] user=%s (%d) code=%s ok=%s reason=%s at=%d server=%s",
		player.Name,
		player.UserId,
		auditCode,
		tostring(success),
		reason,
		timestamp,
		tostring(game.JobId)
	))

	task.spawn(function()
		pcall(function()
			analyticsStore:UpdateAsync(keyAnalyticsCode(auditCode), function(old)
				local data = typeof(old) == "table" and old or {}
				data.totalAttempts = math.max(0, math.floor(tonumber(data.totalAttempts) or 0)) + 1
				data.totalSuccess = math.max(0, math.floor(tonumber(data.totalSuccess) or 0))
				data.totalFailed = math.max(0, math.floor(tonumber(data.totalFailed) or 0))
				data.lastAttemptAt = timestamp
				data.lastUserId = player.UserId
				data.lastUserName = player.Name
				data.lastServerJobId = tostring(game.JobId)
				data.failureReasons = typeof(data.failureReasons) == "table" and data.failureReasons or {}

				if success then
					data.totalSuccess += 1
					data.lastSuccessAt = timestamp
				else
					data.totalFailed += 1
					data.lastFailedAt = timestamp
					data.failureReasons[reason] = (tonumber(data.failureReasons[reason]) or 0) + 1
				end

				return data
			end)
		end)

		pcall(function()
			analyticsStore:UpdateAsync(keyAnalyticsPlayer(player.UserId), function(old)
				local data = typeof(old) == "table" and old or {}
				data.userId = player.UserId
				data.userName = player.Name
				data.totalAttempts = math.max(0, math.floor(tonumber(data.totalAttempts) or 0)) + 1
				data.totalSuccess = math.max(0, math.floor(tonumber(data.totalSuccess) or 0))
				data.totalFailed = math.max(0, math.floor(tonumber(data.totalFailed) or 0))
				data.lastAttemptAt = timestamp
				data.lastCode = auditCode
				data.lastServerJobId = tostring(game.JobId)
				data.recent = typeof(data.recent) == "table" and data.recent or {}

				local entry = {
					t = timestamp,
					code = auditCode,
					ok = success,
					reason = reason,
					server = tostring(game.JobId),
				}
				table.insert(data.recent, 1, entry)
				while #data.recent > PLAYER_ANALYTICS_RECENT_LIMIT do
					table.remove(data.recent)
				end

				if success then
					data.totalSuccess += 1
					data.lastSuccessAt = timestamp
				else
					data.totalFailed += 1
					data.lastFailedAt = timestamp
				end

				return data
			end)
		end)
	end)
end

local function applyRewards(player, rewards)
	local result = {
		money = 0,
		itemCount = 0,
		health = 0,
		shield = 0,
	}
	if typeof(rewards) ~= "table" then
		return result
	end

	if tonumber(rewards.money) and rewards.money > 0 then
		local okMoney, MoneyService = pcall(function()
			return require(script.Parent.MoneyService)
		end)
		if okMoney then
			result.money = MoneyService.AddMoney(player, math.floor(rewards.money))
		end
	end

	result.itemCount += applyRewardItems(player, rewards.items)
	result.itemCount += applyRewardItems(player, rewards.weapons)
	result.itemCount += applyRewardItems(player, rewards.tools)

	if tonumber(rewards.health) and rewards.health > 0 then
		result.health = applyHealth(player, math.floor(rewards.health))
	end

	if tonumber(rewards.shield) and rewards.shield > 0 then
		local okShield, ShieldService = pcall(function()
			return require(script.Parent.ShieldService)
		end)
		if okShield then
			local added = ShieldService.AddShield(player, math.floor(rewards.shield))
			result.shield = added
		end
	end

	return result
end

local function tryConsumeUsage(player, code, codeDef)
	local usage = codeDef.usage or {}
	local mode = usage.mode or "per_player_once"
	local data = playerData[player]
	if not data then
		return false, "Code data not loaded."
	end

	if mode == "per_player_once" then
		if data.redeemedOnce[code] then
			return false, "You already redeemed this code."
		end
		data.redeemedOnce[code] = true
		savePlayer(player)
		return true, nil
	end

	if mode == "global_once" then
		local claimedAlready = false
		local claimedByOther = false
		local ok = pcall(function()
			globalStore:UpdateAsync(keyGlobal(code), function(old)
				old = typeof(old) == "table" and old or {}
				if old.redeemedOnce == true then
					claimedAlready = true
					if old.ownerUserId ~= player.UserId then
						claimedByOther = true
					end
					return old
				end
				old.redeemedOnce = true
				old.ownerUserId = old.ownerUserId or player.UserId
				return old
			end)
		end)
		if not ok then
			return false, "Code service unavailable."
		end
		if claimedAlready then
			if claimedByOther then
				return false, "This code has already been claimed globally."
			end
			return false, "This code has already been redeemed."
		end
		if claimedByOther then
			return false, "This code has already been claimed globally."
		end
		return true, nil
	end

	if mode == "global_unlimited" then
		return true, nil
	end

	if mode == "server_limited" then
		local limit = math.max(1, math.floor(tonumber(usage.serverMaxUses) or 1))
		local used = serverUsesByCode[code] or 0
		if used >= limit then
			return false, "This code reached the server use limit."
		end
		serverUsesByCode[code] = used + 1
		return true, nil
	end

	return false, "Unsupported code usage mode."
end

local function handleRedeemCode(player, payload)
	local rawCode = payload.code
	local code = CodeConfig.normalize(rawCode)
	if code == "" then
		local failMessage = "Enter a valid code."
		remotes.Result:FireClient(player, { ok = false, message = failMessage })
		auditRedemption(player, code, false, failMessage)
		return
	end

	local codeDef = CodeConfig.getCode(code)
	if not codeDef then
		local failMessage = "Invalid code."
		remotes.Result:FireClient(player, { ok = false, message = failMessage })
		auditRedemption(player, code, false, failMessage)
		return
	end

	local canUse, reason = tryConsumeUsage(player, code, codeDef)
	if not canUse then
		local failMessage = reason or "Cannot redeem this code."
		remotes.Result:FireClient(player, { ok = false, message = failMessage })
		auditRedemption(player, code, false, failMessage)
		return
	end

	local rewards = applyRewards(player, codeDef.rewards)
	local message = buildRewardSummary(rewards)
	remotes.Result:FireClient(player, { ok = true, message = message, code = code })
	auditRedemption(player, code, true, message)
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end
	if payload.action == "RedeemCode" then
		handleRedeemCode(player, payload)
	end
end

function CodeService.Init()
	local folder = ReplicatedStorage:FindFirstChild(CodeRemotes.FolderName)
	if not (folder and folder:IsA("Folder")) then
		folder = Instance.new("Folder")
		folder.Name = CodeRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local actionRemote = folder:FindFirstChild(CodeRemotes.Action)
	if not (actionRemote and actionRemote:IsA("RemoteEvent")) then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = CodeRemotes.Action
		actionRemote.Parent = folder
	end

	local resultRemote = folder:FindFirstChild(CodeRemotes.Result)
	if not (resultRemote and resultRemote:IsA("RemoteEvent")) then
		resultRemote = Instance.new("RemoteEvent")
		resultRemote.Name = CodeRemotes.Result
		resultRemote.Parent = folder
	end

	remotes.Action = actionRemote
	remotes.Result = resultRemote

	actionRemote.OnServerEvent:Connect(handleAction)

	Players.PlayerAdded:Connect(loadPlayer)
	Players.PlayerRemoving:Connect(function(player)
		savePlayer(player)
		playerData[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(loadPlayer, player)
	end
end

return CodeService
