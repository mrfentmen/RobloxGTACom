local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local VoiceChatService = game:GetService("VoiceChatService")

local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local PhoneRemotes = require(ReplicatedStorage.Shared.PhoneRemotes)

local MoneyService = require(script.Parent:WaitForChild("MoneyService"))
local JobService = require(script.Parent:WaitForChild("JobService"))
local DataStoreAdapter = require(script.Parent:WaitForChild("DataStoreAdapter"))

local PhoneService = {}

local REFRESH_SECONDS = 15
local RING_TIMEOUT_SECONDS = 30
local MESSAGE_RETENTION_SECONDS = 7 * 24 * 60 * 60 -- 7 days
local MAX_THREAD_MESSAGES = 120
local MAX_MESSAGE_LENGTH = 180
local STUDIO_BYPASS_RESTRICTIONS = RunService:IsStudio()

local PHONE_STORE_NAME = "PhoneData_v1"
local SAVE_DEBOUNCE_SECONDS = 30
local PERIODIC_SAVE_SECONDS = 300 -- 5 minutes
local VERIFICATION_GAMEPASS_ID = 0 -- TODO: replace with your real gamepass id
local MAX_CALL_HISTORY = 120
local DIAG_HEARTBEAT_TIMEOUT_SECONDS = 12
local DIAG_MAX_EVENTS = 30

local sessionCallOrder = 0

local APP_DEFINITIONS = {
	{ id = "home", displayName = "Home", starter = true },
	{ id = "profile", displayName = "Profile" },
	{ id = "messenger", displayName = "Messenger" },
	{ id = "map", displayName = "Map" },
	{ id = "phone", displayName = "Phone" },
	{ id = "settings", displayName = "Settings" },
}

local APP_LOOKUP = {}
for _, app in ipairs(APP_DEFINITIONS) do
	APP_LOOKUP[app.id] = app
end

local playerState = {}
local remotes = {}
local phoneStore = nil -- set in Init()
local pendingSaves = {} -- [player] = true (debounce tracker)
local clientDiagnostics = {} -- [player] = { lastHeartbeatAt, warnedStalled, events = { {t, kind, summary} } }

local function appendDiagnosticEvent(player, kind, summary)
	if typeof(summary) ~= "string" then
		summary = tostring(summary)
	end
	if #summary > 180 then
		summary = string.sub(summary, 1, 180)
	end

	local bucket = clientDiagnostics[player]
	if not bucket then
		bucket = {
			lastHeartbeatAt = os.clock(),
			warnedStalled = false,
			events = {},
		}
		clientDiagnostics[player] = bucket
	end

	table.insert(bucket.events, {
		t = os.time(),
		kind = kind,
		summary = summary,
	})
	while #bucket.events > DIAG_MAX_EVENTS do
		table.remove(bucket.events, 1)
	end
end

local function diagnosticsSummary(player)
	local bucket = clientDiagnostics[player]
	if not bucket or #bucket.events == 0 then
		return "no client breadcrumbs"
	end

	local parts = {}
	for _, event in ipairs(bucket.events) do
		table.insert(parts, string.format("[%d][%s] %s", event.t, tostring(event.kind), tostring(event.summary)))
	end
	return table.concat(parts, " | ")
end

local function handleDiagnostics(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local kind = typeof(payload.kind) == "string" and payload.kind or "unknown"
	local summary = typeof(payload.summary) == "string" and payload.summary or ""
	appendDiagnosticEvent(player, kind, summary)

	local bucket = clientDiagnostics[player]
	if not bucket then
		return
	end

	if kind == "heartbeat" then
		bucket.lastHeartbeatAt = os.clock()
		bucket.warnedStalled = false
	end
end

local function newCallState()
	return {
		status = "idle", -- idle | dialing | ringing | connected
		withUserId = nil,
		startedAt = 0,
		direction = nil, -- outgoing | incoming
	}
end

local function newState()
	return {
		isOpen = false,
		activeApp = "home",
		appHistory = {}, -- stack of previous app ids for GoBack
		blockIncomingCalls = false,
		blockIncomingMessages = false,
		isVerified = false,
		blockedUserIds = {}, -- [userId] = true
		conversations = {}, -- [userId] = { {fromUserId, text, sentAt} }
		callHistory = {}, -- session-only: { otherUserId, direction, status, sentAt, order }
		unreadByUserId = {}, -- [userId] = count
		activeConversationUserId = nil,
		call = newCallState(),
	}
end

local function appendCallHistory(state, otherUserId, direction, status)
	if typeof(otherUserId) ~= "number" then
		return
	end
	sessionCallOrder += 1
	state.callHistory[#state.callHistory + 1] = {
		otherUserId = otherUserId,
		direction = typeof(direction) == "string" and direction or "unknown",
		status = typeof(status) == "string" and status or "logged",
		sentAt = os.time(),
		order = sessionCallOrder,
	}
	while #state.callHistory > MAX_CALL_HISTORY do
		table.remove(state.callHistory, 1)
	end
end

local function getState(player)
	local state = playerState[player]
	if state then
		return state
	end

	state = newState()
	playerState[player] = state
	return state
end

local function getClockText()
	return os.date("%H:%M")
end

local function buildAppsSnapshot(activeApp)
	local apps = table.create(#APP_DEFINITIONS)
	for _, app in ipairs(APP_DEFINITIONS) do
		table.insert(apps, {
			id = app.id,
			displayName = app.displayName,
			isActive = app.id == activeApp,
			isStarter = app.starter == true,
		})
	end
	return apps
end

local function sanitizeText(text)
	if typeof(text) ~= "string" then
		return ""
	end
	local trimmed = string.gsub(text, "^%s+", "")
	trimmed = string.gsub(trimmed, "%s+$", "")
	if #trimmed > MAX_MESSAGE_LENGTH then
		trimmed = string.sub(trimmed, 1, MAX_MESSAGE_LENGTH)
	end
	return trimmed
end

local function getPlayerByUserId(userId)
	for _, player in ipairs(Players:GetPlayers()) do
		if player.UserId == userId then
			return player
		end
	end
	return nil
end

local function getVoiceEligibility(player)
	if STUDIO_BYPASS_RESTRICTIONS then
		return true
	end
	local ok, enabled = pcall(function()
		return VoiceChatService:IsVoiceEnabledForUserIdAsync(player.UserId)
	end)
	if not ok then
		return false
	end
	return enabled == true
end

local function getCommsCapabilities(player)
	if STUDIO_BYPASS_RESTRICTIONS then
		return {
			canUseVoiceCalls = true,
			canUseMessaging = true,
			gateReason = nil,
		}
	end

	local canVoice = getVoiceEligibility(player)
	if not canVoice then
		return {
			canUseVoiceCalls = false,
			canUseMessaging = false,
			gateReason = "Feature locked by Roblox voice/age policy",
		}
	end

	return {
		canUseVoiceCalls = true,
		canUseMessaging = true,
		gateReason = nil,
	}
end

local function hasBlocked(fromPlayer, targetUserId)
	local state = getState(fromPlayer)
	return state.blockedUserIds[targetUserId] == true
end

-- Forward declaration — defined fully after buildSnapshot
local fireUpdated

local function pruneThread(thread)
	if not thread then
		return
	end
	local cutoff = os.time() - MESSAGE_RETENTION_SECONDS
	for i = #thread, 1, -1 do
		local entry = thread[i]
		if typeof(entry) ~= "table" or (tonumber(entry.sentAt) or 0) < cutoff then
			table.remove(thread, i)
		end
	end
	while #thread > MAX_THREAD_MESSAGES do
		table.remove(thread, 1)
	end
end

local function pruneStateConversations(state)
	for otherUserId, thread in pairs(state.conversations) do
		pruneThread(thread)
		if #thread == 0 then
			state.conversations[otherUserId] = nil
			state.unreadByUserId[otherUserId] = nil
			if state.activeConversationUserId == otherUserId then
				state.activeConversationUserId = nil
			end
		end
	end
end

local function refreshVerificationOwnership(player)
	local state = playerState[player]
	if not state then
		return false
	end

	local vicePremium = player:GetAttribute("VicePremium") == true

	if VERIFICATION_GAMEPASS_ID <= 0 then
		state.isVerified = vicePremium
		return state.isVerified
	end

	local ok, ownsPass = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, VERIFICATION_GAMEPASS_ID)
	end)
	if not ok then
		warn("[PhoneService] Verification ownership check failed for", player.Name)
		state.isVerified = (state.isVerified == true) or vicePremium
		return state.isVerified
	end

	state.isVerified = (ownsPass == true) or vicePremium
	return state.isVerified
end

-- ──────────────────────────────────────────────────────────
-- DataStore persistence helpers
-- ──────────────────────────────────────────────────────────

local function getStoreKey(player)
	return "player_" .. tostring(player.UserId)
end

local function serializePlayerData(state)
	pruneStateConversations(state)

	local blockedList = {}
	for userId in pairs(state.blockedUserIds) do
		blockedList[#blockedList + 1] = userId
	end

	local convList = {}
	for otherUserId, thread in pairs(state.conversations) do
		convList[#convList + 1] = {
			otherUserId = otherUserId,
			messages = thread,
		}
	end

	return {
		settings = {
			blockIncomingCalls = state.blockIncomingCalls == true,
			blockIncomingMessages = state.blockIncomingMessages == true,
		},
		blockedUserIds = blockedList,
		conversations = convList,
	}
end

local function deserializePlayerData(data, state)
	if typeof(data) ~= "table" then
		return
	end

	if typeof(data.settings) == "table" then
		state.blockIncomingCalls = data.settings.blockIncomingCalls == true
		state.blockIncomingMessages = data.settings.blockIncomingMessages == true
	end

	if typeof(data.blockedUserIds) == "table" then
		for _, userId in ipairs(data.blockedUserIds) do
			if typeof(userId) == "number" then
				state.blockedUserIds[userId] = true
			end
		end
	end

	if typeof(data.conversations) == "table" then
		for _, conv in ipairs(data.conversations) do
			if typeof(conv) == "table"
				and typeof(conv.otherUserId) == "number"
				and typeof(conv.messages) == "table"
			then
				local thread = {}
				for _, msg in ipairs(conv.messages) do
					if typeof(msg) == "table"
						and typeof(msg.text) == "string"
						and typeof(msg.fromUserId) == "number"
						and typeof(msg.sentAt) == "number"
					then
						thread[#thread + 1] = {
							fromUserId = msg.fromUserId,
							text = msg.text,
							sentAt = msg.sentAt,
						}
					end
				end
				if #thread > 0 then
					state.conversations[conv.otherUserId] = thread
				end
			end
		end
	end

	pruneStateConversations(state)
end

local function savePlayerData(player)
	if not phoneStore then
		return
	end
	local state = playerState[player]
	if not state then
		return
	end
	local key = getStoreKey(player)
	local data = serializePlayerData(state)
	local ok, err = pcall(function()
		phoneStore:SetAsync(key, data)
	end)
	if not ok then
		warn("[PhoneService] Save failed for", player.Name, ":", err)
	end
end

local function loadPlayerData(player)
	if not phoneStore then
		return
	end
	local key = getStoreKey(player)
	local ok, data = pcall(function()
		return phoneStore:GetAsync(key)
	end)
	if not ok then
		warn("[PhoneService] Load failed for", player.Name, ":", data)
		return
	end
	local state = playerState[player]
	if state then
		deserializePlayerData(data, state)
		fireUpdated(player)
	end
end

local function scheduleSave(player)
	if not phoneStore then
		return
	end
	if pendingSaves[player] then
		return
	end
	pendingSaves[player] = true
	task.delay(SAVE_DEBOUNCE_SECONDS, function()
		pendingSaves[player] = nil
		if playerState[player] then
			savePlayerData(player)
		end
	end)
end

-- ──────────────────────────────────────────────────────────

local function appendMessage(state, otherUserId, fromUserId, text)
	local thread = state.conversations[otherUserId]
	if not thread then
		thread = {}
		state.conversations[otherUserId] = thread
	end
	thread[#thread + 1] = {
		fromUserId = fromUserId,
		text = text,
		sentAt = os.time(),
	}
	pruneThread(thread)
end

local function buildConversationSnapshot(player)
	local state = getState(player)
	pruneStateConversations(state)
	local summaries = {}

	for otherUserId, thread in pairs(state.conversations) do
		local otherPlayer = getPlayerByUserId(otherUserId)
		local otherName = otherPlayer and otherPlayer.Name or ("User " .. tostring(otherUserId))
		local otherDisplayName = otherPlayer and otherPlayer.DisplayName or otherName
		local last = thread[#thread]
		summaries[#summaries + 1] = {
			otherUserId = otherUserId,
			otherName = otherName,
			otherDisplayName = otherDisplayName,
			unread = state.unreadByUserId[otherUserId] or 0,
			lastText = last and last.text or "",
			lastSentAt = last and last.sentAt or 0,
			messages = thread,
		}
	end

	table.sort(summaries, function(a, b)
		return (a.lastSentAt or 0) > (b.lastSentAt or 0)
	end)

	return summaries
end

local function buildCallHistorySnapshot(player)
	local state = getState(player)
	local out = table.create(#state.callHistory)
	for _, entry in ipairs(state.callHistory) do
		local otherUserId = entry.otherUserId
		local otherPlayer = typeof(otherUserId) == "number" and getPlayerByUserId(otherUserId) or nil
		local otherName = otherPlayer and otherPlayer.Name or ("User " .. tostring(otherUserId or ""))
		local otherDisplayName = otherPlayer and otherPlayer.DisplayName or otherName
		table.insert(out, {
			otherUserId = otherUserId,
			otherName = otherName,
			otherDisplayName = otherDisplayName,
			direction = entry.direction,
			status = entry.status,
			sentAt = entry.sentAt,
			order = entry.order,
		})
	end
	return out
end

local function buildContactsSnapshot(player)
	local myState = getState(player)
	local contacts = {}

	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player then
			local otherState = getState(other)
			contacts[#contacts + 1] = {
				userId = other.UserId,
				name = other.Name,
				displayName = other.DisplayName,
				isBlockedByMe = myState.blockedUserIds[other.UserId] == true,
				hasBlockedMe = otherState.blockedUserIds[player.UserId] == true,
			}
		end
	end

	table.sort(contacts, function(a, b)
		return string.lower(a.displayName) < string.lower(b.displayName)
	end)

	return contacts
end

local function buildSnapshot(player)
	local state = getState(player)
	local moneySnapshot = MoneyService.GetSnapshot(player)
	local activeJobId = JobService.GetJobId(player)
	local activeJobLevel = JobService.GetJobLevel(player, activeJobId)
	local activeJobConfig = JobConfig.Jobs[activeJobId]
	local caps = getCommsCapabilities(player)

	return {
		isOpen = state.isOpen,
		activeApp = state.activeApp,
		clockText = getClockText(),
		walletMoney = moneySnapshot.walletMoney or 0,
		bankMoney = moneySnapshot.bankMoney or 0,
		activeJobId = activeJobId,
		activeJobName = activeJobConfig and activeJobConfig.displayName or activeJobId,
		activeJobLevel = activeJobLevel,
		activeJobSummary = JobConfig.getProgressSummary(activeJobId, activeJobLevel),
		apps = buildAppsSnapshot(state.activeApp),
		capabilities = caps,
		contacts = buildContactsSnapshot(player),
		settings = {
			blockCalls = state.blockIncomingCalls == true,
			blockMessages = state.blockIncomingMessages == true,
			isVerified = state.isVerified == true,
			verificationGamePassId = VERIFICATION_GAMEPASS_ID,
			canToggleVerification = false,
		},
		activeConversationUserId = state.activeConversationUserId,
		conversations = buildConversationSnapshot(player),
		callHistory = buildCallHistorySnapshot(player),
		call = {
			status = state.call.status,
			withUserId = state.call.withUserId,
			direction = state.call.direction,
			startedAt = state.call.startedAt,
			elapsedSeconds = state.call.startedAt > 0 and math.max(0, os.time() - state.call.startedAt) or 0,
		},
	}
end

fireUpdated = function(player)
	if not remotes.updated then
		return
	end
	remotes.updated:FireClient(player, buildSnapshot(player))
end

local function fireUpdatedForAllPlayers(exceptPlayer)
	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		if otherPlayer ~= exceptPlayer then
			fireUpdated(otherPlayer)
		end
	end
end

local function sendNotice(player, message)
	if remotes.notice then
		remotes.notice:FireClient(player, message)
	end
end

local function setActiveApp(player, appId)
	local state = getState(player)
	if not APP_LOOKUP[appId] then
		sendNotice(player, "That app is not available yet")
		return false
	end
	-- Push current app onto history stack before switching
	if state.activeApp ~= appId then
		state.appHistory = state.appHistory or {}
		table.insert(state.appHistory, state.activeApp)
		if #state.appHistory > 20 then
			table.remove(state.appHistory, 1)
		end
	end
	state.activeApp = appId
	state.isOpen = true
	fireUpdated(player)
	return true
end

local function clearCallState(player)
	if not player then
		return
	end
	local state = getState(player)
	state.call = newCallState()
end

local function endCallPair(playerA, playerB, noticeA, noticeB)
	clearCallState(playerA)
	if playerB then
		clearCallState(playerB)
	end
	if noticeA then
		sendNotice(playerA, noticeA)
	end
	if playerB and noticeB then
		sendNotice(playerB, noticeB)
	end
	fireUpdated(playerA)
	if playerB then
		fireUpdated(playerB)
	end
end

local function canStartCallBetween(caller, callee)
	local callerCaps = getCommsCapabilities(caller)
	if not callerCaps.canUseVoiceCalls then
		return false, callerCaps.gateReason or "Voice call unavailable"
	end
	local calleeCaps = getCommsCapabilities(callee)
	if not calleeCaps.canUseVoiceCalls then
		return false, "That player cannot use voice calls"
	end
	local calleeState = getState(callee)
	if calleeState.blockIncomingCalls == true then
		return false, "That player is blocking incoming calls"
	end
	if hasBlocked(caller, callee.UserId) then
		return false, "You blocked this player"
	end
	if hasBlocked(callee, caller.UserId) then
		return false, "You are blocked by this player"
	end
	return true, nil
end

local function pushBoth(playerA, playerB)
	fireUpdated(playerA)
	if playerB then
		fireUpdated(playerB)
	end
end

local function handleStartCall(player, targetUserId)
	print(string.format("[CallSrv] StartCall from %s targetUserId=%s", player.Name, tostring(targetUserId)))
	if typeof(targetUserId) ~= "number" then
		print("[CallSrv] StartCall rejected: targetUserId not a number")
		sendNotice(player, "Invalid call target")
		return
	end
	local target = getPlayerByUserId(targetUserId)
	if not target then
		print("[CallSrv] StartCall rejected: target offline")
		sendNotice(player, "Player is offline")
		return
	end
	if target == player then
		print("[CallSrv] StartCall rejected: calling self")
		sendNotice(player, "You cannot call yourself")
		return
	end

	local callerState = getState(player)
	local calleeState = getState(target)
	if callerState.call.status ~= "idle" then
		print(string.format("[CallSrv] StartCall rejected: caller %s already in call (%s)", player.Name, callerState.call.status))
		sendNotice(player, "You are already in a call")
		return
	end
	if calleeState.call.status ~= "idle" then
		print(string.format("[CallSrv] StartCall rejected: callee %s already in call (%s)", target.Name, calleeState.call.status))
		sendNotice(player, "That player is busy")
		return
	end

	local allowed, reason = canStartCallBetween(player, target)
	if not allowed then
		print(string.format("[CallSrv] StartCall blocked by canStartCallBetween: %s", tostring(reason)))
		sendNotice(player, reason or "Call unavailable")
		return
	end
	print(string.format("[CallSrv] StartCall proceeding: %s -> %s", player.Name, target.Name))

	local now = os.time()
	callerState.call.status = "dialing"
	callerState.call.withUserId = target.UserId
	callerState.call.startedAt = now
	callerState.call.direction = "outgoing"
	callerState.activeApp = "phone"
	callerState.isOpen = true
	appendCallHistory(callerState, target.UserId, "outgoing", "started")

	calleeState.call.status = "ringing"
	calleeState.call.withUserId = player.UserId
	calleeState.call.startedAt = now
	calleeState.call.direction = "incoming"
	appendCallHistory(calleeState, player.UserId, "incoming", "started")

	sendNotice(player, "Calling " .. target.DisplayName)
	sendNotice(target, player.DisplayName .. " is calling you")
	pushBoth(player, target)
end

local function handleAcceptCall(player)
	local state = getState(player)
	print(string.format("[CallSrv] AcceptCall from %s — call.status=%s withUserId=%s",
		player.Name, tostring(state.call.status), tostring(state.call.withUserId)))
	if state.call.status ~= "ringing" or not state.call.withUserId then
		print(string.format("[CallSrv] AcceptCall rejected: status='%s' withUserId=%s",
			tostring(state.call.status), tostring(state.call.withUserId)))
		return
	end
	local other = getPlayerByUserId(state.call.withUserId)
	if not other then
		print("[CallSrv] AcceptCall rejected: caller went offline")
		endCallPair(player, nil, "Caller went offline", nil)
		return
	end
	local otherState = getState(other)
	if otherState.call.withUserId ~= player.UserId then
		print(string.format("[CallSrv] AcceptCall rejected: caller's withUserId=%s doesn't match accepter=%s",
			tostring(otherState.call.withUserId), tostring(player.UserId)))
		endCallPair(player, other, "Call ended", "Call ended")
		return
	end

	local now = os.time()
	state.call.status = "connected"
	state.call.startedAt = now
	state.activeApp = "phone"
	state.isOpen = true
	otherState.call.status = "connected"
	otherState.call.startedAt = now
	otherState.activeApp = "phone"
	otherState.isOpen = true
	print(string.format("[CallSrv] Call CONNECTED between %s and %s at t=%d", player.Name, other.Name, now))

	sendNotice(player, "Call connected")
	sendNotice(other, "Call connected")
	pushBoth(player, other)
end

local function handleDeclineCall(player)
	local state = getState(player)
	local other = state.call.withUserId and getPlayerByUserId(state.call.withUserId) or nil
	if state.call.status == "idle" then
		return
	end
	if state.call.direction == "incoming" then
		endCallPair(player, other, "Call declined", "Call declined")
		return
	end
	endCallPair(player, other, "Call ended", "Call ended")
end

local function handleToggleBlock(player, targetUserId)
	if typeof(targetUserId) ~= "number" then
		sendNotice(player, "Invalid block target")
		return
	end
	if targetUserId == player.UserId then
		sendNotice(player, "You cannot block yourself")
		return
	end

	local state = getState(player)
	if state.blockedUserIds[targetUserId] then
		state.blockedUserIds[targetUserId] = nil
		sendNotice(player, "Player unblocked")
	else
		state.blockedUserIds[targetUserId] = true
		sendNotice(player, "Player blocked")
		if state.call.withUserId == targetUserId then
			local other = getPlayerByUserId(targetUserId)
			endCallPair(player, other, "Call ended", "Call ended")
			scheduleSave(player)
			return
		end
	end
	scheduleSave(player)
	fireUpdated(player)

	local targetPlayer = getPlayerByUserId(targetUserId)
	if targetPlayer then
		fireUpdated(targetPlayer)
	end
end

local function handleSendMessage(player, targetUserId, text)
	local state = getState(player)
	local target = typeof(targetUserId) == "number" and getPlayerByUserId(targetUserId) or nil
	if not target then
		sendNotice(player, "Player is offline")
		return
	end
	if target == player then
		sendNotice(player, "You cannot message yourself")
		return
	end
	local targetState = getState(target)

	local caps = getCommsCapabilities(player)
	if not caps.canUseMessaging then
		sendNotice(player, caps.gateReason or "Messaging unavailable")
		return
	end

	local targetCaps = getCommsCapabilities(target)
	if not targetCaps.canUseMessaging then
		sendNotice(player, "That player cannot receive messages")
		return
	end

	if targetState.blockIncomingMessages == true then
		sendNotice(player, "That player is blocking incoming messages")
		return
	end

	if hasBlocked(player, target.UserId) then
		sendNotice(player, "You blocked this player")
		return
	end
	if hasBlocked(target, player.UserId) then
		sendNotice(player, "You are blocked by this player")
		return
	end

	local cleanText = sanitizeText(text)
	if cleanText == "" then
		return
	end

	local okFilter, filterResult = pcall(function()
		return TextService:FilterStringAsync(cleanText, player.UserId)
	end)
	if not okFilter or not filterResult then
		sendNotice(player, "Message could not be sent")
		return
	end

	local senderText = cleanText
	local receiverText = cleanText
	local okSenderText, senderFiltered = pcall(function()
		return filterResult:GetChatForUserAsync(player.UserId)
	end)
	-- Only accept filtered result if it's a non-empty string; an empty result
	-- (common in Studio local-test mode) would silently store a blank message.
	if okSenderText and typeof(senderFiltered) == "string" and senderFiltered ~= "" then
		senderText = senderFiltered
	end
	local okReceiverText, receiverFiltered = pcall(function()
		return filterResult:GetChatForUserAsync(target.UserId)
	end)
	if okReceiverText and typeof(receiverFiltered) == "string" and receiverFiltered ~= "" then
		receiverText = receiverFiltered
	end

	appendMessage(state, target.UserId, player.UserId, senderText)
	state.activeConversationUserId = target.UserId
	state.unreadByUserId[target.UserId] = 0

	appendMessage(targetState, player.UserId, player.UserId, receiverText)
	if targetState.activeConversationUserId ~= player.UserId then
		targetState.unreadByUserId[player.UserId] = (targetState.unreadByUserId[player.UserId] or 0) + 1
	end

	sendNotice(target, "New message from " .. player.DisplayName)
	pushBoth(player, target)
	scheduleSave(player)
	scheduleSave(target)
end

local function handleAction(player, payload)
	if typeof(payload) ~= "table" then
		return
	end

	local action = payload.action
	local state = getState(player)

	if action == "ToggleOpen" then
		state.isOpen = not state.isOpen
		if state.isOpen and not APP_LOOKUP[state.activeApp] then
			state.activeApp = "home"
		end
		fireUpdated(player)
		return
	end

	if action == "SetOpen" then
		state.isOpen = payload.isOpen == true
		if state.isOpen and not APP_LOOKUP[state.activeApp] then
			state.activeApp = "home"
		end
		fireUpdated(player)
		return
	end

	if action == "ClosePhone" then
		state.isOpen = false
		fireUpdated(player)
		return
	end

	if action == "ReturnHome" then
		state.isOpen = true
		state.activeApp = "home"
		state.appHistory = {}
		fireUpdated(player)
		return
	end

	if action == "GoBack" then
		state.appHistory = state.appHistory or {}
		local previous = nil
		while #state.appHistory > 0 do
			local candidate = table.remove(state.appHistory)
			if candidate ~= state.activeApp then
				previous = candidate
				break
			end
		end
		state.activeApp = previous or "home"
		state.isOpen = true
		fireUpdated(player)
		return
	end

	if action == "OpenApp" then
		local appId = typeof(payload.appId) == "string" and string.lower(payload.appId) or ""
		if appId ~= "" then
			setActiveApp(player, appId)
		end
		return
	end

	if action == "StartCall" then
		handleStartCall(player, payload.targetUserId)
		return
	end

	if action == "AcceptCall" then
		print(string.format("[CallSrv] Action AcceptCall received from %s", player.Name))
		handleAcceptCall(player)
		return
	end

	if action == "DeclineCall" or action == "EndCall" or action == "CancelCall" then
		handleDeclineCall(player)
		return
	end

	if action == "ToggleBlockUser" then
		handleToggleBlock(player, payload.targetUserId)
		return
	end

	if action == "ToggleBlockCalls" or action == "SetBlockCalls" then
		local desired = action == "ToggleBlockCalls"
			and not state.blockIncomingCalls
			or payload.enabled == true
		state.blockIncomingCalls = desired
		scheduleSave(player)
		fireUpdated(player)
		return
	end

	if action == "ToggleBlockMessages" or action == "SetBlockMessages" then
		local desired = action == "ToggleBlockMessages"
			and not state.blockIncomingMessages
			or payload.enabled == true
		state.blockIncomingMessages = desired
		scheduleSave(player)
		fireUpdated(player)
		return
	end

	if action == "RequestVerificationRefresh" then
		refreshVerificationOwnership(player)
		fireUpdated(player)
		return
	end

	if action == "SendMessage" then
		handleSendMessage(player, payload.targetUserId, payload.text)
		return
	end

	if action == "OpenConversation" then
		if typeof(payload.targetUserId) == "number" then
			local targetUserId = payload.targetUserId
			local targetPlayer = targetUserId ~= 0 and getPlayerByUserId(targetUserId) or nil
			if targetPlayer then
				state.activeConversationUserId = targetUserId
				state.unreadByUserId[targetUserId] = 0
				fireUpdated(player)
			else
				print(string.format("[CallSrv] Ignored OpenConversation from %s due to invalid targetUserId=%s", player.Name, tostring(targetUserId)))
			end
		end
		return
	end

	if action == "ClearConversation" then
		state.activeConversationUserId = nil
		fireUpdated(player)
		return
	end

	if action == "RequestSync" then
		fireUpdated(player)
		return
	end
end

local function ensureRemote(folder, className, remoteName)
	local remote = folder:FindFirstChild(remoteName)
	if remote and not remote:IsA(className) then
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

local function hookPlayer(player)
	getState(player)
	refreshVerificationOwnership(player)
	player.CharacterRemoving:Connect(function()
		local state = playerState[player]
		if state then
			state.isOpen = false
		end
	end)
	player.CharacterAdded:Connect(function()
		fireUpdated(player)
	end)
	fireUpdated(player)
	fireUpdatedForAllPlayers(player)
	-- Load persisted data asynchronously so it doesn't stall the join
	task.spawn(loadPlayerData, player)
end

function PhoneService.GetSnapshot(player)
	return buildSnapshot(player)
end

function PhoneService.OpenApp(player, appId)
	if typeof(appId) ~= "string" then
		return false
	end
	return setActiveApp(player, string.lower(appId))
end

function PhoneService.SetOpen(player, isOpen)
	local state = getState(player)
	state.isOpen = isOpen == true
	fireUpdated(player)
end

function PhoneService.Init()
	phoneStore = DataStoreAdapter.GetDataStore(PHONE_STORE_NAME)

	local folder = ReplicatedStorage:FindFirstChild(PhoneRemotes.FolderName)
	if folder and not folder:IsA("Folder") then
		folder:Destroy()
		folder = nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = PhoneRemotes.FolderName
		folder.Parent = ReplicatedStorage
	end

	local getSnapshotRemote = ensureRemote(folder, "RemoteFunction", PhoneRemotes.GetSnapshot)
	local actionRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Action)
	local updatedRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Updated)
	local noticeRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Notice)
	local diagnosticsRemote = ensureRemote(folder, "RemoteEvent", PhoneRemotes.Diagnostics)

	remotes.getSnapshot = getSnapshotRemote
	remotes.action = actionRemote
	remotes.updated = updatedRemote
	remotes.notice = noticeRemote
	remotes.diagnostics = diagnosticsRemote

	getSnapshotRemote.OnServerInvoke = function(player)
		return buildSnapshot(player)
	end

	actionRemote.OnServerEvent:Connect(handleAction)
	diagnosticsRemote.OnServerEvent:Connect(handleDiagnostics)

	Players.PlayerAdded:Connect(function(player)
		hookPlayer(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		local state = playerState[player]
		if state and state.call and state.call.withUserId then
			local other = getPlayerByUserId(state.call.withUserId)
			if other then
				endCallPair(other, nil, "Call ended: other player left", nil)
			end
		end
		-- Flush any pending debounce and do a final save before cleanup
		pendingSaves[player] = nil
		savePlayerData(player)
		local diag = diagnosticsSummary(player)
		if diag ~= "no client breadcrumbs" then
			warn(string.format("[PhoneDiag] %s (%d) leaving. Last breadcrumbs: %s", player.Name, player.UserId, diag))
		end
		playerState[player] = nil
		clientDiagnostics[player] = nil
		fireUpdatedForAllPlayers(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end

	task.spawn(function()
		local lastPeriodicSave = os.time()
		while true do
			task.wait(REFRESH_SECONDS)
			local now = os.time()
			local nowClock = os.clock()
			for _, player in ipairs(Players:GetPlayers()) do
				local state = playerState[player]
				local diag = clientDiagnostics[player]
				if diag then
					local elapsed = nowClock - (diag.lastHeartbeatAt or nowClock)
					if elapsed >= DIAG_HEARTBEAT_TIMEOUT_SECONDS and not diag.warnedStalled then
						diag.warnedStalled = true
						warn(string.format(
							"[PhoneDiag] Possible client stall for %s (%d): no heartbeat for %.1fs. Breadcrumbs: %s",
							player.Name,
							player.UserId,
							elapsed,
							diagnosticsSummary(player)
						))
					end
				end
				if state then
					pruneStateConversations(state)
				end
				if state and state.call and state.call.status == "ringing" then
					local caller = state.call.withUserId and getPlayerByUserId(state.call.withUserId) or nil
					if (now - (state.call.startedAt or now)) >= RING_TIMEOUT_SECONDS then
						endCallPair(player, caller, "Missed call", "No answer")
					elseif not caller then
						endCallPair(player, nil, "Caller went offline", nil)
					end
				elseif state and state.call and state.call.status == "dialing" then
					local callee = state.call.withUserId and getPlayerByUserId(state.call.withUserId) or nil
					if (now - (state.call.startedAt or now)) >= RING_TIMEOUT_SECONDS then
						endCallPair(player, callee, "No answer", "Missed call")
					elseif not callee then
						endCallPair(player, nil, "Player went offline", nil)
					end
				end
				-- Only push a periodic update when a call is active (to keep elapsed time current).
				-- All other changes are pushed immediately via event-driven fireUpdated calls.
				if state and state.isOpen and state.call and state.call.status ~= "idle" then
					fireUpdated(player)
				end
			end
			-- Periodic save for any player without a pending debounce save
			if (now - lastPeriodicSave) >= PERIODIC_SAVE_SECONDS then
				lastPeriodicSave = now
				for _, player in ipairs(Players:GetPlayers()) do
					if not pendingSaves[player] and playerState[player] then
						task.spawn(savePlayerData, player)
					end
				end
			end
		end
	end)
end

return PhoneService
