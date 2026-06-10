-- ──────────────────────────────────────────────────────────────────────────────
-- PhonePanels client
--
-- Renders all phone panel content and wires all phone-related buttons.
-- Subscribes to PhoneRemotes.Updated independently of Cellphone.client.luau.
--
-- Owns:
--   • Contacts list, Messages list, Call-history list
--   • Messenger thread (message bubbles) + send input
--   • Incoming-call / new-message notification popups
--   • Settings panel toggles (block calls, block messages, verification)
--   • Call state UI (dialing, ringing, connected)
--   • Filter buttons (All / Latest)
--   • Back / Home / Close buttons inside the phone model
--   • All CollectionService-tagged phone button wiring
--   • Console on-screen keyboard (ten-foot / gamepad platforms)
-- ──────────────────────────────────────────────────────────────────────────────

local Players            = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local CollectionService  = game:GetService("CollectionService")
local GuiService         = game:GetService("GuiService")
local RunService         = game:GetService("RunService")

local PhoneRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneRemotes"))
local GamePassConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GamePassConfig"))
local SoundManager = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundManager"))

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(PhoneRemotes.FolderName, 10)
if not remoteFolder then
	warn("[PhonePanels] Remote folder not found — is PhoneService running?")
	return
end

local actionRemote      = remoteFolder:WaitForChild(PhoneRemotes.Action)
local getSnapshotRemote = remoteFolder:WaitForChild(PhoneRemotes.GetSnapshot)
local updatedRemote     = remoteFolder:WaitForChild(PhoneRemotes.Updated)

-- ── CollectionService tags used by this script ────────────────────────────────
local TAG_CONTACTS_BUTTON       = "ContactsButton"
local TAG_PROFILE_GUI           = "ProfileGUI"
local TAG_MESSENGER_BUTTON      = "MessengerButton"
local TAG_MESSAGES_GUI          = "MessagesGUI"
local TAG_MESSENGER_GUI         = "MessengerGUI"
local TAG_SETTINGS_BUTTON       = "SettingsButton"
local TAG_SETTINGS_GUI          = "SettingsGUI"
local TAG_MARKET_HOME_BUTTON    = "MarketHome"
local TAG_REALTY_MARKET_BUTTON  = "RealtyMarket"
local TAG_REALTY_GUI            = "RealtyGUI"
local TAG_MAP_GUI_BUTTON        = "MapGUIButton"
local TAG_INOUTCALLS_BUTTON     = "InOutCallsButton"
local TAG_GOTO_MESSENGER_BUTTON = "GoToMessenger"
local TAG_PHONE_BACK_BUTTON     = "PhoneBackButton"
local TAG_PHONE_HOME_BUTTON     = "PhoneHomeButton"
local TAG_CLOSE_PHONE_BUTTON    = "ClosePhoneButton"
local TAG_CLOSE_PHONE_GUI       = "ClosePhoneGUI"
local TAG_STORE_BUTTON          = "StoreButton"
local TAG_STORE_GUI             = "StoreGUI"

local APP_BUTTON_MAP = {
	Contacts  = "profile",
	Messenger = "messenger",
	Map       = "map",
	Phone     = "phone",
	Settings  = "settings",
}

-- ── State ─────────────────────────────────────────────────────────────────────
local currentSnapshot                 = nil
local phoneGui                        = nil
local phoneModelFrame                 = nil
local selectedContactUserId           = nil
local selectedContactDisplayName      = nil
local lastOpenConversationRequestUserId = nil
local callsSubviewMode                = "makecall"
local blockDialogOpen                 = false
local marketRealtyOpen                = false
local passesStoreOpen                 = false
local pendingSettings                 = { blockCalls = nil, blockMessages = nil }
local contactsDirty                   = true
local contactsFilter                  = "all"
local messagesDirty                   = true
local messagesFilter                  = "all"
local inOutCallsDirty                 = true
local inOutCallsFilter                = "all"
local lastUnreadTotal                 = 0
local lastIncomingMessageSignature    = ""
local messageNotificationToken        = 0
local isConsole                       = GuiService:IsTenFootInterface()
local taggedButtonConnections         = setmetatable({}, { __mode = "k" })
local taggedButtonCallbacks           = setmetatable({}, { __mode = "k" })
local textBoxSendConns                = setmetatable({}, { __mode = "k" })
local textBoxFocusConns               = setmetatable({}, { __mode = "k" })
local contactsScrollFrame             = nil
local contactsTemplate                = nil
local messagesScrollFrame             = nil
local messagesTemplate                = nil
local inOutCallsScrollFrame           = nil
local inOutCallsTemplate              = nil
local PHONEPANELS_VERBOSE_LOGS        = false
local clockLabelCache                 = {}
local lastClockText                   = nil
local lastMessagesSnapshotKey         = nil
local profilePanel                    = nil

-- forward declarations
local buildContactsList
local buildMessagesList
local buildInOutCallsList
local applyPhoneCommunicationState
local openMessengerForTarget
local applyClockColorForApp

-- ── Utility helpers ───────────────────────────────────────────────────────────
local function fireAction(action, extra)
	local payload = extra or {}
	payload.action = action
	actionRemote:FireServer(payload)
end

local function playAction(actionPath)
	SoundManager.play(actionPath)
end

local function normalizeApp(appId)
	return string.lower(tostring(appId or "home"))
end

local function openApp(appId, options)
	local opts = typeof(options) == "table" and options or {}
	if not opts.preserveRealty then
		marketRealtyOpen = false
	end
	if not opts.preserveStore then
		passesStoreOpen = false
	end
	playAction("ui.buttonPressPhone")
	applyClockColorForApp(appId, nil)
	fireAction("OpenApp", { appId = normalizeApp(appId) })
end

local function goPhoneHome()
	marketRealtyOpen = false
	passesStoreOpen = false
	playAction("phone.navigate")
	applyClockColorForApp("home", nil)
	fireAction("ReturnHome")
end

local function goPhoneBack()
	marketRealtyOpen = false
	passesStoreOpen = false
	playAction("phone.navigate")
	fireAction("GoBack")
end

local function findFirstDescendantByName(root, childName)
	if not root then return nil end
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == childName then return descendant end
	end
	return nil
end

local function setGuiVisible(instance, visible)
	if not instance then return end
	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
	elseif instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function getStorePanel()
	for _, t in ipairs(CollectionService:GetTagged(TAG_STORE_GUI)) do
		if t:IsDescendantOf(playerGui) then return t end
	end
	return nil
end

-- Build the in-phone pass store from GamePassConfig. Catalog comes from the
-- shared config; ownership comes from the GP_<Key> attribute GamePassService
-- replicates to the player.
local function renderStore()
	local panel = getStorePanel()
	if not panel then return end
	local list = panel:FindFirstChild("List", true)
	if not list then return end
	local template = list:FindFirstChild("PassTemplate")
	if not template then return end
	template.Visible = false

	for _, child in ipairs(list:GetChildren()) do
		if child ~= template and child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local prefix = GamePassConfig.AttributePrefix or "GP_"
	local ordered = {}
	for passKey, entry in pairs(GamePassConfig.Passes) do
		if entry.enabled ~= false then
			table.insert(ordered, { key = passKey, entry = entry })
		end
	end
	table.sort(ordered, function(a, b)
		local pa = tonumber(a.entry.priceHint) or math.huge
		local pb = tonumber(b.entry.priceHint) or math.huge
		if pa ~= pb then return pa < pb end
		return tostring(a.entry.displayName) < tostring(b.entry.displayName)
	end)

	for index, item in ipairs(ordered) do
		local passKey, entry = item.key, item.entry
		local row = template:Clone()
		row.Name = "Pass_" .. passKey
		row.LayoutOrder = index
		row.Visible = true

		local nameLabel  = row:FindFirstChild("Name", true)
		local priceLabel = row:FindFirstChild("Price", true)
		local buyButton  = row:FindFirstChild("Buy", true)
		local ownedLabel = row:FindFirstChild("Owned", true)

		if nameLabel and nameLabel:IsA("TextLabel") then
			nameLabel.Text = entry.displayName or passKey
		end
		if priceLabel and priceLabel:IsA("TextLabel") then
			priceLabel.Text = entry.priceHint and (tostring(entry.priceHint) .. " R$") or ""
		end

		local owned = localPlayer:GetAttribute(prefix .. passKey) == true
		if ownedLabel and ownedLabel:IsA("GuiObject") then ownedLabel.Visible = owned end
		if buyButton and buyButton:IsA("GuiButton") then
			buyButton.Visible = not owned
			if not owned then
				local passId = entry.id
				buyButton.MouseButton1Click:Connect(function()
					if not passId or passId <= 0 then
						warn("[PhonePanels] Pass '" .. passKey .. "' has no gamepass id set in GamePassConfig")
						return
					end
					playAction("ui.buttonPress")
					MarketplaceService:PromptGamePassPurchase(localPlayer, passId)
				end)
			end
		end

		row.Parent = list
	end
end

local function setTaggedGuiVisible(tagName, visible)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(playerGui) then
			setGuiVisible(tagged, visible)
		end
	end
end

local function setPhoneNavButtonsVisible(visible)
	setTaggedGuiVisible(TAG_PHONE_BACK_BUTTON, visible)
	setTaggedGuiVisible(TAG_PHONE_HOME_BUTTON, visible)
	if not (phoneGui and phoneGui:IsA("ScreenGui")) then
		return
	end
	for _, desc in ipairs(phoneGui:GetDescendants()) do
		if (desc.Name == "BackButton" or desc.Name == "GoBack" or desc.Name == "HomeButton" or desc.Name == "GoHome")
			and desc:IsA("GuiObject")
		then
			desc.Visible = visible
		end
	end
end

local function isClockTextGui(instance)
	return instance
		and (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox"))
end

local function rebuildClockLabelCache()
	clockLabelCache = {}
	if not phoneModelFrame then return end
	for _, desc in ipairs(phoneModelFrame:GetDescendants()) do
		if desc.Name == "Time" and isClockTextGui(desc) then
			table.insert(clockLabelCache, desc)
		end
	end
end

local CLOCK_TEXT_LIGHT = Color3.fromRGB(255, 255, 255)
local CLOCK_TEXT_DARK  = Color3.fromRGB(0, 0, 0)
local currentClockTextColor = CLOCK_TEXT_LIGHT

applyClockColorForApp = function(appId, snap)
	if phoneModelFrame then
		local function isVisiblePanel(panelName)
			local panel = phoneModelFrame:FindFirstChild(panelName)
			return panel and panel:IsA("GuiObject") and panel.Visible or false
		end

		if isVisiblePanel("Realty") or isVisiblePanel("Store") or isVisiblePanel("Settings") or isVisiblePanel("Profile")
			or isVisiblePanel("Messages") or isVisiblePanel("Calls") or isVisiblePanel("BlockUser")
		then
			currentClockTextColor = CLOCK_TEXT_DARK
		elseif isVisiblePanel("Home") or isVisiblePanel("Map") or isVisiblePanel("MiniMap")
			or isVisiblePanel("StartCall") or isVisiblePanel("Calling") or isVisiblePanel("Messenger")
		then
			currentClockTextColor = CLOCK_TEXT_LIGHT
		else
	local app = normalizeApp(appId)
	local callInfo2 = typeof(snap) == "table" and typeof(snap.call) == "table" and snap.call or nil
	local callStatus2 = callInfo2 and callInfo2.status or "idle"
	local callActive2 = callStatus2 == "connected" or callStatus2 == "ringing" or callStatus2 == "dialing"
	if app == "home" then
		currentClockTextColor = marketRealtyOpen and CLOCK_TEXT_DARK or CLOCK_TEXT_LIGHT
	elseif app == "map" then
		currentClockTextColor = CLOCK_TEXT_LIGHT
	elseif app == "phone" then
		currentClockTextColor = callActive2 and CLOCK_TEXT_LIGHT or CLOCK_TEXT_DARK
	elseif app == "messenger" then
		local uid = typeof(snap) == "table" and snap.activeConversationUserId or nil
		local hasConvo = typeof(uid) == "number" and uid ~= 0
		currentClockTextColor = hasConvo and CLOCK_TEXT_LIGHT or CLOCK_TEXT_DARK
	else
		currentClockTextColor = CLOCK_TEXT_DARK
	end
		end
	else
		currentClockTextColor = CLOCK_TEXT_LIGHT
	end
	for i = #clockLabelCache, 1, -1 do
		local label = clockLabelCache[i]
		if label and label.Parent then
			label.TextColor3 = currentClockTextColor
		else
			table.remove(clockLabelCache, i)
		end
	end
end

local function applyClockText(clockText)
	local textChanged = clockText ~= lastClockText
	if textChanged then
		lastClockText = clockText
	end
	if #clockLabelCache == 0 then
		rebuildClockLabelCache()
	end
	for i = #clockLabelCache, 1, -1 do
		local label = clockLabelCache[i]
		if label and label.Parent then
			if textChanged then
				label.Text = clockText
			end
			label.TextColor3 = currentClockTextColor
		else
			table.remove(clockLabelCache, i)
		end
	end
end

local function computeMessagesSnapshotKey(snapshot)
	if typeof(snapshot) ~= "table" then return "" end
	local conversations = snapshot.conversations or {}
	local unreadTotal = 0
	local newestStamp = 0
	for _, convo in ipairs(conversations) do
		if typeof(convo) == "table" then
			unreadTotal += math.max(0, tonumber(convo.unread) or 0)
			local convoStamp = tonumber(convo.lastSentAt) or tonumber(convo.sentAt) or tonumber(convo.updatedAt) or 0
			if convoStamp > newestStamp then
				newestStamp = convoStamp
			end
			local messages = convo.messages
			if typeof(messages) == "table" and #messages > 0 then
				local lastMessage = messages[#messages]
				if typeof(lastMessage) == "table" then
					local messageStamp = tonumber(lastMessage.sentAt) or tonumber(lastMessage.createdAt) or 0
					if messageStamp > newestStamp then
						newestStamp = messageStamp
					end
				end
			end
		end
	end
	return table.concat({
		tostring(snapshot.activeConversationUserId),
		tostring(#conversations),
		tostring(unreadTotal),
		tostring(newestStamp),
	}, "|")
end

local function isValidUserId(value)
	if typeof(value) ~= "number" or value ~= math.floor(value) then
		return false
	end
	if RunService:IsStudio() then
		return value ~= 0
	end
	return value > 0
end

local function normalizeUserId(value)
	local n = tonumber(value)
	if not n then return nil end
	n = math.floor(n)
	if RunService:IsStudio() then
		if n == 0 then return nil end
		return n
	end
	if n <= 0 then return nil end
	return n
end

local function connectButton(instance, callback, callbackId)
	if not instance or typeof(callback) ~= "function" then return end
	if callbackId == nil then
		local source = debug.info(2, "s")
		local line = debug.info(2, "l")
		callbackId = string.format("%s:%s", tostring(source), tostring(line))
	end
	local callbacks = taggedButtonCallbacks[instance]
	if callbacks then
		callbacks[callbackId] = callback
		return
	end
	callbacks = {}
	callbacks[callbackId] = callback
	taggedButtonCallbacks[instance] = callbacks
	local connection
	if instance:IsA("GuiButton") then
		connection = instance.Activated:Connect(function()
			local liveCallbacks = taggedButtonCallbacks[instance]
			if not liveCallbacks then return end
			for _, fn in pairs(liveCallbacks) do
				fn()
			end
		end)
	elseif instance:IsA("GuiObject") then
		instance.Active = true
		connection = instance.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				local liveCallbacks = taggedButtonCallbacks[instance]
				if not liveCallbacks then return end
				for _, fn in pairs(liveCallbacks) do
					fn()
				end
			end
		end)
	end
	if not connection then return end
	taggedButtonConnections[instance] = connection
	instance.Destroying:Connect(function()
		local c = taggedButtonConnections[instance]
		if c then c:Disconnect(); taggedButtonConnections[instance] = nil end
		taggedButtonCallbacks[instance] = nil
	end)
end

local function findButtonByName(root, buttonName)
	if not root then return nil end
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == buttonName and descendant:IsA("GuiButton") then
			return descendant
		end
	end
	return nil
end

local function formatElapsed(seconds)
	local total = math.max(0, math.floor(seconds or 0))
	return string.format("%02d:%02d", math.floor(total / 60), total % 60)
end

local function applyToggleVisual(toggleButton, enabled, locked)
	if not (toggleButton and toggleButton:IsA("GuiObject")) then return end
	local onColor  = Color3.fromRGB(78, 198, 106)
	local offColor = Color3.fromRGB(132, 140, 156)
	local lockTint = locked and 0.25 or 0
	toggleButton:SetAttribute("ToggleVisualEnabled", enabled)
	toggleButton:SetAttribute("ToggleVisualLocked", locked)
	local function disableButtonHover(button)
		if not (button and button:IsA("GuiButton")) then return end
		button.AutoButtonColor = false
		if button:IsA("ImageButton") then
			if button.HoverImage ~= "" then button.HoverImage = button.Image end
			if button.PressedImage ~= "" then button.PressedImage = button.Image end
		end
	end
	disableButtonHover(toggleButton)
	for _, desc in ipairs(toggleButton:GetDescendants()) do
		disableButtonHover(desc)
	end
	local function findTogglePart(candidates)
		for _, name in ipairs(candidates) do
			local found = toggleButton:FindFirstChild(name, true)
			if found and found:IsA("GuiObject") then
				return found
			end
		end
		return nil
	end
	local function tintImages(root, color)
		if not root then return end
		for _, desc in ipairs(root:GetDescendants()) do
			if desc:IsA("ImageLabel") or desc:IsA("ImageButton") then
				desc.ImageColor3 = color
			end
		end
	end
	local function ensureRuntimeFill(track)
		if not (track and track:IsA("GuiObject")) then return nil end
		local runtimeFill = track:FindFirstChild("RuntimeToggleFill")
		if runtimeFill and runtimeFill:IsA("Frame") then
			return runtimeFill
		end
		runtimeFill = Instance.new("Frame")
		runtimeFill.Name = "RuntimeToggleFill"
		runtimeFill.BorderSizePixel = 0
		runtimeFill.BackgroundColor3 = onColor
		runtimeFill.AnchorPoint = Vector2.new(0, 0.5)
		runtimeFill.Position = UDim2.new(0, 0, 0.5, 0)
		runtimeFill.Size = UDim2.new(0, 0, 1, 0)
		runtimeFill.ZIndex = math.max(1, track.ZIndex)
		runtimeFill.Parent = track
		local fillCorner = Instance.new("UICorner")
		fillCorner.CornerRadius = UDim.new(1, 0)
		fillCorner.Parent = runtimeFill
		return runtimeFill
	end
	local function applyTrackVisual(track: Instance?)
		if not (track and track:IsA("GuiObject")) then return end
		track.BackgroundColor3 = offColor
		track.BackgroundTransparency = lockTint
		tintImages(track, offColor)
		local trackStroke = track:FindFirstChildOfClass("UIStroke")
		if trackStroke then
			trackStroke.Color = enabled and Color3.fromRGB(40, 140, 62) or Color3.fromRGB(86, 91, 102)
			trackStroke.Transparency = lockTint
		end
		local runtimeFill = ensureRuntimeFill(track)
		if runtimeFill then
			runtimeFill.BackgroundColor3 = onColor
			runtimeFill.BackgroundTransparency = enabled and lockTint or 1
			runtimeFill.Size = UDim2.new(enabled and 1 or 0, 0, 1, 0)
			runtimeFill.ZIndex = math.max(1, track.ZIndex)
		end
	end
	local function applyFillVisual(fill: Instance?)
		if not (fill and fill:IsA("GuiObject")) then return end
		fill.BackgroundColor3 = onColor
		fill.BackgroundTransparency = 1
		tintImages(fill, onColor)
		fill.Visible = false
		if fill ~= toggleButton then
			local currentSize = fill.Size
			fill.AnchorPoint = Vector2.new(0, currentSize.Y.Scale > 0 and fill.AnchorPoint.Y or 0)
			fill.Position = UDim2.new(0, 0, fill.Position.Y.Scale, fill.Position.Y.Offset)
			fill.Size = UDim2.new(enabled and 1 or 0, 0, currentSize.Y.Scale ~= 0 and currentSize.Y.Scale or 1, currentSize.Y.Offset)
		end
		local fillStroke = fill:FindFirstChildOfClass("UIStroke")
		if fillStroke then
			fillStroke.Color = Color3.fromRGB(40, 140, 62)
			fillStroke.Transparency = enabled and lockTint or 1
		end
	end

	local nestedTrack = findTogglePart({ "BG", "Background", "Track", "ToggleTrack", "Bar", "Rail", "Slider", "Switch", "ToggleBG" })
	local fill = findTogglePart({ "Fill", "On", "ActiveFill", "Progress", "Selected", "Enabled", "ToggleFill" })
	local track = nestedTrack or toggleButton
	applyTrackVisual(track)
	if nestedTrack and nestedTrack ~= toggleButton then
		applyTrackVisual(nestedTrack)
	end
	if fill then
		applyFillVisual(fill)
	end
	tintImages(toggleButton, enabled and onColor or offColor)

	local stroke = track:FindFirstChildOfClass("UIStroke") or toggleButton:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color        = enabled and Color3.fromRGB(40, 140, 62) or Color3.fromRGB(86, 91, 102)
		stroke.Transparency = lockTint
	end
	local handle = findTogglePart({ "ToggleHandle", "Handle", "Knob", "Thumb", "Circle", "Dot", "Indicator" })
	if handle and handle:IsA("GuiObject") then
		local handleHalfWidth = math.max(0, handle.AbsoluteSize.X * 0.5)
		local trackWidth = math.max(track.AbsoluteSize.X, handle.AbsoluteSize.X)
		local insetPx = math.max(2, math.floor((track.AbsoluteSize.Y - handle.AbsoluteSize.Y) * 0.5))
		local leftOffset = math.max(handleHalfWidth + insetPx, 0)
		local rightOffset = math.max(trackWidth - handleHalfWidth - insetPx, leftOffset)
		handle.AnchorPoint           = Vector2.new(0.5, 0.5)
		handle.Position              = enabled
			and UDim2.new(0, rightOffset, 0.5, 0)
			or UDim2.new(0, leftOffset, 0.5, 0)
		handle.BackgroundColor3      = Color3.fromRGB(242, 244, 248)
		handle.BackgroundTransparency = lockTint
		local handleStroke = handle:FindFirstChildOfClass("UIStroke")
		if handleStroke then
			handleStroke.Color = enabled and Color3.fromRGB(225, 255, 231) or Color3.fromRGB(214, 220, 229)
			handleStroke.Transparency = lockTint
		end
	end
	if not toggleButton:GetAttribute("ToggleVisualRefreshBound") then
		toggleButton:SetAttribute("ToggleVisualRefreshBound", true)
		local function refreshFromAttributes()
			local attrEnabled = toggleButton:GetAttribute("ToggleVisualEnabled") == true
			local attrLocked = toggleButton:GetAttribute("ToggleVisualLocked") == true
			applyToggleVisual(toggleButton, attrEnabled, attrLocked)
		end
		if toggleButton:IsA("GuiButton") then
			toggleButton.MouseLeave:Connect(refreshFromAttributes)
			toggleButton.SelectionLost:Connect(refreshFromAttributes)
		end
		for _, desc in ipairs(toggleButton:GetDescendants()) do
			if desc:IsA("GuiButton") then
				desc.MouseLeave:Connect(refreshFromAttributes)
				desc.SelectionLost:Connect(refreshFromAttributes)
			end
		end
	end
end

local function getServerSetting(snapshot, key)
	if typeof(snapshot) ~= "table" or typeof(snapshot.settings) ~= "table" then return false end
	return snapshot.settings[key] == true
end

local function getEffectiveSetting(snapshot, key)
	local pending = pendingSettings[key]
	if pending ~= nil then return pending == true end
	return getServerSetting(snapshot, key)
end

local function reconcilePendingSettings(snapshot)
	for _, key in ipairs({ "blockCalls", "blockMessages" }) do
		if pendingSettings[key] ~= nil then
			if getServerSetting(snapshot, key) == pendingSettings[key] then
				pendingSettings[key] = nil
			end
		end
	end
end

local function getContactFromSnapshot(snapshot, userId)
	if typeof(snapshot) ~= "table" or typeof(userId) ~= "number" then return nil end
	for _, contact in ipairs(snapshot.contacts or {}) do
		if normalizeUserId(contact.userId) == userId then return contact end
	end
	return nil
end

local function getContactDisplayName(userId)
	local contact = getContactFromSnapshot(currentSnapshot, userId)
	if contact then return contact.displayName or contact.name or ("User " .. tostring(userId)) end
	return "User " .. tostring(userId)
end

local function resolveUserIdByDisplayName(name: string?)
	if typeof(name) ~= "string" then return nil end
	local trimmed = string.gsub(name, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then return nil end

	local snap = currentSnapshot
	if typeof(snap) == "table" then
		for _, contact in ipairs(snap.contacts or {}) do
			local uid = normalizeUserId(contact.userId)
			local cDisplay = tostring(contact.displayName or "")
			local cName = tostring(contact.name or "")
			if uid and (string.lower(cDisplay) == string.lower(trimmed) or string.lower(cName) == string.lower(trimmed)) then
				return uid
			end
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer then
			if string.lower(player.DisplayName) == string.lower(trimmed)
				or string.lower(player.Name) == string.lower(trimmed)
			then
				return player.UserId
			end
		end
	end

	return nil
end

local function getLivePhoneRoster(snapshot)
	local rosterByUserId = {}

	local function ensureEntry(userId, displayName)
		if not isValidUserId(userId) or userId == localPlayer.UserId then
			return nil
		end

		local entry = rosterByUserId[userId]
		if not entry then
			entry = {
				userId = userId,
				displayName = displayName or ("User " .. tostring(userId)),
				unread = 0,
				hasConversation = false,
				hasCallHistory = false,
				latestMessageStamp = 0,
				latestCallStamp = 0,
			}
			rosterByUserId[userId] = entry
		elseif typeof(displayName) == "string" and displayName ~= "" then
			entry.displayName = displayName
		end

		return entry
	end

	if typeof(snapshot) == "table" then
		for _, contact in ipairs(snapshot.contacts or {}) do
			local userId = normalizeUserId(contact.userId)
			ensureEntry(userId, tostring(contact.displayName or contact.name or ""))
		end

		for _, convo in ipairs(snapshot.conversations or {}) do
			local userId = normalizeUserId(convo.otherUserId)
			local entry = ensureEntry(userId, tostring(convo.otherDisplayName or convo.otherName or ""))
			if entry then
				entry.hasConversation = true
				entry.unread = math.max(entry.unread or 0, tonumber(convo.unread) or 0)
				local latestStamp = 0
				for _, message in ipairs(convo.messages or {}) do
					latestStamp = math.max(latestStamp, tonumber(message.sentAt) or tonumber(message.createdAt) or 0)
				end
				entry.latestMessageStamp = math.max(entry.latestMessageStamp or 0, latestStamp)
			end
		end

		for _, callEntry in ipairs(snapshot.callHistory or {}) do
			local userId = normalizeUserId(callEntry.otherUserId)
			local entry = ensureEntry(userId, tostring(callEntry.otherDisplayName or callEntry.otherName or ""))
			if entry then
				entry.hasCallHistory = true
				entry.latestCallStamp = math.max(entry.latestCallStamp or 0, tonumber(callEntry.sentAt) or tonumber(callEntry.order) or 0)
			end
		end

		local activeCall = typeof(snapshot.call) == "table" and snapshot.call or nil
		local activeCallUserId = activeCall and normalizeUserId(activeCall.withUserId) or nil
		local activeCallEntry = ensureEntry(activeCallUserId, "")
		if activeCallEntry then
			activeCallEntry.hasCallHistory = true
			activeCallEntry.latestCallStamp = math.max(activeCallEntry.latestCallStamp or 0, tonumber(activeCall.startedAt) or 0)
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer then
			ensureEntry(player.UserId, player.DisplayName)
		end
	end

	local roster = {}
	for _, entry in pairs(rosterByUserId) do
		roster[#roster + 1] = entry
	end

	table.sort(roster, function(a, b)
		local aRank = math.max(a.latestMessageStamp or 0, a.latestCallStamp or 0)
		local bRank = math.max(b.latestMessageStamp or 0, b.latestCallStamp or 0)
		if aRank ~= bRank then
			return aRank > bRank
		end
		return string.lower(tostring(a.displayName or "")) < string.lower(tostring(b.displayName or ""))
	end)

	return roster
end

local function attachUserIdToGoToMessengerButtons(root, userId)
	if not root or not isValidUserId(userId) then return end
	if CollectionService:HasTag(root, TAG_GOTO_MESSENGER_BUTTON) or root.Name == TAG_GOTO_MESSENGER_BUTTON then
		root:SetAttribute("UserId", userId)
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if CollectionService:HasTag(desc, TAG_GOTO_MESSENGER_BUTTON) or desc.Name == TAG_GOTO_MESSENGER_BUTTON then
			desc:SetAttribute("UserId", userId)
		end
	end
end

local function resolveGoToMessengerTarget(instance)
	local uid = instance and instance:GetAttribute("UserId") or nil
	if not isValidUserId(uid) then
		local cursor = instance and instance.Parent or nil
		while cursor do
			local parentUid = cursor:GetAttribute("UserId")
			if isValidUserId(parentUid) then
				uid = parentUid
				break
			end
			cursor = cursor.Parent
		end
	end
	if isValidUserId(uid) then return uid end

	if isValidUserId(selectedContactUserId) then
		return selectedContactUserId
	end

	local snap = currentSnapshot
	if typeof(snap) == "table" then
		if isValidUserId(snap.activeConversationUserId) then
			return snap.activeConversationUserId
		end
		for _, convo in ipairs(snap.conversations or {}) do
			local otherUserId = normalizeUserId(convo.otherUserId)
			if typeof(convo) == "table"
				and (tonumber(convo.unread) or 0) > 0
				and isValidUserId(otherUserId)
			then
				return otherUserId
			end
		end
		local first = snap.conversations and snap.conversations[1] or nil
		local firstUserId = typeof(first) == "table" and normalizeUserId(first.otherUserId) or nil
		if isValidUserId(firstUserId) then
			return firstUserId
		end
	end

	return nil
end

local function hideMessengerTemplates(messengerPanel)
	local scrolling = messengerPanel and messengerPanel:FindFirstChild("ScrollingFrame")
	if not (scrolling and scrolling:IsA("ScrollingFrame")) then return end
	for _, child in ipairs(scrolling:GetChildren()) do
		if child:IsA("GuiObject") then
			local n = child.Name
			if n == "RecipientBG" or n == "RecipitentBG" or n == "SenderBG" then
				child.Visible = false
			end
		end
	end
end

local function getCurrentCallTargetUserId()
	local snap = currentSnapshot
	local selectedUserId = normalizeUserId(selectedContactUserId)
	if isValidUserId(selectedUserId) then return selectedUserId end
	if typeof(snap) == "table" then
		local callWithUserId = typeof(snap.call) == "table" and normalizeUserId(snap.call.withUserId) or nil
		if isValidUserId(callWithUserId) then
			return callWithUserId
		end
		local convoUserId = normalizeUserId(snap.activeConversationUserId)
		if isValidUserId(convoUserId) then
			return convoUserId
		end
	end

	local function extractUserIdFromUi(root)
		if not root then return nil end
		local direct = normalizeUserId(root:GetAttribute("UserId"))
		if direct then return direct end
		for _, desc in ipairs(root:GetDescendants()) do
			local uid = normalizeUserId(desc:GetAttribute("UserId"))
			if uid then return uid end
		end
		return nil
	end

	if phoneModelFrame then
		local makeCallFrame = findFirstDescendantByName(phoneModelFrame, "MakeCall")
		if makeCallFrame and makeCallFrame:IsA("GuiObject") and makeCallFrame.Visible then
			local uiUserId = extractUserIdFromUi(makeCallFrame)
			if isValidUserId(uiUserId) then return uiUserId end
			local nameLabel = findFirstDescendantByName(makeCallFrame, "UserName")
				or makeCallFrame:FindFirstChildWhichIsA("TextLabel", true)
			if nameLabel and nameLabel:IsA("TextLabel") then
				local byNameUserId = resolveUserIdByDisplayName(nameLabel.Text)
				if isValidUserId(byNameUserId) then return byNameUserId end
			end
		end
		local callsPanel = findFirstDescendantByName(phoneModelFrame, "Calls")
		if callsPanel and callsPanel:IsA("GuiObject") and callsPanel.Visible then
			local uiUserId = extractUserIdFromUi(callsPanel)
			if isValidUserId(uiUserId) then return uiUserId end
		end
	end

	local bySelectedName = resolveUserIdByDisplayName(selectedContactDisplayName)
	if isValidUserId(bySelectedName) then return bySelectedName end

	return nil
end

local function getActionButtonTargetUserId(button: Instance?): number?
	local direct = button and normalizeUserId(button:GetAttribute("UserId")) or nil
	if isValidUserId(direct) then return direct end
	local cursor = button and button.Parent or nil
	while cursor do
		local uid = normalizeUserId(cursor:GetAttribute("UserId"))
		if isValidUserId(uid) then return uid end
		cursor = cursor.Parent
	end
	return getCurrentCallTargetUserId()
end

local function getCurrentMessengerTargetUserId(messengerPanel: Instance?): number?
	local selectedUserId = normalizeUserId(selectedContactUserId)
	if isValidUserId(selectedUserId) then return selectedUserId end

	if messengerPanel then
		local panelUserId = normalizeUserId(messengerPanel:GetAttribute("UserId"))
		if isValidUserId(panelUserId) then return panelUserId end
	end

	local snap = currentSnapshot
	if typeof(snap) == "table" then
		local convoUserId = normalizeUserId(snap.activeConversationUserId)
		if isValidUserId(convoUserId) then return convoUserId end
	end

	local byName = resolveUserIdByDisplayName(selectedContactDisplayName)
	if isValidUserId(byName) then return byName end

	return nil
end

local function setIdentityOnFrame(frame, userId, fallbackName)
	if not frame then return end
	local normalizedUserId = normalizeUserId(userId)
	if normalizedUserId then
		frame:SetAttribute("UserId", normalizedUserId)
	end
	local nameLabel = findFirstDescendantByName(frame, "UserName")
	if nameLabel and nameLabel:IsA("TextLabel") then
		nameLabel.Text = fallbackName or ("User " .. tostring(userId or ""))
	end
	local pfp = findFirstDescendantByName(frame, "PFP")
	if pfp and (pfp:IsA("ImageLabel") or pfp:IsA("ImageButton")) and isValidUserId(normalizedUserId) then
		local captured = pfp
		task.spawn(function()
			local ok, thumb = pcall(function()
				return Players:GetUserThumbnailAsync(normalizedUserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
			end)
			if ok and thumb then captured.Image = thumb end
		end)
	end
end

local function findFirstTextLabelByNames(root, names)
	if not root then return nil end
	for _, name in ipairs(names) do
		local found = findFirstDescendantByName(root, name)
		if found and found:IsA("TextLabel") then
			return found
		end
	end
	return nil
end

local function applyCallFrameDisplay(frame, statusText, contactText, elapsedText)
	if not (frame and frame:IsA("GuiObject")) then return end

	local statusLabel = findFirstTextLabelByNames(frame, { "Dialing", "Connected", "Title", "Status", "Calling" })
	if statusLabel then
		statusLabel.Text = statusText
	end

	local contactLabel = findFirstTextLabelByNames(frame, { "Usersiscallingyou", "UserName", "Username", "CallerName", "ContactName", "Name" })
	if contactLabel then
		contactLabel.Text = contactText
	end

	local timeLabel = findFirstTextLabelByNames(frame, { "TimeOnCall", "Time", "Duration", "Elapsed" })
	if timeLabel then
		timeLabel.Text = elapsedText
	end
end

local function formatMoneyAmount(value)
	local amount = math.max(0, math.floor(tonumber(value) or 0))
	local formatted = tostring(amount)
	while true do
		local replaced, count = string.gsub(formatted, "^(%-?%d+)(%d%d%d)", "%1,%2")
		formatted = replaced
		if count == 0 then
			break
		end
	end
	return "$" .. formatted
end

local function updateProfilePanel(snapshot)
	if not profilePanel then return end

	local walletAmount = findFirstTextLabelByNames(profilePanel, { "WalletAmount", "WalletValue", "WalletMoney" })
	if walletAmount then
		walletAmount.Text = formatMoneyAmount(snapshot and snapshot.walletMoney or 0)
	end

	local bankAmount = findFirstTextLabelByNames(profilePanel, { "BankAmount", "BankValue", "BankMoney" })
	if bankAmount then
		bankAmount.Text = formatMoneyAmount(snapshot and snapshot.bankMoney or 0)
	end
end

-- ── Panel initialisation ──────────────────────────────────────────────────────
local function initProfilePanel(phoneModel)
	profilePanel = phoneModel:FindFirstChild("Profile")
end

local function initContactsPanel(phoneModel)
	local panel = phoneModel:FindFirstChild("Contacts")
	if not panel then return end
	local sf = panel:FindFirstChildWhichIsA("ScrollingFrame", true)
	if not sf then return end
	contactsScrollFrame = sf
	contactsTemplate    = sf:FindFirstChild("UserContantTemplate")
	if contactsTemplate then contactsTemplate.Visible = false end
end

local function initMessagesPanel(phoneModel)
	local panel = phoneModel:FindFirstChild("Messages")
	if not panel then return end
	local sf = panel:FindFirstChildWhichIsA("ScrollingFrame", true)
	if not sf then return end
	messagesScrollFrame = sf
	messagesTemplate    = sf:FindFirstChild("UserContant")
	if messagesTemplate then messagesTemplate.Visible = false end
end

local function initInOutCallsPanel(phoneModel)
	local callsPanel   = phoneModel:FindFirstChild("Calls")
	local inOutPanel   = callsPanel and callsPanel:FindFirstChild("InOutCalls")
	if not inOutPanel then return end
	local sf = inOutPanel:FindFirstChildWhichIsA("ScrollingFrame", true)
	if not sf then return end
	inOutCallsScrollFrame = sf
	local template = sf:FindFirstChild("UserContant")
	if not template then
		for _, child in ipairs(sf:GetChildren()) do
			if child:IsA("GuiButton") or child:IsA("GuiObject") then
				template = child
				break
			end
		end
	end
	inOutCallsTemplate = template
	if inOutCallsTemplate and inOutCallsTemplate:IsA("GuiObject") then
		inOutCallsTemplate.Visible = false
	end
end

-- ── List builders ─────────────────────────────────────────────────────────────
local LAYOUT_CLASSES = { UIListLayout=true, UIPadding=true, UIGridLayout=true, UICorner=true }

local function clearListExcept(parent, template)
	for _, child in ipairs(parent:GetChildren()) do
		if child ~= template and not LAYOUT_CLASSES[child.ClassName] then
			child:Destroy()
		end
	end
end

local function addListPlaceholder(scrollFrame, template, text)
	if not (scrollFrame and template) then return end
	local row = template:Clone()
	row.Name = "Placeholder"
	row.Visible = true
	if row:IsA("GuiButton") then
		row.Active = false
		row.AutoButtonColor = false
	end
	if row:IsA("TextButton") or row:IsA("TextLabel") then
		row.Text = text
	else
		local lbl = row:FindFirstChildWhichIsA("TextLabel", true)
		if lbl then lbl.Text = text end
	end
	row.Parent = scrollFrame
end

local function connectRowSelection(row: Instance, callback)
	if not row or typeof(callback) ~= "function" then return end
	if row:IsA("GuiObject") then
		connectButton(row, callback)
	end
	for _, desc in ipairs(row:GetDescendants()) do
		if desc:IsA("GuiButton") then
			connectButton(desc, callback)
		end
	end
end

buildContactsList = function()
	if not contactsScrollFrame or not contactsTemplate then return end
	clearListExcept(contactsScrollFrame, contactsTemplate)
	local addedContacts = 0
	local seenUserIds = {}
	local snap = currentSnapshot
	local roster = getLivePhoneRoster(snap)

	local function shouldKeepByLatest(targetUserId: number): boolean
		if contactsFilter ~= "latest" then
			return true
		end
		if not snap then
			return false
		end
		for _, convo in ipairs(snap.conversations or {}) do
			if normalizeUserId(convo.otherUserId) == targetUserId then
				return true
			end
		end
		if snap.call and snap.call.status ~= "idle" and normalizeUserId(snap.call.withUserId) == targetUserId then
			return true
		end
		return false
	end

	local function addContactRow(targetUserId: number, targetDispName: string)
		if not isValidUserId(targetUserId) or targetUserId == localPlayer.UserId then
			return
		end
		if seenUserIds[targetUserId] then
			return
		end
		if not shouldKeepByLatest(targetUserId) then
			return
		end
		seenUserIds[targetUserId] = true

		local entry = contactsTemplate:Clone()
		entry.Name    = "Contact_" .. tostring(targetUserId)
		entry.Visible = true
		entry:SetAttribute("UserId", targetUserId)
		attachUserIdToGoToMessengerButtons(entry, targetUserId)

		if entry:IsA("TextButton") or entry:IsA("TextLabel") then
			entry.Text = targetDispName
		else
			local lbl = entry:FindFirstChildWhichIsA("TextLabel", true)
			if lbl then lbl.Text = targetDispName end
		end

		local pfpFrame = entry:FindFirstChild("PFP")
		if pfpFrame and (pfpFrame:IsA("ImageLabel") or pfpFrame:IsA("ImageButton")) then
			local capturedImg = pfpFrame
			task.spawn(function()
				local ok, thumb = pcall(function()
					return Players:GetUserThumbnailAsync(targetUserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
				end)
				if ok and thumb then capturedImg.Image = thumb end
			end)
		end

		connectRowSelection(entry, function()
			selectedContactUserId       = targetUserId
			selectedContactDisplayName  = targetDispName
			callsSubviewMode            = "makecall"
			fireAction("OpenConversation", { targetUserId = targetUserId })
			openApp("phone")
			setTaggedGuiVisible("MakeCallGUI", true)
			setTaggedGuiVisible("CallingGUI", false)
			if currentSnapshot then applyPhoneCommunicationState(currentSnapshot) end
		end)

		entry.Parent = contactsScrollFrame
		addedContacts += 1
	end

	for _, rosterEntry in ipairs(roster) do
		addContactRow(rosterEntry.userId, tostring(rosterEntry.displayName or ("User " .. tostring(rosterEntry.userId))))
	end

	if addedContacts == 0 then
		local placeholderText = "No other players in this server"
		if RunService:IsStudio() and #Players:GetPlayers() <= 1 then
			placeholderText = "No other players in this server\nStudio: start test with 2+ players"
		end
		addListPlaceholder(contactsScrollFrame, contactsTemplate, placeholderText)
		selectedContactUserId = nil
	end

	contactsDirty = false
end

buildMessagesList = function()
	if not messagesScrollFrame or not messagesTemplate then return end
	clearListExcept(messagesScrollFrame, messagesTemplate)

	local snapshot = currentSnapshot
	local roster = getLivePhoneRoster(snapshot)

	for _, summary in ipairs(roster) do
		local convoUserId = summary.userId
		local unread = tonumber(summary.unread) or 0
		if messagesFilter == "latest" and not summary.hasConversation and unread == 0 then continue end

		local entry = messagesTemplate:Clone()
		entry.Name    = "Convo_" .. tostring(convoUserId)
		entry.Visible = true
		attachUserIdToGoToMessengerButtons(entry, convoUserId)

		local pfpImage = entry:FindFirstChild("ImageLabel")
		if pfpImage and (pfpImage:IsA("ImageLabel") or pfpImage:IsA("ImageButton")) then
			local capturedImg = pfpImage
			local capturedId  = convoUserId
			task.spawn(function()
				local ok, thumb = pcall(function()
					return Players:GetUserThumbnailAsync(capturedId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
				end)
				if ok and thumb then capturedImg.Image = thumb end
			end)
		end

		local badge = entry:FindFirstChild("MessageUpdateCount")
		if badge then
			if badge:IsA("TextLabel") or badge:IsA("TextButton") then
				badge.Text    = tostring(unread)
				badge.Visible = unread > 0
			elseif badge:IsA("GuiObject") then
				badge.Visible = unread > 0
				local textChild = badge:FindFirstChildWhichIsA("TextLabel", true)
					or badge:FindFirstChildWhichIsA("TextButton", true)
				if textChild then textChild.Text = tostring(unread) end
			end
		end

		local targetUserId  = convoUserId
		local displayName   = tostring(summary.displayName or ("User " .. tostring(convoUserId)))
		local nameLabel = findFirstDescendantByName(entry, "Username")
			or findFirstDescendantByName(entry, "UserName")
			or entry:FindFirstChildWhichIsA("TextLabel", true)
		if nameLabel and nameLabel:IsA("TextLabel") then
			nameLabel.Text = displayName
		elseif entry:IsA("TextButton") or entry:IsA("TextLabel") then
			entry.Text = displayName
		end
		connectRowSelection(entry, function()
			if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] Messages list row clicked -> targetUserId=%s displayName=%s", tostring(targetUserId), tostring(displayName))) end
			selectedContactUserId      = targetUserId
			selectedContactDisplayName = displayName
			if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] Firing OpenConversation from Messages list -> targetUserId=%s", tostring(targetUserId))) end
			fireAction("OpenConversation", { targetUserId = targetUserId })
			if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] Opening app 'messenger' from Messages list row") end
			openApp("messenger")
		end)

		entry.Parent = messagesScrollFrame
	end

	messagesDirty = false
end

buildInOutCallsList = function(snapshot)
	if not inOutCallsScrollFrame or not inOutCallsTemplate then return end
	clearListExcept(inOutCallsScrollFrame, inOutCallsTemplate)

	local roster = getLivePhoneRoster(snapshot)

	for _, entryData in ipairs(roster) do
		if inOutCallsFilter == "latest" and not entryData.hasCallHistory then continue end
		local targetUserId  = entryData.userId
		local displayName   = tostring(entryData.displayName or ("User " .. tostring(targetUserId)))

		local row = inOutCallsTemplate:Clone()
		row.Name    = "CallRow_" .. tostring(targetUserId)
		row.Visible = true
		row:SetAttribute("UserId", targetUserId)
		attachUserIdToGoToMessengerButtons(row, targetUserId)

		if row:IsA("TextButton") or row:IsA("TextLabel") then row.Text = displayName end
		local nameLabel = findFirstDescendantByName(row, "Username")
			or findFirstDescendantByName(row, "UserName")
			or row:FindFirstChildWhichIsA("TextLabel", true)
		if nameLabel and nameLabel:IsA("TextLabel") then nameLabel.Text = displayName end

		connectRowSelection(row, function()
			selectedContactUserId      = targetUserId
			selectedContactDisplayName = getContactDisplayName(targetUserId)
			callsSubviewMode           = "makecall"
			fireAction("OpenConversation", { targetUserId = targetUserId })
			openApp("phone")
			setTaggedGuiVisible("MakeCallGUI", true)
		end)

		row.Parent = inOutCallsScrollFrame
	end

	inOutCallsDirty = false
end

-- ── Messenger thread ──────────────────────────────────────────────────────────
local function renderMessengerThread(messengerPanel, snapshot, targetUserId)
	local scrolling = messengerPanel and messengerPanel:FindFirstChild("ScrollingFrame")
	if not (scrolling and scrolling:IsA("ScrollingFrame")) then
		if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] renderMessengerThread: no ScrollingFrame found under Messenger panel") end
		return
	end
	scrolling.AutomaticCanvasSize = Enum.AutomaticSize.Y
	local previousCanvasY = scrolling.CanvasSize.Y.Offset
	local previousWindowY = scrolling.AbsoluteWindowSize.Y
	local previousScrollY = scrolling.CanvasPosition.Y
	local previousBottomGap = math.max(0, previousCanvasY - previousWindowY - previousScrollY)
	local wasNearBottom = previousCanvasY <= previousWindowY or previousBottomGap <= 36

	local function scrollMessengerToBottom()
		if not wasNearBottom then return end
		task.defer(function()
			if not (scrolling and scrolling.Parent) then return end
			local canvasY = scrolling.CanvasSize.Y.Offset
			local windowY = scrolling.AbsoluteWindowSize.Y
			scrolling.CanvasPosition = Vector2.new(0, math.max(0, canvasY - windowY))
		end)
	end

	local function refreshMessengerCanvasSize()
		local contentHeight = 0
		for _, child in ipairs(scrolling:GetChildren()) do
			if child:IsA("UIListLayout") then
				contentHeight = math.max(contentHeight, child.AbsoluteContentSize.Y)
			end
		end
		local paddingY = 0
		for _, child in ipairs(scrolling:GetChildren()) do
			if child:IsA("UIPadding") then
				paddingY += child.PaddingTop.Offset + child.PaddingBottom.Offset
			end
		end
		local targetHeight = math.max(scrolling.AbsoluteWindowSize.Y, contentHeight + paddingY + 8)
		scrolling.CanvasSize = UDim2.new(0, 0, 0, targetHeight)
	end

	hideMessengerTemplates(messengerPanel)

	-- GUI asset has a typo: "RecipitentBG" — fall back to both spellings
	local recipientTemplate = scrolling:FindFirstChild("RecipientBG")
		or scrolling:FindFirstChild("RecipitentBG")
	local senderTemplate    = scrolling:FindFirstChild("SenderBG")
	if not recipientTemplate or not senderTemplate then
		if PHONEPANELS_VERBOSE_LOGS then
			print(string.format("[MessengerDiag] templates missing — RecipientBG=%s SenderBG=%s",
				tostring(recipientTemplate ~= nil), tostring(senderTemplate ~= nil)))
		end
		local childNames = {}
		for _, c in ipairs(scrolling:GetChildren()) do table.insert(childNames, c.Name) end
		if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] ScrollingFrame children: " .. table.concat(childNames, ", ")) end
		return
	end

	recipientTemplate.Visible = false
	senderTemplate.Visible    = false
	if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] renderMessengerThread called — targetUserId=%s templates hidden", tostring(targetUserId))) end

	for _, child in ipairs(scrolling:GetChildren()) do
		if child ~= recipientTemplate and child ~= senderTemplate
			and not LAYOUT_CLASSES[child.ClassName]
		then
			child:Destroy()
		end
	end
	refreshMessengerCanvasSize()

	if typeof(targetUserId) ~= "number" then
		scrollMessengerToBottom()
		return
	end

	local selectedSummary = nil
	for _, summary in ipairs(snapshot.conversations or {}) do
		if summary.otherUserId == targetUserId then selectedSummary = summary; break end
	end
	if not selectedSummary then
		scrollMessengerToBottom()
		return
	end

	for _, message in ipairs(selectedSummary.messages or {}) do
		local isMine   = tonumber(message.fromUserId) == localPlayer.UserId
		local template = isMine and senderTemplate or recipientTemplate
		local bubble   = template:Clone()
		bubble.Visible = true
		bubble.Name    = (isMine and "Sender_" or "Recipient_") .. tostring(message.sentAt or os.clock())
		local textLabel = bubble:FindFirstChildWhichIsA("TextLabel", true)
		if textLabel then
			textLabel.Text = tostring(message.text or "")
			textLabel.TextColor3 = Color3.fromRGB(30, 30, 30)
		end
		bubble.Parent = scrolling
	end

	-- Force-hide templates AFTER parenting all clones so UIListLayout reflow
	-- cannot make them reappear.
	recipientTemplate.Visible = false
	senderTemplate.Visible    = false
	refreshMessengerCanvasSize()
	scrollMessengerToBottom()
end

-- ── Notifications ─────────────────────────────────────────────────────────────
local function updateMessageCountBadge(snapshot)
	local unreadTotal = 0
	for _, convo in ipairs((snapshot and snapshot.conversations) or {}) do
		unreadTotal += math.max(0, tonumber(convo.unread) or 0)
	end
	local visible = unreadTotal > 0
	for _, badge in ipairs(CollectionService:GetTagged("MessageCount")) do
		if badge:IsDescendantOf(playerGui) and badge:IsA("GuiObject") then
			badge.Visible = visible
			if badge:IsA("TextLabel") or badge:IsA("TextButton") then
				badge.Text = tostring(unreadTotal)
			else
				local textObj = badge:FindFirstChildWhichIsA("TextLabel", true)
					or badge:FindFirstChildWhichIsA("TextButton", true)
				if textObj then textObj.Text = tostring(unreadTotal); textObj.Visible = visible end
			end
		end
	end
end

local function updatePhoneNotifications(snapshot)
	if not phoneModelFrame then return end
	local phoneRootFrame = phoneGui and phoneGui:FindFirstChild("Frame")
	local notificationsRoot = phoneRootFrame and phoneRootFrame:FindFirstChild("Notifications")
	if not (notificationsRoot and notificationsRoot:IsA("GuiObject")) then return end
	notificationsRoot.Visible = true

	local callInfo        = typeof(snapshot) == "table" and typeof(snapshot.call) == "table" and snapshot.call or nil
	local callStatus      = callInfo and callInfo.status or "idle"
	local isIncomingRing  = callStatus == "ringing" and callInfo and callInfo.direction == "incoming"

	local callFrame = notificationsRoot:FindFirstChild("Call")
	if callFrame and callFrame:IsA("GuiObject") then
		callFrame.Visible = isIncomingRing
		if isIncomingRing then
			local callerId   = callInfo and callInfo.withUserId or nil
			local contact    = getContactFromSnapshot(snapshot, callerId)
			local callerName = (contact and contact.displayName) or (callerId and ("User " .. tostring(callerId))) or "Unknown"
			local pfp = callFrame:FindFirstChild("PFP")
			if pfp and (pfp:IsA("ImageLabel") or pfp:IsA("ImageButton")) and typeof(callerId) == "number" then
				local captured = pfp
				task.spawn(function()
					local ok, thumb = pcall(function()
						return Players:GetUserThumbnailAsync(callerId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
					end)
					if ok and thumb then captured.Image = thumb end
				end)
			end
			local callingYouLabel = callFrame:FindFirstChild("Usersiscallingyou")
			if callingYouLabel and callingYouLabel:IsA("TextLabel") then
				callingYouLabel.Text = callerName .. " is calling you"
			end
		end
		local answerButton  = findButtonByName(callFrame, "Answer")
		local declineButton = findButtonByName(callFrame, "Decline")
		if answerButton  then connectButton(answerButton,  function() playAction("phone.acceptCall"); fireAction("AcceptCall") end) end
		if declineButton then connectButton(declineButton, function() playAction("phone.declineCall"); fireAction("EndCall") end) end
	end

	local unreadTotal = 0
	local newestIncomingMessage = nil
	for _, convo in ipairs((snapshot and snapshot.conversations) or {}) do
		if typeof(convo) == "table" then
			unreadTotal += math.max(0, tonumber(convo.unread) or 0)

			local newestIncomingInConvo = nil
			local messages = convo.messages
			if typeof(messages) == "table" then
				for index = #messages, 1, -1 do
					local message = messages[index]
					if typeof(message) == "table" then
						local fromUserId = tonumber(message.fromUserId)
						if fromUserId and fromUserId ~= localPlayer.UserId then
							newestIncomingInConvo = {
								stamp = tonumber(message.sentAt) or tonumber(message.createdAt) or tonumber(convo.lastSentAt) or 0,
								otherUserId = convo.otherUserId,
								otherDisplayName = convo.otherDisplayName,
								otherName = convo.otherName,
								text = tostring(message.text or ""),
							}
							break
						end
					end
				end
			end

			if newestIncomingInConvo and (not newestIncomingMessage or newestIncomingInConvo.stamp > newestIncomingMessage.stamp) then
				newestIncomingMessage = newestIncomingInConvo
			end
		end
	end

	local incomingSignature = ""
	if newestIncomingMessage then
		incomingSignature = table.concat({
			tostring(newestIncomingMessage.otherUserId),
			tostring(newestIncomingMessage.stamp),
			newestIncomingMessage.text,
		}, "|")
	end

	local messageFrame = notificationsRoot:FindFirstChild("Message")
	if messageFrame and messageFrame:IsA("GuiObject") then
		local unreadIncreased = unreadTotal > lastUnreadTotal
		local incomingChanged = incomingSignature ~= "" and incomingSignature ~= lastIncomingMessageSignature
		if unreadIncreased or incomingChanged then
			local senderName = "New message"
			local senderUserId = nil
			if newestIncomingMessage then
				senderName = newestIncomingMessage.otherDisplayName or newestIncomingMessage.otherName or senderName
				senderUserId = newestIncomingMessage.otherUserId
			else
				for _, convo in ipairs((snapshot and snapshot.conversations) or {}) do
					if (tonumber(convo.unread) or 0) > 0 then
						senderName = convo.otherDisplayName or convo.otherName or senderName
						senderUserId = convo.otherUserId
						break
					end
				end
			end

			if isValidUserId(senderUserId) then
				attachUserIdToGoToMessengerButtons(messageFrame, senderUserId)
			end
			local pfp = messageFrame:FindFirstChild("PFP")
			if pfp and (pfp:IsA("ImageLabel") or pfp:IsA("ImageButton")) and isValidUserId(senderUserId) then
				local captured = pfp
				local otherUserId = senderUserId
				task.spawn(function()
					local ok, thumb = pcall(function()
						return Players:GetUserThumbnailAsync(otherUserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
					end)
					if ok and thumb then captured.Image = thumb end
				end)
			end
			local messageLabel = messageFrame:FindFirstChild("Userismessageingyou")
			if messageLabel and messageLabel:IsA("TextLabel") then
				messageLabel.Text = senderName .. " messaged you"
			end
			messageFrame.Visible = true
			messageNotificationToken += 1
			local token = messageNotificationToken
			task.delay(5, function()
				if messageNotificationToken == token then messageFrame.Visible = false end
			end)
		end
		if isIncomingRing then messageFrame.Visible = false end
	end

	lastUnreadTotal = unreadTotal
	lastIncomingMessageSignature = incomingSignature
end

-- ── Console on-screen keyboard ────────────────────────────────────────────────
local CHAR_ROWS = {
	{"1","2","3","4","5","6","7","8","9","0"},
	{"q","w","e","r","t","y","u","i","o","p"},
	{"a","s","d","f","g","h","j","k","l"},
	{"z","x","c","v","b","n","m"},
}
local KB_BG    = Color3.fromRGB(22, 24, 32)
local KB_KEY   = Color3.fromRGB(58, 62, 78)
local KB_ACT   = Color3.fromRGB(85, 90, 115)
local KB_SEND  = Color3.fromRGB(48, 110, 210)
local KB_DEL   = Color3.fromRGB(155, 55, 55)
local KB_SHIFT = Color3.fromRGB(72, 76, 98)
local KB_SPACE = Color3.fromRGB(42, 45, 62)
local KB_TEXT  = Color3.fromRGB(238, 238, 238)
local KB_ACCENT= Color3.fromRGB(255, 210, 60)

local consoleKeyGui        = nil
local consoleKeyInput      = nil
local consoleKeySendFn     = nil
local consoleKeyShift      = false
local consoleKeyPreview    = nil
local consoleKeyShiftLabel = nil
local consoleCharButtons   = {}

local function kbUpdateShift()
	for btn, ch in pairs(consoleCharButtons) do
		local lbl = btn:FindFirstChildWhichIsA("TextLabel")
		if lbl then lbl.Text = consoleKeyShift and string.upper(ch) or ch end
	end
	if consoleKeyShiftLabel then
		consoleKeyShiftLabel.TextColor3 = consoleKeyShift and KB_ACCENT or KB_TEXT
	end
end

local function kbTypeChar(ch)
	if not consoleKeyInput then return end
	local typed = consoleKeyShift and string.upper(ch) or ch
	consoleKeyInput.Text = (consoleKeyInput.Text or "") .. typed
	if consoleKeyPreview then consoleKeyPreview.Text = consoleKeyInput.Text end
	if consoleKeyShift then consoleKeyShift = false; kbUpdateShift() end
end

local function buildConsoleKeyboard()
	if consoleKeyGui then return consoleKeyGui end
	consoleCharButtons = {}

	local sg = Instance.new("ScreenGui")
	sg.Name           = "CKBGui"
	sg.ResetOnSpawn   = false
	sg.DisplayOrder   = 200
	sg.IgnoreGuiInset = true
	sg.Enabled        = false
	sg.Parent         = playerGui

	local overlay = Instance.new("TextButton")
	overlay.Size                   = UDim2.new(1, 0, 1, 0)
	overlay.BackgroundColor3       = Color3.fromRGB(0, 0, 0)
	overlay.BackgroundTransparency = 0.55
	overlay.BorderSizePixel        = 0
	overlay.Text                   = ""
	overlay.AutoButtonColor        = false
	overlay.ZIndex                 = 1
	overlay.Parent                 = sg
	overlay.MouseButton1Click:Connect(function() sg.Enabled = false end)

	local kb = Instance.new("Frame")
	kb.Name             = "KB"
	kb.AnchorPoint      = Vector2.new(0.5, 1)
	kb.Position         = UDim2.new(0.5, 0, 1, -18)
	kb.Size             = UDim2.new(0, 720, 0, 0)
	kb.AutomaticSize    = Enum.AutomaticSize.Y
	kb.BackgroundColor3 = KB_BG
	kb.BorderSizePixel  = 0
	kb.ZIndex           = 2
	kb.Parent           = overlay
	Instance.new("UICorner", kb).CornerRadius = UDim.new(0, 14)

	local kbPad = Instance.new("UIPadding")
	kbPad.PaddingLeft   = UDim.new(0, 10); kbPad.PaddingRight = UDim.new(0, 10)
	kbPad.PaddingTop    = UDim.new(0, 10); kbPad.PaddingBottom = UDim.new(0, 10)
	kbPad.Parent        = kb

	local kbList = Instance.new("UIListLayout")
	kbList.FillDirection       = Enum.FillDirection.Vertical
	kbList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	kbList.Padding             = UDim.new(0, 6)
	kbList.SortOrder           = Enum.SortOrder.LayoutOrder
	kbList.Parent              = kb

	local previewBg = Instance.new("Frame")
	previewBg.Name             = "PreviewBg"
	previewBg.Size             = UDim2.new(1, 0, 0, 38)
	previewBg.BackgroundColor3 = Color3.fromRGB(12, 13, 20)
	previewBg.BorderSizePixel  = 0
	previewBg.LayoutOrder      = 0
	previewBg.Parent           = kb
	Instance.new("UICorner", previewBg).CornerRadius = UDim.new(0, 8)
	local previewPad = Instance.new("UIPadding")
	previewPad.PaddingLeft = UDim.new(0, 12); previewPad.PaddingRight = UDim.new(0, 12)
	previewPad.Parent      = previewBg
	local previewLabel = Instance.new("TextLabel")
	previewLabel.Name               = "Preview"
	previewLabel.Size               = UDim2.new(1, 0, 1, 0)
	previewLabel.BackgroundTransparency = 1
	previewLabel.Text               = ""
	previewLabel.TextColor3         = KB_TEXT
	previewLabel.TextSize           = 16
	previewLabel.Font               = Enum.Font.Gotham
	previewLabel.TextXAlignment     = Enum.TextXAlignment.Left
	previewLabel.TextTruncate       = Enum.TextTruncate.AtEnd
	previewLabel.Parent             = previewBg
	consoleKeyPreview = previewLabel

	local function makeRow(order)
		local row = Instance.new("Frame")
		row.Size                  = UDim2.new(1, 0, 0, 44)
		row.BackgroundTransparency = 1
		row.BorderSizePixel       = 0
		row.LayoutOrder           = order
		row.Parent                = kb
		local rl = Instance.new("UIListLayout")
		rl.FillDirection       = Enum.FillDirection.Horizontal
		rl.HorizontalAlignment = Enum.HorizontalAlignment.Center
		rl.VerticalAlignment   = Enum.VerticalAlignment.Center
		rl.Padding             = UDim.new(0, 5)
		rl.Parent              = row
		return row
	end

	local function makeKey(parent, label, wPx, hPx, bg)
		local btn = Instance.new("TextButton")
		btn.Size             = UDim2.new(0, wPx, 0, hPx or 42)
		btn.BackgroundColor3 = bg or KB_KEY
		btn.BorderSizePixel  = 0
		btn.Text             = ""
		btn.AutoButtonColor  = false
		btn.Parent           = parent
		Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
		local lbl = Instance.new("TextLabel")
		lbl.Size                   = UDim2.new(1, 0, 1, 0)
		lbl.BackgroundTransparency = 1
		lbl.Text                   = label
		lbl.TextColor3             = KB_TEXT
		lbl.TextSize               = 18
		lbl.Font                   = Enum.Font.GothamBold
		lbl.Parent                 = btn
		btn.MouseEnter:Connect(function()      btn.BackgroundColor3 = KB_ACT end)
		btn.MouseLeave:Connect(function()      btn.BackgroundColor3 = bg or KB_KEY end)
		btn.SelectionGained:Connect(function() btn.BackgroundColor3 = KB_ACT end)
		btn.SelectionLost:Connect(function()   btn.BackgroundColor3 = bg or KB_KEY end)
		return btn, lbl
	end

	for rowIdx, chars in ipairs(CHAR_ROWS) do
		local row = makeRow(rowIdx)
		for _, ch in ipairs(chars) do
			local btn = makeKey(row, ch, 50)
			local cap = ch
			btn.MouseButton1Click:Connect(function() kbTypeChar(cap) end)
			consoleCharButtons[btn] = ch
		end
	end

	local botRow = makeRow(5)

	local shiftBtn, shiftLbl = makeKey(botRow, "⇧", 72, 42, KB_SHIFT)
	consoleKeyShiftLabel = shiftLbl
	shiftBtn.MouseButton1Click:Connect(function()
		consoleKeyShift = not consoleKeyShift
		kbUpdateShift()
	end)

	local spaceBtn, spLbl = makeKey(botRow, "SPACE", 210, 42, KB_SPACE)
	if spLbl then spLbl.TextSize = 14 end
	spaceBtn.MouseButton1Click:Connect(function()
		if consoleKeyInput then
			consoleKeyInput.Text = (consoleKeyInput.Text or "") .. " "
			if consoleKeyPreview then consoleKeyPreview.Text = consoleKeyInput.Text end
		end
	end)

	local bsBtn = makeKey(botRow, "⌫", 66, 42, KB_DEL)
	bsBtn.MouseButton1Click:Connect(function()
		if consoleKeyInput then
			local t = consoleKeyInput.Text or ""
			if #t > 0 then
				consoleKeyInput.Text = string.sub(t, 1, #t - 1)
				if consoleKeyPreview then consoleKeyPreview.Text = consoleKeyInput.Text end
			end
		end
	end)

	local kbSendBtn, kbSendLbl = makeKey(botRow, "SEND  ▶", 106, 42, KB_SEND)
	if kbSendLbl then kbSendLbl.TextSize = 15 end
	kbSendBtn.MouseButton1Click:Connect(function()
		if consoleKeySendFn then consoleKeySendFn() end
		sg.Enabled = false
		consoleKeyShift = false
		kbUpdateShift()
		if consoleKeyPreview then consoleKeyPreview.Text = "" end
	end)

	local closeBtn, closeLbl = makeKey(botRow, "✕", 52, 42, KB_DEL)
	if closeLbl then closeLbl.TextSize = 16 end
	closeBtn.MouseButton1Click:Connect(function()
		sg.Enabled = false
		consoleKeyShift = false
		kbUpdateShift()
	end)

	consoleKeyGui = sg
	return sg
end

local function showConsoleKeyboard(inputBox, sendFn)
	buildConsoleKeyboard()
	consoleKeyInput  = inputBox
	consoleKeySendFn = sendFn
	consoleKeyShift  = false
	kbUpdateShift()
	if consoleKeyPreview then consoleKeyPreview.Text = (inputBox and inputBox.Text) or "" end
	consoleKeyGui.Enabled = true
end

-- ── openMessengerForTarget ────────────────────────────────────────────────────
openMessengerForTarget = function(targetUserId)
	if typeof(targetUserId) ~= "number" then targetUserId = getCurrentCallTargetUserId() end
	if not isValidUserId(targetUserId) then
		warn("[PhonePanels] No target user available for GoToMessenger")
		return
	end
	if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] openMessengerForTarget called -> targetUserId=%s", tostring(targetUserId))) end
	selectedContactUserId      = targetUserId
	selectedContactDisplayName = getContactDisplayName(targetUserId)
	if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] Firing OpenConversation from GoToMessenger -> targetUserId=%s", tostring(targetUserId))) end
	fireAction("OpenConversation", { targetUserId = targetUserId })
	if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] Opening app 'messenger' from GoToMessenger") end
	openApp("messenger")
end

-- ── Communication state (call UI, settings, messenger) ───────────────────────
applyPhoneCommunicationState = function(snapshot)
	if not phoneModelFrame then return end

	reconcilePendingSettings(snapshot)
	updatePhoneNotifications(snapshot)
	updateMessageCountBadge(snapshot)
	local showPhoneModel = typeof(snapshot) == "table" and snapshot.isOpen == true

	-- Clock text colour: white on dark panels, black on light panels
	do
		local app = normalizeApp(snapshot and snapshot.activeApp)
		local callInfo2 = typeof(snapshot) == "table" and typeof(snapshot.call) == "table" and snapshot.call or nil
		local callStatus2 = callInfo2 and callInfo2.status or "idle"
		local callActive2 = callStatus2 == "connected" or callStatus2 == "ringing" or callStatus2 == "dialing"
		if app == "home" then
			currentClockTextColor = marketRealtyOpen and CLOCK_TEXT_DARK or CLOCK_TEXT_LIGHT
		elseif app == "map" then
			currentClockTextColor = CLOCK_TEXT_LIGHT
		elseif app == "phone" then
			currentClockTextColor = callActive2 and CLOCK_TEXT_LIGHT or CLOCK_TEXT_DARK
		elseif app == "messenger" then
			local hasConvo = isValidUserId(normalizeUserId(snapshot and snapshot.activeConversationUserId))
				or isValidUserId(selectedContactUserId)
			currentClockTextColor = hasConvo and CLOCK_TEXT_LIGHT or CLOCK_TEXT_DARK
		else
			-- profile, settings, and anything else → black
			currentClockTextColor = CLOCK_TEXT_DARK
		end
	end

	-- Clock colour sync (call state may have changed since client tap)
	applyClockColorForApp(snapshot and snapshot.activeApp or "home", snapshot)
	-- Clock text across all phone panels
	local clockText = typeof(snapshot) == "table" and typeof(snapshot.clockText) == "string"
		and snapshot.clockText or ""
	if showPhoneModel then
		applyClockText(clockText)
	end
	updateProfilePanel(snapshot)

	-- Realty GUI (shown on home screen when market button was used)
	local realtyVisible = showPhoneModel and normalizeApp(snapshot.activeApp) == "home" and marketRealtyOpen
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_REALTY_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, realtyVisible) end
	end

	-- Store GUI (shown on home screen when the Store app button was used)
	local storeVisible = showPhoneModel and normalizeApp(snapshot.activeApp) == "home" and passesStoreOpen
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_STORE_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, storeVisible) end
	end

	-- Store opener button: wide button at the bottom of the Home screen, hidden
	-- while a store/realty overlay is open (so it doesn't clash with nav buttons).
	local storeButtonVisible = showPhoneModel and normalizeApp(snapshot.activeApp) == "home"
		and not passesStoreOpen and not marketRealtyOpen
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_STORE_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, storeButtonVisible) end
	end

	-- Close buttons (visible when phone is open)
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLOSE_PHONE_BUTTON)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, showPhoneModel) end
	end
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_CLOSE_PHONE_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, showPhoneModel) end
	end

	-- Settings panel
	local settingsPanel = phoneModelFrame:FindFirstChild("Settings")
	if settingsPanel and settingsPanel:IsA("GuiObject") then
		local settingsData         = typeof(snapshot.settings) == "table" and snapshot.settings or {}
		local blockCallsEnabled    = getEffectiveSetting(snapshot, "blockCalls")
		local blockMessagesEnabled = getEffectiveSetting(snapshot, "blockMessages")
		local verified             = settingsData.isVerified == true
		local verificationPassId   = tonumber(settingsData.verificationGamePassId) or 0

		local toggleBlockCalls    = settingsPanel:FindFirstChild("ToggleButtonBlockCalls", true)
		local toggleBlockMessages = settingsPanel:FindFirstChild("ToggleButtonBlockMessages", true)
		local toggleVerification  = settingsPanel:FindFirstChild("ToggleButtonVerification", true)
		local verificationBadge   = settingsPanel:FindFirstChild("VerificationBadge", true)

		applyToggleVisual(toggleBlockCalls,    blockCallsEnabled,    false)
		applyToggleVisual(toggleBlockMessages, blockMessagesEnabled, false)
		applyToggleVisual(toggleVerification,  verified,            true)
		if verificationBadge and verificationBadge:IsA("GuiObject") then
			verificationBadge.Visible = true
		end

		if toggleBlockCalls then
			connectButton(toggleBlockCalls, function()
				local desired = not getEffectiveSetting(currentSnapshot or snapshot, "blockCalls")
				pendingSettings.blockCalls = desired
				applyToggleVisual(toggleBlockCalls, desired, false)
				fireAction("SetBlockCalls", { enabled = desired })
			end)
		end
		if toggleBlockMessages then
			connectButton(toggleBlockMessages, function()
				local desired = not getEffectiveSetting(currentSnapshot or snapshot, "blockMessages")
				pendingSettings.blockMessages = desired
				applyToggleVisual(toggleBlockMessages, desired, false)
				fireAction("SetBlockMessages", { enabled = desired })
			end)
		end
		if toggleVerification then
			connectButton(toggleVerification, function()
				local snap = currentSnapshot
				local data = typeof(snap) == "table" and typeof(snap.settings) == "table" and snap.settings or {}
				if data.isVerified then return end
				local passId = tonumber(data.verificationGamePassId) or 0
				if passId <= 0 then warn("[PhonePanels] Verification gamepass id not configured"); return end
				MarketplaceService:PromptGamePassPurchase(localPlayer, passId)
			end)
		end
	end

	-- Messages All/Latest filter buttons
	local messagesPanelRef = phoneModelFrame:FindFirstChild("Messages")
	if messagesPanelRef then
		local allBtn    = messagesPanelRef:FindFirstChild("All")
		local latestBtn = messagesPanelRef:FindFirstChild("Latest")
		if allBtn    then connectButton(allBtn,    function() messagesFilter = "all";    messagesDirty = true; buildMessagesList() end) end
		if latestBtn then connectButton(latestBtn, function() messagesFilter = "latest"; messagesDirty = true; buildMessagesList() end) end
	end

	-- Calls panels
	local callsPanel         = phoneModelFrame:FindFirstChild("Calls")
	local startCallPanel     = phoneModelFrame:FindFirstChild("StartCall")
	local callingFrame       = startCallPanel and startCallPanel:FindFirstChild("Calling")
	local connectedCallFrame = startCallPanel and startCallPanel:FindFirstChild("ConnectedCall")
	local makeCallFrame      = callsPanel and callsPanel:FindFirstChild("MakeCall")
	local inOutCallsFrame    = callsPanel and callsPanel:FindFirstChild("InOutCalls")
	local blockUserFrame     = callsPanel and callsPanel:FindFirstChild("BlockUser")

	local callInfo          = typeof(snapshot) == "table" and typeof(snapshot.call) == "table" and snapshot.call or nil
	local callStatus        = callInfo and callInfo.status or "idle"
	local callActive = callStatus == "connected" or callStatus == "ringing" or callStatus == "dialing"
	local onHomeApp = normalizeApp(snapshot and snapshot.activeApp) == "home"
	local canShowNavButtons = showPhoneModel and not callActive and (not onHomeApp or marketRealtyOpen or passesStoreOpen)
	setPhoneNavButtonsVisible(canShowNavButtons)

	-- [CALL-DIAG] Log call state on every snapshot
	if PHONEPANELS_VERBOSE_LOGS then
		print(string.format("[CallDiag] status=%s startedAt=%s elapsedSeconds=%s startCallPanel=%s connectedCallFrame=%s",
			tostring(callStatus),
			tostring(callInfo and callInfo.startedAt),
			tostring(callInfo and callInfo.elapsedSeconds),
			tostring(startCallPanel ~= nil),
			tostring(connectedCallFrame ~= nil)
		))
	end
	local activeCallUserId  = callInfo and callInfo.withUserId or nil
	local activeTargetUserId = activeCallUserId or selectedContactUserId
	local activeContact     = getContactFromSnapshot(snapshot, activeTargetUserId)
	local displayName       = (activeContact and activeContact.displayName)
		or selectedContactDisplayName
		or (activeTargetUserId and ("User " .. tostring(activeTargetUserId)))
		or "No Contact"
	local phoneAppOpen = normalizeApp(snapshot and snapshot.activeApp) == "phone"
	if callActive and not phoneAppOpen then
		phoneAppOpen = true
		if phoneGui and not phoneGui.Enabled then phoneGui.Enabled = true end
	end

	if callsPanel and callsPanel:IsA("GuiObject") then
		callsPanel.Visible = phoneAppOpen and callStatus == "idle"
	end
	if not (callsPanel and callsPanel.Visible) then blockDialogOpen = false end

	if makeCallFrame and makeCallFrame:IsA("GuiObject") then
		makeCallFrame.Visible = callsPanel and callsPanel.Visible and callsSubviewMode ~= "inout" and not blockDialogOpen
	end

	if inOutCallsFrame and inOutCallsFrame:IsA("GuiObject") then
		inOutCallsFrame.Visible = callsPanel and callsPanel.Visible and callsSubviewMode == "inout"
		local allBtn    = inOutCallsFrame:FindFirstChild("All")
		local latestBtn = inOutCallsFrame:FindFirstChild("Latest")
		if allBtn    then connectButton(allBtn,    function() inOutCallsFilter = "all";    inOutCallsDirty = true; buildInOutCallsList(currentSnapshot or snapshot) end) end
		if latestBtn then connectButton(latestBtn, function() inOutCallsFilter = "latest"; inOutCallsDirty = true; buildInOutCallsList(currentSnapshot or snapshot) end) end
		if inOutCallsFrame.Visible then inOutCallsDirty = true; buildInOutCallsList(snapshot) end
	end

	if startCallPanel and startCallPanel:IsA("GuiObject") then
		startCallPanel.Visible = phoneAppOpen and callStatus ~= "idle"
	end

	if makeCallFrame and makeCallFrame:IsA("GuiObject") then
		setIdentityOnFrame(makeCallFrame, activeTargetUserId, displayName)
		local titleLabel  = makeCallFrame:FindFirstChild("Title")
		local blockButton = makeCallFrame:FindFirstChild("Block")
		local callButton  = makeCallFrame:FindFirstChild("Call")
		local messageButton = makeCallFrame:FindFirstChild("Message")

		if blockButton then
			if isValidUserId(activeTargetUserId) then
				blockButton:SetAttribute("UserId", activeTargetUserId)
			end
			connectButton(blockButton, function()
				blockDialogOpen = true
				if currentSnapshot then applyPhoneCommunicationState(currentSnapshot) end
			end)
			if blockButton:IsA("TextButton") then
				local blocked = activeContact and activeContact.isBlockedByMe == true
				blockButton.Text = blocked and "Unblock" or "Block"
			end
		end
		if callButton then
			if isValidUserId(activeTargetUserId) then
				callButton:SetAttribute("UserId", activeTargetUserId)
			end
			connectButton(callButton, function()
				if not (makeCallFrame and makeCallFrame.Visible) then return end
				local targetUserId = getActionButtonTargetUserId(callButton)
				if not targetUserId then warn("[PhonePanels] Select a contact before starting a call"); return end
				selectedContactUserId      = targetUserId
				selectedContactDisplayName = getContactDisplayName(targetUserId)
				callsSubviewMode           = "makecall"
				openApp("phone")
				fireAction("StartCall", { targetUserId = targetUserId })
			end)
		end
		if messageButton then
			if isValidUserId(activeTargetUserId) then
				messageButton:SetAttribute("UserId", activeTargetUserId)
			end
			connectButton(messageButton, function()
				if not (makeCallFrame and makeCallFrame.Visible) then return end
				local targetUserId = getActionButtonTargetUserId(messageButton)
				if not targetUserId then warn("[PhonePanels] Select a contact before opening messenger"); return end
				selectedContactUserId      = targetUserId
				selectedContactDisplayName = getContactDisplayName(targetUserId)
				callsSubviewMode           = "makecall"
				fireAction("OpenConversation", { targetUserId = targetUserId })
				openApp("messenger")
				setTaggedGuiVisible(TAG_PROFILE_GUI, false)
				setTaggedGuiVisible(TAG_SETTINGS_GUI, false)
				setTaggedGuiVisible(TAG_MESSENGER_GUI, true)
			end)
		end
		if titleLabel and titleLabel:IsA("TextLabel") then
			local caps = snapshot and snapshot.capabilities or nil
			titleLabel.Text = (caps and caps.canUseVoiceCalls == false) and "Calls Locked" or "Make Call"
		end
	end

	if blockUserFrame and blockUserFrame:IsA("GuiObject") then
		blockUserFrame.Visible = callsPanel and callsPanel.Visible and callsSubviewMode ~= "inout" and blockDialogOpen
		setIdentityOnFrame(blockUserFrame, activeTargetUserId, displayName)
		local yesButton = blockUserFrame:FindFirstChild("Yes")
		local noButton  = blockUserFrame:FindFirstChild("No")
		if noButton then
			connectButton(noButton, function()
				local targetUserId = getCurrentCallTargetUserId()
				if targetUserId then
					local targetContact = getContactFromSnapshot(currentSnapshot or snapshot, targetUserId)
					if targetContact and targetContact.isBlockedByMe then
						selectedContactUserId = targetUserId
						fireAction("ToggleBlockUser", { targetUserId = targetUserId })
					end
				end
				blockDialogOpen = false
			end)
		end
		if yesButton then
			connectButton(yesButton, function()
				local targetUserId = getCurrentCallTargetUserId()
				if targetUserId then
					local targetContact = getContactFromSnapshot(currentSnapshot or snapshot, targetUserId)
					local blockedByMe = targetContact and targetContact.isBlockedByMe == true
					selectedContactUserId = targetUserId
					if not blockedByMe then fireAction("ToggleBlockUser", { targetUserId = targetUserId }) end
				end
				blockDialogOpen = false
			end)
		end
	end

	if callingFrame and callingFrame:IsA("GuiObject") then
		setIdentityOnFrame(callingFrame, activeCallUserId, displayName)
		local statusText = callStatus == "ringing" and callInfo and callInfo.direction == "incoming" and "Incoming Call"
			or callStatus == "dialing" and "Calling..."
			or callStatus == "connected" and "In Call"
			or "Calling"
		applyCallFrameDisplay(callingFrame, statusText, displayName, formatElapsed(callInfo and callInfo.elapsedSeconds or 0))
		callingFrame.Visible = callStatus == "dialing" or callStatus == "ringing"
	end

	if connectedCallFrame and connectedCallFrame:IsA("GuiObject") then
		setIdentityOnFrame(connectedCallFrame, activeCallUserId, displayName)
		local connectedLabel  = connectedCallFrame:FindFirstChild("Connected")
		local callingYouLabel = connectedCallFrame:FindFirstChild("Usersiscallingyou")
		local timeOnCall      = connectedCallFrame:FindFirstChild("TimeOnCall")
		-- [CALL-DIAG] Log what children were found
		if PHONEPANELS_VERBOSE_LOGS then
			print(string.format("[CallDiag] connectedCallFrame children — Connected=%s Usersiscallingyou=%s TimeOnCall=%s",
				tostring(connectedLabel ~= nil),
				tostring(callingYouLabel ~= nil),
				tostring(timeOnCall ~= nil)
			))
		end
		applyCallFrameDisplay(connectedCallFrame, "Connected", displayName, formatElapsed(callInfo and callInfo.elapsedSeconds or 0))
		if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CallDiag] connectedCallFrame.Visible=%s (callStatus=%s)", tostring(callStatus == "connected"), tostring(callStatus))) end
		connectedCallFrame.Visible = callStatus == "connected"
	else
		if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CallDiag] connectedCallFrame NOT FOUND — startCallPanel=%s", tostring(startCallPanel ~= nil))) end
		if startCallPanel then
			local childNames = {}
			for _, c in ipairs(startCallPanel:GetChildren()) do table.insert(childNames, c.Name) end
			if PHONEPANELS_VERBOSE_LOGS then print("[CallDiag] startCallPanel children: " .. table.concat(childNames, ", ")) end
		end
	end

	for _, startButton in ipairs(CollectionService:GetTagged("StartCallButton")) do
		if startButton:IsDescendantOf(playerGui) then
			if makeCallFrame and startButton:IsDescendantOf(makeCallFrame) then
				continue
			end
			connectButton(startButton, function()
				local snap = currentSnapshot
				if normalizeApp(snap and snap.activeApp) ~= "phone" then
					return
				end
				if startButton:IsA("GuiObject") and not startButton.Visible then
					return
				end
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CallDiag] StartCallButton clicked — selectedContactUserId=%s", tostring(selectedContactUserId))) end
				local targetUserId = getActionButtonTargetUserId(startButton)
				if not isValidUserId(targetUserId) then warn("[PhonePanels] Select a valid contact first"); return end
				selectedContactUserId = targetUserId
				selectedContactDisplayName = getContactDisplayName(targetUserId)
				openApp("phone")
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CallDiag] Firing StartCall action for userId=%s", tostring(targetUserId))) end
				fireAction("StartCall", { targetUserId = targetUserId })
			end)
		end
	end

	local function bindByNames(root, names, action)
		if not root then return end
		for _, n in ipairs(names) do
			local btn = findFirstDescendantByName(root, n)
			if btn and (btn:IsA("GuiButton") or btn:IsA("GuiObject")) then connectButton(btn, action) end
		end
	end
	bindByNames(callingFrame,       { "Answer", "Accept", "Pickup", "PickUp" }, function()
		if PHONEPANELS_VERBOSE_LOGS then print("[CallDiag] AcceptCall button clicked — firing AcceptCall action") end
		playAction("phone.acceptCall")
		fireAction("AcceptCall")
	end)
	bindByNames(callingFrame,       { "Decline", "Hangup", "EndCall", "Cancel" }, function() playAction("phone.declineCall"); fireAction("EndCall") end)
	bindByNames(connectedCallFrame, { "Decline", "Hangup", "EndCall", "Cancel" }, function() playAction("phone.declineCall"); fireAction("EndCall") end)

	-- Messenger panel
	local messengerPanel = phoneModelFrame:FindFirstChild("Messenger")
	if messengerPanel then
		hideMessengerTemplates(messengerPanel)
		local activeConversationUserId = selectedContactUserId
		if not isValidUserId(activeConversationUserId) then
			activeConversationUserId = snapshot.activeConversationUserId
		end
		if not isValidUserId(activeConversationUserId) then
			if activeConversationUserId ~= nil then
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] Ignoring invalid activeConversationUserId=%s", tostring(activeConversationUserId))) end
			end
			activeConversationUserId = nil
		end

		if snapshot.activeConversationUserId == activeConversationUserId then
			lastOpenConversationRequestUserId = nil
		elseif activeConversationUserId and snapshot.activeConversationUserId ~= activeConversationUserId then
			if lastOpenConversationRequestUserId ~= activeConversationUserId then
				lastOpenConversationRequestUserId = activeConversationUserId
				fireAction("OpenConversation", { targetUserId = activeConversationUserId })
			end
		end

		if activeConversationUserId then
			local contact = getContactFromSnapshot(snapshot, activeConversationUserId)
			setIdentityOnFrame(messengerPanel, activeConversationUserId, contact and contact.displayName or "Conversation")
		end

		renderMessengerThread(messengerPanel, snapshot, activeConversationUserId)

		local inputBox = findFirstDescendantByName(messengerPanel, "InputText")
			or findFirstDescendantByName(messengerPanel, "MessageInput")
			or findFirstDescendantByName(messengerPanel, "ChatInput")
			or findFirstDescendantByName(messengerPanel, "Input")
			or messengerPanel:FindFirstChildWhichIsA("TextBox", true)
		local sendButton = findFirstDescendantByName(messengerPanel, "Send")
			or messengerPanel:FindFirstChild("Messenger")
			or findFirstDescendantByName(messengerPanel, "SendButton")

		if inputBox and inputBox:IsA("TextBox") and sendButton and sendButton:IsA("GuiObject") then
			local function doSend()
				local targetUserId = getCurrentMessengerTargetUserId(messengerPanel)
				local text = inputBox.Text
				if not isValidUserId(targetUserId) or typeof(text) ~= "string" or text == "" then return end
				fireAction("SendMessage", { targetUserId = targetUserId, text = text })
				inputBox.Text = ""
				if consoleKeyGui and consoleKeyGui.Enabled then
					consoleKeyGui.Enabled = false
					if consoleKeyPreview then consoleKeyPreview.Text = "" end
				end
			end

			connectButton(sendButton, function()
				doSend()
			end)

			if not textBoxSendConns[inputBox] then
				local conn = inputBox.FocusLost:Connect(function(enterPressed)
					if enterPressed then doSend() end
				end)
				textBoxSendConns[inputBox] = conn
				inputBox.Destroying:Connect(function()
					local c = textBoxSendConns[inputBox]
					if c then c:Disconnect(); textBoxSendConns[inputBox] = nil end
				end)
			end
		end
	end
end


-- ── Phone roster dirty tracking ───────────────────────────────────────────────
local function markPhoneRosterDirty()
	contactsDirty = true
	messagesDirty = true
	inOutCallsDirty = true
	if currentSnapshot and currentSnapshot.isOpen == true
	then
		local activeApp = string.lower(tostring(currentSnapshot.activeApp or ""))
		if activeApp == "contacts" then
			buildContactsList()
		elseif activeApp == "messenger" then
			buildMessagesList()
		elseif activeApp == "phone" then
			buildInOutCallsList(currentSnapshot)
		end
	end
end

Players.PlayerAdded:Connect(markPhoneRosterDirty)
Players.PlayerRemoving:Connect(markPhoneRosterDirty)

-- ── Snapshot handler ──────────────────────────────────────────────────────────
local function onSnapshot(snapshot)
	if typeof(snapshot) ~= "table" then return end
	if not isValidUserId(snapshot.activeConversationUserId) then
		snapshot.activeConversationUserId = nil
	end
	if not isValidUserId(selectedContactUserId) then
		selectedContactUserId = nil
	end
	currentSnapshot = snapshot

	-- Drive list builders
	if snapshot.isOpen == true then
		local app = string.lower(tostring(snapshot.activeApp or ""))
		if app == "profile" then updateProfilePanel(snapshot) end
		if app == "messenger" then
			local messagesKey = computeMessagesSnapshotKey(snapshot)
			if messagesDirty or messagesKey ~= lastMessagesSnapshotKey then
				lastMessagesSnapshotKey = messagesKey
				buildMessagesList()
			end
		end
	end

	applyPhoneCommunicationState(snapshot)
end

updatedRemote.OnClientEvent:Connect(onSnapshot)

-- ── Live call timer ───────────────────────────────────────────────────────────
do
	local lastTickSecond = -1
	local timerLoggedNoFrame = false
	RunService.Heartbeat:Connect(function()
		local snap = currentSnapshot
		if not snap then return end
		local call = snap.call
		if type(call) ~= "table" or call.status ~= "connected" then
			if lastTickSecond ~= -1 then
				print("[CallTimer] Call no longer connected, stopping ticker")
			end
			lastTickSecond = -1
			timerLoggedNoFrame = false
			return
		end
		local startedAt = tonumber(call.startedAt) or 0
		if startedAt <= 0 then
			if lastTickSecond == -1 then print("[CallTimer] Connected but startedAt=0, cannot tick") end
			return
		end
		local elapsed = math.max(0, os.time() - startedAt)
		local thisSec = elapsed
		if thisSec == lastTickSecond then return end
		lastTickSecond = thisSec
		-- Update the TimeOnCall label in ConnectedCall frame
		if phoneModelFrame then
			local startCallPanel = phoneModelFrame:FindFirstChild("StartCall")
			local connectedFrame = startCallPanel and startCallPanel:FindFirstChild("ConnectedCall")
			local lbl = connectedFrame and connectedFrame:FindFirstChild("TimeOnCall")
			if lbl and lbl:IsA("TextLabel") then
				timerLoggedNoFrame = false
				lbl.Text = formatElapsed(elapsed)
				if elapsed <= 2 then
					print(string.format("[CallTimer] Ticking — elapsed=%ds label found, text set to '%s'", elapsed, lbl.Text))
				end
			else
				if not timerLoggedNoFrame then
					timerLoggedNoFrame = true
					print(string.format("[CallTimer] WARN: Cannot update timer — startCallPanel=%s connectedFrame=%s TimeOnCall=%s",
						tostring(startCallPanel ~= nil),
						tostring(connectedFrame ~= nil),
						tostring(lbl ~= nil)
					))
					if connectedFrame then
						local names = {}
						for _, c in ipairs(connectedFrame:GetChildren()) do table.insert(names, c.Name .. "(" .. c.ClassName .. ")") end
						print("[CallTimer] ConnectedCall children: " .. table.concat(names, ", "))
					end
				end
			end
		else
			if not timerLoggedNoFrame then
				timerLoggedNoFrame = true
				print("[CallTimer] WARN: phoneModelFrame is nil — Bootstrap not finished yet?")
			end
		end
	end)
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, gamePassId, wasPurchased)
	if player ~= localPlayer or not wasPurchased then return end
	if currentSnapshot
		and currentSnapshot.settings
		and tonumber(currentSnapshot.settings.verificationGamePassId) == gamePassId
	then
		fireAction("RequestVerificationRefresh")
	end
end)

-- ── Bootstrap ─────────────────────────────────────────────────────────────────
task.spawn(function()
	if not localPlayer.Character then
		localPlayer.CharacterAdded:Wait()
	end
	task.wait()

	phoneGui = playerGui:WaitForChild("PhoneGUI")
	phoneGui:SetAttribute("NoGuiSounds", true)
	local rootFrame = phoneGui:WaitForChild("Frame")
	local model     = rootFrame:WaitForChild("PhoneModel")
	phoneModelFrame = model

	rebuildClockLabelCache()
	model.DescendantAdded:Connect(function(desc)
		if desc.Name == "Time" and isClockTextGui(desc) then
			table.insert(clockLabelCache, desc)
			if lastClockText ~= nil then
				desc.Text = lastClockText
			end
			desc.TextColor3 = currentClockTextColor
		end
	end)

	initContactsPanel(model)
	initProfilePanel(model)
	initMessagesPanel(model)
	initInOutCallsPanel(model)

	-- ── Wire Home/Back/Close buttons inside all phone panels ──────────────────
	local PANEL_NAMES = { "Home","Profile","Messages","Messenger","Settings","Map","Calls","StartCall","Phone","Calling","BlockUser" }
	for _, panelName in ipairs(PANEL_NAMES) do
		local panel = model:FindFirstChild(panelName)
		if not panel then continue end
		for _, bname in ipairs({ "Back", "BackButton", "GoBack" }) do
			local btn = panel:FindFirstChild(bname) or findFirstDescendantByName(panel, bname)
			if btn and (btn:IsA("GuiButton") or btn:IsA("GuiObject")) then
				connectButton(btn, goPhoneBack)
			end
		end
		for _, hname in ipairs({ "HomeButton", "GoHome" }) do
			local btn = panel:FindFirstChild(hname) or findFirstDescendantByName(panel, hname)
			if btn and (btn:IsA("GuiButton") or btn:IsA("GuiObject")) then
				connectButton(btn, goPhoneHome)
			end
		end
	end

	-- ── App grid buttons ──────────────────────────────────────────────────────
	local appGrid = model:FindFirstChild("Frame") or model
	local homeBtn = appGrid:FindFirstChild("Home")
	if homeBtn and (homeBtn:IsA("TextButton") or homeBtn:IsA("ImageButton")) then
		homeBtn.MouseButton1Click:Connect(goPhoneHome)
	end
	for buttonName, appId in pairs(APP_BUTTON_MAP) do
		local btn = appGrid:FindFirstChild(buttonName)
		if btn and (btn:IsA("TextButton") or btn:IsA("ImageButton")) then
			local capturedId = appId
			btn.MouseButton1Click:Connect(function() openApp(capturedId) end)
		end
	end

	-- ── Tagged phone button wiring ────────────────────────────────────────────
	local function wire(tag, callback)
		for _, instance in ipairs(CollectionService:GetTagged(tag)) do
			if instance:IsDescendantOf(playerGui) then connectButton(instance, callback) end
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
			if instance:IsDescendantOf(playerGui) then connectButton(instance, callback) end
		end)
	end

	local function wireAnyTaggedGuiButton(tag, callback)
		if tag == "RealtyMarket" or tag == "SettingsGUIButton" then
			return
		end
		local count = 0
		for _, instance in ipairs(CollectionService:GetTagged(tag)) do
			if instance:IsA("GuiObject") and instance:IsDescendantOf(playerGui) then
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Wiring existing button tag=%s instance=%s", tag, instance:GetFullName())) end
				connectButton(instance, callback)
				count += 1
			end
		end
		if count == 0 then
			if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] WARNING: no existing buttons found for tag=%s", tag)) end
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
			if instance:IsA("GuiObject") and instance:IsDescendantOf(playerGui) then
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Wiring new button tag=%s instance=%s", tag, instance:GetFullName())) end
				connectButton(instance, callback)
			end
		end)
	end

	wire(TAG_CONTACTS_BUTTON, function() openApp("profile") end)
	wire(TAG_MESSENGER_BUTTON, function()
		if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] MessengerButton clicked -> clearing active conversation and opening MessagesGUI list") end
		selectedContactUserId = nil
		selectedContactDisplayName = nil
		if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] Firing ClearConversation from MessengerButton") end
		fireAction("ClearConversation")
		setTaggedGuiVisible(TAG_MESSAGES_GUI, true)
		setTaggedGuiVisible(TAG_MESSENGER_GUI, false)
		if PHONEPANELS_VERBOSE_LOGS then print("[MessengerDiag] Opening app 'messenger' from MessengerButton") end
		openApp("messenger")
	end)
	wire(TAG_SETTINGS_BUTTON, function() openApp("settings") end)
	local function openRealtyPanelFromPhone()
		marketRealtyOpen = true
		openApp("home", { preserveRealty = true })
		if currentSnapshot then applyPhoneCommunicationState(currentSnapshot) end
	end

	wire(TAG_MARKET_HOME_BUTTON, openRealtyPanelFromPhone)
	wire(TAG_REALTY_MARKET_BUTTON, openRealtyPanelFromPhone)
	local function openStorePanelFromPhone()
		marketRealtyOpen = false
		passesStoreOpen = true
		renderStore()
		openApp("home", { preserveStore = true })
		if currentSnapshot then applyPhoneCommunicationState(currentSnapshot) end
	end
	wire(TAG_STORE_BUTTON, openStorePanelFromPhone)
	do
		local prefix = GamePassConfig.AttributePrefix or "GP_"
		for passKey in pairs(GamePassConfig.Passes) do
			localPlayer:GetAttributeChangedSignal(prefix .. passKey):Connect(function()
				if passesStoreOpen then renderStore() end
			end)
		end
	end
	wire(TAG_MAP_GUI_BUTTON, function() openApp("map") end)
	wire(TAG_INOUTCALLS_BUTTON, function()
		callsSubviewMode = "inout"
		openApp("phone")
	end)
	-- GoToMessenger needs UserId attribute per-instance; handled via GetInstanceAddedSignal below
	for _, instance in ipairs(CollectionService:GetTagged(TAG_GOTO_MESSENGER_BUTTON)) do
		if instance:IsDescendantOf(playerGui) then
			local capturedInst = instance
			connectButton(instance, function()
				local uid = resolveGoToMessengerTarget(capturedInst)
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] GoToMessenger clicked (existing tag instance) -> resolved UserId=%s", tostring(uid))) end
				openMessengerForTarget(typeof(uid) == "number" and uid or nil)
			end)
		end
	end
	CollectionService:GetInstanceAddedSignal(TAG_GOTO_MESSENGER_BUTTON):Connect(function(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			local uid = resolveGoToMessengerTarget(instance)
			if PHONEPANELS_VERBOSE_LOGS then print(string.format("[MessengerDiag] GoToMessenger clicked (new tag instance) -> resolved UserId=%s", tostring(uid))) end
			openMessengerForTarget(typeof(uid) == "number" and uid or nil)
		end)
	end)

	wire(TAG_PHONE_BACK_BUTTON,  goPhoneBack)
	wire(TAG_PHONE_HOME_BUTTON,  goPhoneHome)
	wire(TAG_CLOSE_PHONE_BUTTON, function() playAction("phone.close"); fireAction("ClosePhone") end)
	wire(TAG_CLOSE_PHONE_GUI,    function() playAction("phone.close"); fireAction("ClosePhone") end)

	-- ── RealtyMarket button → show/hide tagged Realty GUI ────────────────────
	local function setAnyTaggedUiVisible(tag: string, visible: boolean)
		local count = 0
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			if not inst:IsDescendantOf(playerGui) then
				continue
			end
			if inst:IsA("ScreenGui") then
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Setting ScreenGui tag=%s instance=%s visible=%s", tag, inst:GetFullName(), tostring(visible))) end
				inst.Enabled = visible
				count += 1
			elseif inst:IsA("LayerCollector") then
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Setting LayerCollector tag=%s instance=%s visible=%s", tag, inst:GetFullName(), tostring(visible))) end
				inst.Enabled = visible
				count += 1
			elseif inst:IsA("GuiObject") then
				if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Setting GuiObject tag=%s instance=%s visible=%s", tag, inst:GetFullName(), tostring(visible))) end
				inst.Visible = visible
				count += 1
			end
		end
		if count == 0 then
			if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] WARNING: no PlayerGui instances found with tag=%s", tag)) end
		end
	end

	local function anyTaggedUiVisible(tag: string): boolean
		local foundInstances = {}
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			if not inst:IsDescendantOf(playerGui) then
				continue
			end
			if inst:IsA("ScreenGui") or inst:IsA("LayerCollector") then
				if inst.Enabled then
					if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Found visible instance tag=%s name=%s (Enabled=true)", tag, inst:GetFullName())) end
					return true
				end
			elseif inst:IsA("GuiObject") then
				if inst.Visible then
					if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] Found visible instance tag=%s name=%s (Visible=true)", tag, inst:GetFullName())) end
					return true
				end
			end
			table.insert(foundInstances, { name = inst:GetFullName(), class = inst.ClassName })
		end
		if PHONEPANELS_VERBOSE_LOGS then
			print(string.format("[CustomUIButton] No visible instances for tag=%s (found %d in PlayerGui)", tag, #foundInstances))
			for _, info in ipairs(foundInstances) do
				print(string.format("  -> %s (%s)", info.name, info.class))
			end
		end
		return false
	end

	-- ── SettingsGUIButton → show/hide tagged FolderSettingsGUI ───────────────
	wireAnyTaggedGuiButton("SettingsGUIButton", function()
		if PHONEPANELS_VERBOSE_LOGS then print("[CustomUIButton] SettingsGUIButton CLICKED") end
		local anyVisible = anyTaggedUiVisible("FolderSettingsGUI")
		if PHONEPANELS_VERBOSE_LOGS then print(string.format("[CustomUIButton] SettingsGUI toggle: anyVisible=%s -> setting to %s", tostring(anyVisible), tostring(not anyVisible))) end
		setAnyTaggedUiVisible("FolderSettingsGUI", not anyVisible)
	end)

	-- Ensure any Gui named "BackButton" under PhoneGUI is wired to goPhoneBack
	if phoneGui and phoneGui:IsA("ScreenGui") then
		for _, desc in ipairs(phoneGui:GetDescendants()) do
			if desc.Name == "BackButton" and (desc:IsA("GuiButton") or desc:IsA("GuiObject")) then
				connectButton(desc, goPhoneBack)
			end
		end
		phoneGui.DescendantAdded:Connect(function(desc)
			if desc.Name == "BackButton" and (desc:IsA("GuiButton") or desc:IsA("GuiObject")) then
				connectButton(desc, goPhoneBack)
			end
		end)

		-- Also wire Home/GoHome buttons under PhoneGUI
		for _, desc in ipairs(phoneGui:GetDescendants()) do
			if (desc.Name == "HomeButton" or desc.Name == "GoHome") and (desc:IsA("GuiButton") or desc:IsA("GuiObject")) then
				connectButton(desc, goPhoneHome)
			end
		end
		phoneGui.DescendantAdded:Connect(function(desc)
			if (desc.Name == "HomeButton" or desc.Name == "GoHome") and (desc:IsA("GuiButton") or desc:IsA("GuiObject")) then
				connectButton(desc, goPhoneHome)
			end
		end)
	end

	-- Generic fallback: close buttons on non-phone UI trees should hide their nearest UI root.
	local CLOSE_BUTTON_NAMES = { Close=true, CloseButton=true, Exit=true, X=true }
	local function isPhoneTaggedCloseButton(inst: Instance): boolean
		return CollectionService:HasTag(inst, TAG_CLOSE_PHONE_BUTTON)
			or CollectionService:HasTag(inst, TAG_CLOSE_PHONE_GUI)
	end
	local function closeNearestNonPhoneUi(buttonInst: Instance)
		if phoneGui and buttonInst:IsDescendantOf(phoneGui) then return end
		local uiObject = buttonInst:FindFirstAncestorWhichIsA("GuiObject")
		while uiObject and uiObject.Parent do
			local parent = uiObject.Parent
			if parent:IsA("ScreenGui") or parent:IsA("BillboardGui") or parent:IsA("SurfaceGui") then
				if parent:IsA("ScreenGui") then
					parent.Enabled = false
				else
					parent.Enabled = false
				end
				return
			end
			uiObject = parent:IsA("GuiObject") and parent or nil
		end
		local fallback = buttonInst:FindFirstAncestorWhichIsA("GuiObject")
		if fallback then fallback.Visible = false end
	end
	for _, desc in ipairs(playerGui:GetDescendants()) do
		if (desc:IsA("GuiButton") or desc:IsA("GuiObject"))
			and CLOSE_BUTTON_NAMES[desc.Name]
			and not isPhoneTaggedCloseButton(desc)
		then
			connectButton(desc, function() closeNearestNonPhoneUi(desc) end)
		end
	end
	playerGui.DescendantAdded:Connect(function(desc)
		if (desc:IsA("GuiButton") or desc:IsA("GuiObject"))
			and CLOSE_BUTTON_NAMES[desc.Name]
			and not isPhoneTaggedCloseButton(desc)
		then
			connectButton(desc, function() closeNearestNonPhoneUi(desc) end)
		end
	end)

	-- ── Initial snapshot ──────────────────────────────────────────────────────
	local ok, snapshot = pcall(function() return getSnapshotRemote:InvokeServer() end)
	if ok and typeof(snapshot) == "table" then
		onSnapshot(snapshot)
	end

	print(string.format("[PhonePanels] Ready v2-nav-time-fix path=%s", script:GetFullName()))
end)
