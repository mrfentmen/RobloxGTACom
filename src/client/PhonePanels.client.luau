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

local PhoneRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneRemotes"))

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
local TAG_CONTACTS_GUI          = "ContactsGUI"
local TAG_MESSENGER_BUTTON      = "MessengerButton"
local TAG_MESSENGER_GUI         = "MessengerGUI"
local TAG_SETTINGS_BUTTON       = "SettingsButton"
local TAG_SETTINGS_GUI          = "SettingsGUI"
local TAG_MARKET_HOME_BUTTON    = "MarketHome"
local TAG_REALTY_GUI            = "RealtyGUI"
local TAG_MAP_GUI_BUTTON        = "MapGUIButton"
local TAG_INOUTCALLS_BUTTON     = "InOutCallsButton"
local TAG_GOTO_MESSENGER_BUTTON = "GoToMessenger"
local TAG_PHONE_BACK_BUTTON     = "PhoneBackButton"
local TAG_PHONE_HOME_BUTTON     = "PhoneHomeButton"
local TAG_CLOSE_PHONE_BUTTON    = "ClosePhoneButton"
local TAG_CLOSE_PHONE_GUI       = "ClosePhoneGUI"

local APP_BUTTON_MAP = {
	Contacts  = "contacts",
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
local pendingSettings                 = { blockCalls = nil, blockMessages = nil }
local contactsDirty                   = true
local contactsFilter                  = "all"
local messagesDirty                   = true
local messagesFilter                  = "all"
local inOutCallsDirty                 = true
local inOutCallsFilter                = "all"
local lastUnreadTotal                 = 0
local messageNotificationToken        = 0
local isConsole                       = GuiService:IsTenFootInterface()
local taggedButtonConnections         = setmetatable({}, { __mode = "k" })
local textBoxSendConns                = setmetatable({}, { __mode = "k" })
local textBoxFocusConns               = setmetatable({}, { __mode = "k" })
local contactsScrollFrame             = nil
local contactsTemplate                = nil
local messagesScrollFrame             = nil
local messagesTemplate                = nil
local inOutCallsScrollFrame           = nil
local inOutCallsTemplate              = nil

-- forward declarations
local buildContactsList
local buildMessagesList
local buildInOutCallsList
local applyPhoneCommunicationState
local openMessengerForTarget

-- ── Utility helpers ───────────────────────────────────────────────────────────
local function fireAction(action, extra)
	local payload = extra or {}
	payload.action = action
	actionRemote:FireServer(payload)
end

local function normalizeApp(appId)
	return string.lower(tostring(appId or "home"))
end

local function openApp(appId)
	marketRealtyOpen = false
	fireAction("OpenApp", { appId = normalizeApp(appId) })
end

local function goPhoneHome()
	marketRealtyOpen = false
	fireAction("ReturnHome")
end

local function goPhoneBack()
	marketRealtyOpen = false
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

local function setTaggedGuiVisible(tagName, visible)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(playerGui) then
			setGuiVisible(tagged, visible)
		end
	end
end

local function connectButton(instance, callback)
	if not instance or taggedButtonConnections[instance] then return end
	local connection
	if instance:IsA("GuiButton") then
		connection = instance.Activated:Connect(callback)
	elseif instance:IsA("GuiObject") then
		instance.Active = true
		connection = instance.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				callback()
			end
		end)
	end
	if not connection then return end
	taggedButtonConnections[instance] = connection
	instance.Destroying:Connect(function()
		local c = taggedButtonConnections[instance]
		if c then c:Disconnect(); taggedButtonConnections[instance] = nil end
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
	if toggleButton:IsA("GuiButton") then toggleButton.AutoButtonColor = false end
	toggleButton.BackgroundColor3    = enabled and onColor or offColor
	toggleButton.BackgroundTransparency = lockTint
	local stroke = toggleButton:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color        = enabled and Color3.fromRGB(40, 140, 62) or Color3.fromRGB(86, 91, 102)
		stroke.Transparency = lockTint
	end
	local handle = toggleButton:FindFirstChild("ToggleHandle")
	if handle and handle:IsA("GuiObject") then
		handle.AnchorPoint           = Vector2.new(0.5, 0.5)
		handle.Position              = enabled and UDim2.new(0.77, 0, 0.5, 0) or UDim2.new(0.23, 0, 0.5, 0)
		handle.BackgroundColor3      = Color3.fromRGB(242, 244, 248)
		handle.BackgroundTransparency = lockTint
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
		if contact.userId == userId then return contact end
	end
	return nil
end

local function getContactDisplayName(userId)
	local contact = getContactFromSnapshot(currentSnapshot, userId)
	if contact then return contact.displayName or contact.name or ("User " .. tostring(userId)) end
	return "User " .. tostring(userId)
end

local function getCurrentCallTargetUserId()
	local snap = currentSnapshot
	if typeof(selectedContactUserId) == "number" then return selectedContactUserId end
	if typeof(snap) == "table" then
		if typeof(snap.call) == "table" and typeof(snap.call.withUserId) == "number" then
			return snap.call.withUserId
		end
		if typeof(snap.activeConversationUserId) == "number" then
			return snap.activeConversationUserId
		end
	end
	return nil
end

local function setIdentityOnFrame(frame, userId, fallbackName)
	if not frame then return end
	local nameLabel = findFirstDescendantByName(frame, "UserName")
	if nameLabel and nameLabel:IsA("TextLabel") then
		nameLabel.Text = fallbackName or ("User " .. tostring(userId or ""))
	end
	local pfp = findFirstDescendantByName(frame, "PFP")
	if pfp and (pfp:IsA("ImageLabel") or pfp:IsA("ImageButton")) and typeof(userId) == "number" then
		local captured = pfp
		task.spawn(function()
			local ok, thumb = pcall(function()
				return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
			end)
			if ok and thumb then captured.Image = thumb end
		end)
	end
end

-- ── Panel initialisation ──────────────────────────────────────────────────────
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

buildContactsList = function()
	if not contactsScrollFrame or not contactsTemplate then return end
	clearListExcept(contactsScrollFrame, contactsTemplate)

	for _, player in ipairs(Players:GetPlayers()) do
		if player == localPlayer then continue end
		if contactsFilter == "latest" then
			local hasActivity = false
			local snap = currentSnapshot
			if snap then
				for _, convo in ipairs(snap.conversations or {}) do
					if convo.otherUserId == player.UserId then hasActivity = true; break end
				end
				if not hasActivity and snap.call and snap.call.status ~= "idle" and snap.call.withUserId == player.UserId then
					hasActivity = true
				end
			end
			if not hasActivity then continue end
		end

		local entry = contactsTemplate:Clone()
		entry.Name    = "Contact_" .. player.Name
		entry.Visible = true

		if entry:IsA("TextButton") or entry:IsA("TextLabel") then
			entry.Text = player.DisplayName
		else
			local lbl = entry:FindFirstChildWhichIsA("TextLabel", true)
			if lbl then lbl.Text = player.DisplayName end
		end

		local pfpFrame = entry:FindFirstChild("PFP")
		if pfpFrame and (pfpFrame:IsA("ImageLabel") or pfpFrame:IsA("ImageButton")) then
			local captured = player
			local capturedImg = pfpFrame
			task.spawn(function()
				local ok, thumb = pcall(function()
					return Players:GetUserThumbnailAsync(captured.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
				end)
				if ok and thumb then capturedImg.Image = thumb end
			end)
		end

		if entry:IsA("GuiButton") then
			local targetUserId    = player.UserId
			local targetDispName  = player.DisplayName
			connectButton(entry, function()
				selectedContactUserId       = targetUserId
				selectedContactDisplayName  = targetDispName
				callsSubviewMode            = "makecall"
				fireAction("OpenConversation", { targetUserId = targetUserId })
				openApp("phone")
				setTaggedGuiVisible("MakeCallGUI", true)
				setTaggedGuiVisible("CallingGUI", false)
				if currentSnapshot then applyPhoneCommunicationState(currentSnapshot) end
			end)
		end

		entry.Parent = contactsScrollFrame
	end

	contactsDirty = false
end

buildMessagesList = function()
	if not messagesScrollFrame or not messagesTemplate then return end
	clearListExcept(messagesScrollFrame, messagesTemplate)

	local snapshot = currentSnapshot
	if not snapshot then messagesDirty = false; return end

	for _, summary in ipairs(snapshot.conversations or {}) do
		local unread = tonumber(summary.unread) or 0
		if messagesFilter == "latest" and unread == 0 then continue end

		local entry = messagesTemplate:Clone()
		entry.Name    = "Convo_" .. tostring(summary.otherUserId)
		entry.Visible = true

		local pfpImage = entry:FindFirstChild("ImageLabel")
		if pfpImage and (pfpImage:IsA("ImageLabel") or pfpImage:IsA("ImageButton")) and typeof(summary.otherUserId) == "number" then
			local capturedImg = pfpImage
			local capturedId  = summary.otherUserId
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

		if entry:IsA("GuiButton") then
			local targetUserId  = summary.otherUserId
			local displayName   = summary.otherDisplayName or summary.otherName or ("User " .. tostring(summary.otherUserId))
			connectButton(entry, function()
				selectedContactUserId      = targetUserId
				selectedContactDisplayName = displayName
				fireAction("OpenConversation", { targetUserId = targetUserId })
				openApp("messenger")
			end)
		end

		entry.Parent = messagesScrollFrame
	end

	messagesDirty = false
end

buildInOutCallsList = function(snapshot)
	if not inOutCallsScrollFrame or not inOutCallsTemplate then return end
	clearListExcept(inOutCallsScrollFrame, inOutCallsTemplate)

	local entries = {}
	for _, item in ipairs((snapshot and snapshot.callHistory) or {}) do
		entries[#entries + 1] = item
	end

	if inOutCallsFilter == "latest" then
		table.sort(entries, function(a, b)
			local ao = tonumber(a.order) or 0
			local bo = tonumber(b.order) or 0
			if ao ~= bo then return ao > bo end
			return (tonumber(a.sentAt) or 0) > (tonumber(b.sentAt) or 0)
		end)
	end

	for _, entryData in ipairs(entries) do
		if typeof(entryData) ~= "table" or typeof(entryData.otherUserId) ~= "number" then continue end
		local targetUserId  = entryData.otherUserId
		local displayName   = entryData.otherDisplayName or entryData.otherName or ("User " .. tostring(targetUserId))

		local row = inOutCallsTemplate:Clone()
		row.Name    = "CallRow_" .. tostring(targetUserId) .. "_" .. tostring(entryData.order or entryData.sentAt or os.clock())
		row.Visible = true
		row:SetAttribute("UserId", targetUserId)

		if row:IsA("TextButton") or row:IsA("TextLabel") then row.Text = displayName end
		local nameLabel = findFirstDescendantByName(row, "Username")
			or findFirstDescendantByName(row, "UserName")
			or row:FindFirstChildWhichIsA("TextLabel", true)
		if nameLabel and nameLabel:IsA("TextLabel") then nameLabel.Text = displayName end

		if row:IsA("GuiButton") then
			connectButton(row, function()
				selectedContactUserId      = targetUserId
				selectedContactDisplayName = getContactDisplayName(targetUserId)
				callsSubviewMode           = "makecall"
				fireAction("OpenConversation", { targetUserId = targetUserId })
				openApp("phone")
				setTaggedGuiVisible("MakeCallGUI", true)
			end)
		end

		row.Parent = inOutCallsScrollFrame
	end

	inOutCallsDirty = false
end

-- ── Messenger thread ──────────────────────────────────────────────────────────
local function renderMessengerThread(messengerPanel, snapshot, targetUserId)
	local scrolling = messengerPanel and messengerPanel:FindFirstChild("ScrollingFrame")
	if not (scrolling and scrolling:IsA("ScrollingFrame")) then return end

	local recipientTemplate = scrolling:FindFirstChild("RecipientBG")
	local senderTemplate    = scrolling:FindFirstChild("SenderBG")
	if not recipientTemplate or not senderTemplate then return end

	recipientTemplate.Visible = false
	senderTemplate.Visible    = false

	for _, child in ipairs(scrolling:GetChildren()) do
		if child ~= recipientTemplate and child ~= senderTemplate
			and not LAYOUT_CLASSES[child.ClassName]
		then
			child:Destroy()
		end
	end

	if typeof(targetUserId) ~= "number" then return end

	local selectedSummary = nil
	for _, summary in ipairs(snapshot.conversations or {}) do
		if summary.otherUserId == targetUserId then selectedSummary = summary; break end
	end
	if not selectedSummary then return end

	for _, message in ipairs(selectedSummary.messages or {}) do
		local isMine   = tonumber(message.fromUserId) == localPlayer.UserId
		local template = isMine and senderTemplate or recipientTemplate
		local bubble   = template:Clone()
		bubble.Visible = true
		bubble.Name    = (isMine and "Sender_" or "Recipient_") .. tostring(message.sentAt or os.clock())
		local textLabel = bubble:FindFirstChildWhichIsA("TextLabel", true)
		if textLabel then textLabel.Text = tostring(message.text or "") end
		bubble.Parent = scrolling
	end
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
		if answerButton  then connectButton(answerButton,  function() fireAction("AcceptCall") end) end
		if declineButton then connectButton(declineButton, function() fireAction("EndCall") end) end
	end

	local unreadTotal = 0
	for _, convo in ipairs((snapshot and snapshot.conversations) or {}) do
		unreadTotal += math.max(0, tonumber(convo.unread) or 0)
	end

	local messageFrame = notificationsRoot:FindFirstChild("Message")
	if messageFrame and messageFrame:IsA("GuiObject") then
		if unreadTotal > lastUnreadTotal then
			local senderName = "New message"
			for _, convo in ipairs((snapshot and snapshot.conversations) or {}) do
				if (tonumber(convo.unread) or 0) > 0 then
					senderName = convo.otherDisplayName or convo.otherName or senderName
					local pfp = messageFrame:FindFirstChild("PFP")
					if pfp and (pfp:IsA("ImageLabel") or pfp:IsA("ImageButton")) and typeof(convo.otherUserId) == "number" then
						local captured = pfp
						local otherUserId = convo.otherUserId
						task.spawn(function()
							local ok, thumb = pcall(function()
								return Players:GetUserThumbnailAsync(otherUserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
							end)
							if ok and thumb then captured.Image = thumb end
						end)
					end
					break
				end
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
	if typeof(targetUserId) ~= "number" then
		warn("[PhonePanels] No target user available for GoToMessenger")
		return
	end
	selectedContactUserId      = targetUserId
	selectedContactDisplayName = getContactDisplayName(targetUserId)
	fireAction("OpenConversation", { targetUserId = targetUserId })
	openApp("messenger")
	setTaggedGuiVisible(TAG_CONTACTS_GUI,  false)
	setTaggedGuiVisible(TAG_SETTINGS_GUI,  false)
	setTaggedGuiVisible(TAG_MESSENGER_GUI, true)
end

-- ── Communication state (call UI, settings, messenger) ───────────────────────
applyPhoneCommunicationState = function(snapshot)
	if not phoneModelFrame then return end

	reconcilePendingSettings(snapshot)
	updatePhoneNotifications(snapshot)
	updateMessageCountBadge(snapshot)

	-- Clock text across all phone panels
	local clockText = typeof(snapshot) == "table" and typeof(snapshot.clockText) == "string"
		and snapshot.clockText or ""
	for _, desc in ipairs(phoneModelFrame:GetDescendants()) do
		if desc.Name == "Time" and desc:IsA("TextLabel") then desc.Text = clockText end
	end

	-- Realty GUI (shown on home screen when market button was used)
	local showPhoneModel = typeof(snapshot) == "table" and snapshot.isOpen == true
	local realtyVisible = showPhoneModel and normalizeApp(snapshot.activeApp) == "home" and marketRealtyOpen
	for _, tagged in ipairs(CollectionService:GetTagged(TAG_REALTY_GUI)) do
		if tagged:IsDescendantOf(playerGui) then setGuiVisible(tagged, realtyVisible) end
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

		local toggleBlockCalls    = settingsPanel:FindFirstChild("ToggleButtonBlockCalls")
		local toggleBlockMessages = settingsPanel:FindFirstChild("ToggleButtonBlockMessages")
		local toggleVerification  = settingsPanel:FindFirstChild("ToggleButtonVerification")
		local verificationBadge   = settingsPanel:FindFirstChild("VerificationBadge")

		applyToggleVisual(toggleBlockCalls,    blockCallsEnabled,    false)
		applyToggleVisual(toggleBlockMessages, blockMessagesEnabled, false)
		applyToggleVisual(toggleVerification,  verified,            true)
		if verificationBadge and verificationBadge:IsA("GuiObject") then
			verificationBadge.Visible = verified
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

	-- Contacts + Messages All/Latest filter buttons
	local contactsPanelRef = phoneModelFrame:FindFirstChild("Contacts")
	local messagesPanelRef = phoneModelFrame:FindFirstChild("Messages")

	if contactsPanelRef then
		local allBtn    = contactsPanelRef:FindFirstChild("All")
		local latestBtn = contactsPanelRef:FindFirstChild("Latest")
		if allBtn    then connectButton(allBtn,    function() contactsFilter = "all";    contactsDirty = true; buildContactsList() end) end
		if latestBtn then connectButton(latestBtn, function() contactsFilter = "latest"; contactsDirty = true; buildContactsList() end) end
	end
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
	local activeCallUserId  = callInfo and callInfo.withUserId or nil
	local activeTargetUserId = activeCallUserId or selectedContactUserId
	local activeContact     = getContactFromSnapshot(snapshot, activeTargetUserId)
	local displayName       = (activeContact and activeContact.displayName)
		or selectedContactDisplayName
		or (activeTargetUserId and ("User " .. tostring(activeTargetUserId)))
		or "No Contact"
	local phoneAppOpen = normalizeApp(snapshot and snapshot.activeApp) == "phone"

	local callActive = callStatus == "connected" or callStatus == "ringing" or callStatus == "dialing"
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
			connectButton(callButton, function()
				local targetUserId = getCurrentCallTargetUserId()
				if not targetUserId then warn("[PhonePanels] Select a contact before starting a call"); return end
				selectedContactUserId      = targetUserId
				selectedContactDisplayName = getContactDisplayName(targetUserId)
				callsSubviewMode           = "makecall"
				openApp("phone")
				fireAction("StartCall", { targetUserId = targetUserId })
			end)
		end
		if messageButton then
			connectButton(messageButton, function()
				local targetUserId = getCurrentCallTargetUserId()
				if not targetUserId then warn("[PhonePanels] Select a contact before opening messenger"); return end
				selectedContactUserId      = targetUserId
				selectedContactDisplayName = getContactDisplayName(targetUserId)
				callsSubviewMode           = "makecall"
				fireAction("OpenConversation", { targetUserId = targetUserId })
				openApp("messenger")
				setTaggedGuiVisible(TAG_CONTACTS_GUI, false)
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
		local titleLabel      = callingFrame:FindFirstChild("Dialing") or findFirstDescendantByName(callingFrame, "Dialing")
		local callingYouLabel = callingFrame:FindFirstChild("Usersiscallingyou")
		local timeLabel       = findFirstDescendantByName(callingFrame, "Time")
		if titleLabel and titleLabel:IsA("TextLabel") then
			titleLabel.Text = callStatus == "ringing" and callInfo and callInfo.direction == "incoming" and "Incoming Call"
				or callStatus == "dialing" and "Calling..."
				or callStatus == "connected" and "In Call"
				or "Calling"
		end
		if timeLabel   and timeLabel:IsA("TextLabel")   then timeLabel.Text = formatElapsed(callInfo and callInfo.elapsedSeconds or 0) end
		if callingYouLabel and callingYouLabel:IsA("TextLabel") then callingYouLabel.Text = displayName end
		callingFrame.Visible = callStatus == "dialing" or callStatus == "ringing"
	end

	if connectedCallFrame and connectedCallFrame:IsA("GuiObject") then
		setIdentityOnFrame(connectedCallFrame, activeCallUserId, displayName)
		local connectedLabel  = connectedCallFrame:FindFirstChild("Connected")
		local callingYouLabel = connectedCallFrame:FindFirstChild("Usersiscallingyou")
		local timeOnCall      = connectedCallFrame:FindFirstChild("TimeOnCall")
		if connectedLabel  and connectedLabel:IsA("TextLabel")  then connectedLabel.Text = "Connected" end
		if callingYouLabel and callingYouLabel:IsA("TextLabel") then callingYouLabel.Text = displayName end
		if timeOnCall      and timeOnCall:IsA("TextLabel")      then timeOnCall.Text = formatElapsed(callInfo and callInfo.elapsedSeconds or 0) end
		connectedCallFrame.Visible = callStatus == "connected"
	end

	for _, startButton in ipairs(CollectionService:GetTagged("StartCallButton")) do
		if startButton:IsDescendantOf(playerGui) then
			connectButton(startButton, function()
				if not selectedContactUserId then warn("[PhonePanels] Select a contact first"); return end
				openApp("phone")
				fireAction("StartCall", { targetUserId = selectedContactUserId })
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
	bindByNames(callingFrame,       { "Answer", "Accept", "Pickup", "PickUp" }, function() fireAction("AcceptCall") end)
	bindByNames(callingFrame,       { "Decline", "Hangup", "EndCall", "Cancel" }, function() fireAction("EndCall") end)
	bindByNames(connectedCallFrame, { "Decline", "Hangup", "EndCall", "Cancel" }, function() fireAction("EndCall") end)

	-- Messenger panel
	local messengerPanel = phoneModelFrame:FindFirstChild("Messenger")
	if messengerPanel then
		local activeConversationUserId = selectedContactUserId or snapshot.activeConversationUserId
		if not activeConversationUserId then
			local firstSummary = snapshot.conversations and snapshot.conversations[1] or nil
			activeConversationUserId = firstSummary and firstSummary.otherUserId or nil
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

		if messengerPanel.Visible then
			renderMessengerThread(messengerPanel, snapshot, activeConversationUserId)
		end

		local inputBox = findFirstDescendantByName(messengerPanel, "InputText")
			or findFirstDescendantByName(messengerPanel, "MessageInput")
			or findFirstDescendantByName(messengerPanel, "ChatInput")
			or findFirstDescendantByName(messengerPanel, "Input")
			or messengerPanel:FindFirstChildWhichIsA("TextBox", true)
		local sendButton = findFirstDescendantByName(messengerPanel, "Send")
			or messengerPanel:FindFirstChild("Messenger")
			or findFirstDescendantByName(messengerPanel, "SendButton")

		if inputBox and inputBox:IsA("TextBox") and sendButton and sendButton:IsA("GuiObject") then
			if isConsole then inputBox.Selectable = false end

			local function doSend()
				local snap        = currentSnapshot
				local targetUserId = selectedContactUserId or (snap and snap.activeConversationUserId)
				local text = inputBox.Text
				if not targetUserId or typeof(text) ~= "string" or text == "" then return end
				fireAction("SendMessage", { targetUserId = targetUserId, text = text })
				inputBox.Text = ""
				if consoleKeyGui and consoleKeyGui.Enabled then
					consoleKeyGui.Enabled = false
					if consoleKeyPreview then consoleKeyPreview.Text = "" end
				end
			end

			connectButton(sendButton, function()
				if isConsole then showConsoleKeyboard(inputBox, doSend) else doSend() end
			end)

			if not textBoxSendConns[inputBox] then
				local conn = inputBox.FocusLost:Connect(function(enterPressed)
					if enterPressed and not isConsole then doSend() end
				end)
				textBoxSendConns[inputBox] = conn
				inputBox.Destroying:Connect(function()
					local c = textBoxSendConns[inputBox]
					if c then c:Disconnect(); textBoxSendConns[inputBox] = nil end
				end)
			end

			if isConsole and not textBoxFocusConns[inputBox] then
				local conn = inputBox.Focused:Connect(function()
					task.defer(function()
						if inputBox and inputBox.Parent then inputBox:ReleaseFocus(false) end
					end)
					showConsoleKeyboard(inputBox, doSend)
				end)
				textBoxFocusConns[inputBox] = conn
				inputBox.Destroying:Connect(function()
					local c = textBoxFocusConns[inputBox]
					if c then c:Disconnect(); textBoxFocusConns[inputBox] = nil end
				end)
			end
		end
	end
end

-- ── Contacts dirty tracking ───────────────────────────────────────────────────
local function markContactsDirty()
	contactsDirty = true
	if currentSnapshot and currentSnapshot.isOpen == true
		and string.lower(tostring(currentSnapshot.activeApp or "")) == "contacts"
	then
		buildContactsList()
	end
end

Players.PlayerAdded:Connect(markContactsDirty)
Players.PlayerRemoving:Connect(markContactsDirty)

-- ── Snapshot handler ──────────────────────────────────────────────────────────
local function onSnapshot(snapshot)
	if typeof(snapshot) ~= "table" then return end
	currentSnapshot = snapshot

	-- Drive list builders
	if snapshot.isOpen == true then
		local app = string.lower(tostring(snapshot.activeApp or ""))
		if app == "contacts" and contactsDirty then buildContactsList() end
		if app == "messenger" then messagesDirty = true; buildMessagesList() end
	end

	applyPhoneCommunicationState(snapshot)
end

updatedRemote.OnClientEvent:Connect(onSnapshot)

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
	local rootFrame = phoneGui:WaitForChild("Frame")
	local model     = rootFrame:WaitForChild("PhoneModel")
	phoneModelFrame = model

	initContactsPanel(model)
	initMessagesPanel(model)
	initInOutCallsPanel(model)

	-- ── Wire Home/Back/Close buttons inside all phone panels ──────────────────
	local PANEL_NAMES = { "Home","Contacts","Messages","Messenger","Settings","Map","Calls","StartCall","Phone","Calling" }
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

	wire(TAG_CONTACTS_BUTTON, function() openApp("contacts") end)
	wire(TAG_MESSENGER_BUTTON, function()
		setTaggedGuiVisible(TAG_MESSENGER_GUI, true)
		openApp("messenger")
	end)
	wire(TAG_SETTINGS_BUTTON, function() openApp("settings") end)
	wire(TAG_MARKET_HOME_BUTTON, function()
		marketRealtyOpen = true
		openApp("home")
		if currentSnapshot then applyPhoneCommunicationState(currentSnapshot) end
	end)
	wire(TAG_MAP_GUI_BUTTON, function() openApp("map") end)
	wire(TAG_INOUTCALLS_BUTTON, function()
		callsSubviewMode = "inout"
		openApp("phone")
	end)
	wire(TAG_GOTO_MESSENGER_BUTTON, function() openMessengerForTarget(nil) end)
	-- GoToMessenger needs UserId attribute per-instance; handled via GetInstanceAddedSignal below
	for _, instance in ipairs(CollectionService:GetTagged(TAG_GOTO_MESSENGER_BUTTON)) do
		if instance:IsDescendantOf(playerGui) then
			local capturedInst = instance
			connectButton(instance, function()
				local uid = capturedInst:GetAttribute("UserId")
				openMessengerForTarget(typeof(uid) == "number" and uid or nil)
			end)
		end
	end
	CollectionService:GetInstanceAddedSignal(TAG_GOTO_MESSENGER_BUTTON):Connect(function(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			local uid = instance:GetAttribute("UserId")
			openMessengerForTarget(typeof(uid) == "number" and uid or nil)
		end)
	end)

	wire(TAG_PHONE_BACK_BUTTON,  goPhoneBack)
	wire(TAG_PHONE_HOME_BUTTON,  goPhoneHome)
	wire(TAG_CLOSE_PHONE_BUTTON, function() fireAction("ClosePhone") end)
	wire(TAG_CLOSE_PHONE_GUI,    function() fireAction("ClosePhone") end)

	-- ── Initial snapshot ──────────────────────────────────────────────────────
	local ok, snapshot = pcall(function() return getSnapshotRemote:InvokeServer() end)
	if ok and typeof(snapshot) == "table" then
		onSnapshot(snapshot)
	end

	print("[PhonePanels] Ready")
end)
