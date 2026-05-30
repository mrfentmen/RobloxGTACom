local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local QuestRemotes = require(ReplicatedStorage.Shared.QuestRemotes)
local CodeRemotes = require(ReplicatedStorage.Shared.CodeRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local seenQuestIds = {}
local lastSnapshot = nil

local function formatMoney(amount)
	local str = tostring(math.floor(amount or 0))
	return "$" .. str:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

local remoteFolder = ReplicatedStorage:WaitForChild(QuestRemotes.FolderName, 15)
local getSnapshotFn = remoteFolder and remoteFolder:WaitForChild(QuestRemotes.GetSnapshot, 10)
local actionRemote = remoteFolder and remoteFolder:WaitForChild(QuestRemotes.Action, 10)
local updatedRemote = remoteFolder and remoteFolder:WaitForChild(QuestRemotes.Updated, 10)
local codeFolder = ReplicatedStorage:FindFirstChild(CodeRemotes.FolderName) or ReplicatedStorage:WaitForChild(CodeRemotes.FolderName, 15)
local codeActionRemote = codeFolder and codeFolder:FindFirstChild(CodeRemotes.Action)
local codeResultRemote = codeFolder and codeFolder:FindFirstChild(CodeRemotes.Result)

if not (remoteFolder and getSnapshotFn and actionRemote and updatedRemote) then
	warn("[Quest] Could not find QuestRemotes - Quest client disabled.")
	return
end

local function findFirstDescendantByName(root, name)
	for _, desc in ipairs(root:GetDescendants()) do
		if desc.Name == name then
			return desc
		end
	end
	return nil
end

local function isTextObject(instance)
	return instance and (instance:IsA("TextLabel") or instance:IsA("TextButton"))
end

local function findBadgeTextTarget(instance)
	if not instance then
		return nil
	end
	if isTextObject(instance) then
		return instance
	end
	return instance:FindFirstChildWhichIsA("TextLabel", true)
		or instance:FindFirstChildWhichIsA("TextButton", true)
end

local function computePendingCount(snapshot)
	if not snapshot then
		return 0
	end

	local unseenCount = 0
	local claimableCount = 0
	for _, questState in ipairs(snapshot.activeQuests or {}) do
		if typeof(questState.id) == "string" and not seenQuestIds[questState.id] then
			unseenCount += 1
		end
		if questState.claimable and not questState.locked then
			claimableCount += 1
		end
	end

	return unseenCount + claimableCount
end

local function setBadgeCount(instance, count)
	if not instance then
		return
	end

	local visible = count > 0
	if instance:IsA("GuiObject") then
		instance.Visible = visible
	end

	local textTarget = findBadgeTextTarget(instance)
	if textTarget then
		textTarget.Text = tostring(count)
		textTarget.Visible = visible
	end
end

local function updateQuestBadges()
	local total = computePendingCount(lastSnapshot)

	local guiHud = playerGui:FindFirstChild("GUIHUD")
	if not guiHud then return end

	local function findInHudSections(targetName)
		local sections = {
			guiHud,
			guiHud:FindFirstChild("Frame"),
			guiHud:FindFirstChild("Bottom"),
			guiHud:FindFirstChild("Right"),
			guiHud:FindFirstChild("Top"),
		}

		for _, section in ipairs(sections) do
			if section and section.Name == targetName then
				return section
			end
			if section then
				local direct = section:FindFirstChild(targetName)
				if direct then
					return direct
				end
			end
		end

		for _, section in ipairs(sections) do
			if section then
				local found = section:FindFirstChild(targetName, true)
				if found then
					return found
				end
			end
		end

		return nil
	end

	local startMenu = findInHudSections("StartMenu")
	local questButton = startMenu and startMenu:FindFirstChild("Quest")
	local questCountBadge = questButton and questButton:FindFirstChild("QuestCount")

	local startMenuButton = findInHudSections("StartMenuButton")
	local menuCountBadge = startMenuButton and startMenuButton:FindFirstChild("QuestCount")

	setBadgeCount(questCountBadge, total)
	setBadgeCount(menuCountBadge, total)
end

local function markActiveQuestsSeen(snapshot)
	if not snapshot then
		return
	end
	for _, questState in ipairs(snapshot.activeQuests or {}) do
		if typeof(questState.id) == "string" then
			seenQuestIds[questState.id] = true
		end
	end
end

local taggedPromptConnections = setmetatable({}, { __mode = "k" })
local tagAddedConnections = {}
local taggedInstanceRetryConnections = setmetatable({}, { __mode = "k" })

local function disconnectTagListeners()
	for _, conn in pairs(taggedPromptConnections) do
		if conn then
			conn:Disconnect()
		end
	end
	for _, conn in pairs(taggedInstanceRetryConnections) do
		if conn then
			conn:Disconnect()
		end
	end
	for _, conn in pairs(tagAddedConnections) do
		if conn then
			conn:Disconnect()
		end
	end
	tagAddedConnections = {}
	taggedPromptConnections = setmetatable({}, { __mode = "k" })
	taggedInstanceRetryConnections = setmetatable({}, { __mode = "k" })
end

local function getTaggedBasePart(instance)
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		return instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return instance:FindFirstChildWhichIsA("BasePart", true)
end

local function connectVisitNpcTag(tag)
	local function clearRetryConnection(instance)
		local conn = taggedInstanceRetryConnections[instance]
		if conn then
			conn:Disconnect()
			taggedInstanceRetryConnections[instance] = nil
		end
	end

	local function attachPromptsForInstance(instance)
		-- Search whole tree for existing ProximityPrompts
		local found = false
		if instance:IsA("ProximityPrompt") and not taggedPromptConnections[instance] then
			found = true
			taggedPromptConnections[instance] = instance.Triggered:Connect(function()
				actionRemote:FireServer({
					action = "ObjectiveEvent",
					eventType = "visit_npc",
					tag = tag,
				})
			end)
		end
		local candidates = instance:GetDescendants()
		for _, desc in ipairs(candidates) do
			if desc:IsA("ProximityPrompt") and not taggedPromptConnections[desc] then
				found = true
				taggedPromptConnections[desc] = desc.Triggered:Connect(function()
					actionRemote:FireServer({
						action = "ObjectiveEvent",
						eventType = "visit_npc",
						tag = tag,
					})
				end)
			end
		end

		-- No prompt found — create one on the best available part
		if not found then
			local attachPart
			if instance:IsA("BasePart") then
				attachPart = instance
			elseif instance:IsA("Model") then
				attachPart = instance:FindFirstChild("Head")
					or instance.PrimaryPart
					or instance:FindFirstChildWhichIsA("BasePart", true)
			else
				attachPart = instance:FindFirstChildWhichIsA("BasePart", true)
			end
			if attachPart then
				clearRetryConnection(instance)
				local prompt = Instance.new("ProximityPrompt")
				prompt.ActionText = "Talk"
				prompt.ObjectText = tag
				prompt.MaxActivationDistance = 10
				prompt.Parent = attachPart
				taggedPromptConnections[prompt] = prompt.Triggered:Connect(function()
					actionRemote:FireServer({
						action = "ObjectiveEvent",
						eventType = "visit_npc",
						tag = tag,
					})
				end)
			else
					if not taggedInstanceRetryConnections[instance] and instance:IsDescendantOf(game) then
						taggedInstanceRetryConnections[instance] = instance.DescendantAdded:Connect(function(desc)
							if desc:IsA("BasePart") or desc:IsA("ProximityPrompt") then
								attachPromptsForInstance(instance)
							end
						end)
					end
			end
			else
				clearRetryConnection(instance)
		end
	end

	for _, inst in ipairs(CollectionService:GetTagged(tag)) do
		attachPromptsForInstance(inst)
	end

	tagAddedConnections[tag] = CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
		attachPromptsForInstance(inst)
	end)
end

local function updateVisitNpcListeners(activeQuests)
	disconnectTagListeners()
	local tags = {}
	for _, questState in ipairs(activeQuests) do
		if questState.objectiveType == "visit_npc" and typeof(questState.objectiveTag) == "string" then
			tags[questState.objectiveTag] = true
		end
	end
	for tag in pairs(tags) do
		connectVisitNpcTag(tag)
	end
end

local function showOnly(targetFrame, frames)
	for _, f in ipairs(frames) do
		if f then
			f.Visible = (f == targetFrame)
		end
	end
end

local function renderQuestItems(questFrame, questViewFrame, navFrames, snapshot, switchView)
	local scrollingFrame = findFirstDescendantByName(questFrame, "ScrollingFrame")
	local template = scrollingFrame and findFirstDescendantByName(scrollingFrame, "QuestItemTemplate")
	if not scrollingFrame or not template then
		return
	end

	for _, child in ipairs(scrollingFrame:GetChildren()) do
		if child:IsA("GuiObject") and child ~= template and child.Name == "QuestItemTemplate" then
			child:Destroy()
		end
	end
	template.Visible = false

	if snapshot.allDone then
		return
	end

	for _, questState in ipairs(snapshot.activeQuests or {}) do
		local goal = math.max(questState.goal or 1, 1)
		local progress = math.clamp(questState.progress or 0, 0, goal)
		local ratio = progress / goal
		local complete = questState.claimable or (progress >= goal)

		local item = template:Clone()
		item.Name = "QuestItemTemplate"
		item.Visible = true
		item.Parent = scrollingFrame

		local titleLabel = item:FindFirstChild("Title") or item:FindFirstChildWhichIsA("TextLabel")
		if titleLabel and titleLabel:IsA("TextLabel") then
			titleLabel.Text = questState.title or "Quest"
		end

		local timelineCountdown = findFirstDescendantByName(item, "TimeLineCountdown")
		if timelineCountdown then
			if timelineCountdown:IsA("GuiObject") then
				timelineCountdown.Visible = not complete
			end
			local fill = timelineCountdown:FindFirstChild("Fill")
			if fill and fill:IsA("GuiObject") then
				fill.Visible = not complete
				local displayRatio = complete and 1 or ratio
				fill.AnchorPoint = Vector2.new(0, 0.5)
				fill.Position = UDim2.new(0, 0, 0.5, 0)
				fill.Size = UDim2.new(displayRatio, 0, 1, 0)
			end

			local textLabel = timelineCountdown:FindFirstChild("TextLabel")
			if textLabel and textLabel:IsA("TextLabel") then
				if questState.locked then
					textLabel.Text = string.format("%d / %d (%s)", progress, goal, questState.lockedReason or "Locked")
				elseif complete then
					textLabel.Text = "Complete!"
				else
					textLabel.Text = string.format("%d / %d", progress, goal)
				end
			end
			-- Dim all child GuiObjects when locked (GroupTransparency only works on CanvasGroup)
			local dimAlpha = questState.locked and 0.5 or 0
			for _, child in ipairs(timelineCountdown:GetDescendants()) do
				if child:IsA("GuiObject") then
					child.BackgroundTransparency = math.min(child.BackgroundTransparency + dimAlpha, 1)
				end
				if child:IsA("TextLabel") or child:IsA("TextButton") then
					child.TextTransparency = dimAlpha
				end
				if child:IsA("ImageLabel") or child:IsA("ImageButton") then
					child.ImageTransparency = dimAlpha
				end
			end
		end

		local claimBtn = item:FindFirstChild("ClaimButton")
		if claimBtn then
			claimBtn.Visible = complete and not questState.locked
			if complete and not questState.locked then
				claimBtn.Activated:Connect(function()
					local payload = {
						action = "ClaimReward",
						questId = questState.id,
					}
					if questState.claimType == "recovery" then
						payload.claimType = "recovery"
						payload.claimId = questState.claimId
					end
					actionRemote:FireServer(payload)
				end)
			end
		end

		local viewQuestBtn = item:FindFirstChild("ViewQuest")
		if viewQuestBtn then
			viewQuestBtn.Visible = not (complete and not questState.locked)
		end
		if not questViewFrame then
			warn("[Quest] questViewFrame is nil, ViewQuest button will not work")
		end
		if viewQuestBtn and questViewFrame then
			viewQuestBtn.Activated:Connect(function()
				local infoText = questViewFrame:FindFirstChild("QuestInfoText", true)
				if infoText and infoText:IsA("TextLabel") then
					infoText.Text = questState.description or ""
				end

				local rewardAmount = questViewFrame:FindFirstChild("RewardAmount", true)
				if rewardAmount and rewardAmount:IsA("TextLabel") then
					rewardAmount.Text = formatMoney(questState.rewardMoney)
				end

				if switchView then
					switchView(questViewFrame)
				else
					showOnly(questViewFrame, navFrames)
				end
			end)
		end
	end
end

local function setupQuestGui(questGui)
	local rootFrame = questGui:WaitForChild("Frame", 5)
	if not rootFrame then
		warn("[Quest] No Frame found in QuestGUI")
		return
	end

	local questHomepage = rootFrame:FindFirstChild("Quest")
	local questViewFrame = rootFrame:FindFirstChild("QuestView")
	local codesFrame = rootFrame:FindFirstChild("Codes")

	if not questHomepage then warn("[Quest] 'Quest' frame not found in Frame") end
	if not questViewFrame then warn("[Quest] 'QuestView' frame not found in Frame") end
	if not codesFrame then warn("[Quest] 'Codes' frame not found in Frame") end

	local navFrames = { questHomepage, questViewFrame, codesFrame }

	local closeBtn = rootFrame:FindFirstChild("CloseButton")
	local codesBtn = rootFrame:FindFirstChild("CodesButton")
	local questBtn = rootFrame:FindFirstChild("QuestButton")

	local function switchView(targetFrame)
		showOnly(targetFrame, navFrames)
		if closeBtn then closeBtn.Visible = true end
		if codesBtn then codesBtn.Visible = true end
		if questBtn then questBtn.Visible = true end
	end

	if closeBtn then
		closeBtn.Activated:Connect(function()
			questGui.Enabled = false
		end)
	end

	if codesBtn then
		codesBtn.Activated:Connect(function()
			switchView(codesFrame)
		end)
	end

	if questBtn then
		questBtn.Activated:Connect(function()
			switchView(questHomepage)
		end)
	end

	if codesFrame then
		local codesClose = codesFrame:FindFirstChild("CloseButton")
		if codesClose then
			codesClose.Activated:Connect(function()
				switchView(questHomepage)
			end)
		end

		local codeInput = codesFrame:FindFirstChild("CodeInput", true)
		local redeemButton = codesFrame:FindFirstChild("ClaimButton", true)
		local redeemStatus = codesFrame:FindFirstChild("Redeem", true)

		local function setRedeemStatus(text, success)
			if redeemStatus and redeemStatus:IsA("TextLabel") then
				redeemStatus.Text = text
				redeemStatus.TextColor3 = success and Color3.fromRGB(125, 255, 125) or Color3.fromRGB(255, 165, 165)
			end
		end

		if codeResultRemote and codeResultRemote:IsA("RemoteEvent") then
			codeResultRemote.OnClientEvent:Connect(function(payload)
				if typeof(payload) ~= "table" then
					return
				end
				setRedeemStatus(tostring(payload.message or "Code processed."), payload.ok == true)
			end)
		end

		if redeemButton and redeemButton:IsA("GuiButton") and codeInput and codeInput:IsA("TextBox") then
			redeemButton.Activated:Connect(function()
				if not (codeActionRemote and codeActionRemote:IsA("RemoteEvent")) then
					setRedeemStatus("Code service is unavailable.", false)
					return
				end
				local raw = codeInput.Text or ""
				if raw:gsub("%s+", "") == "" then
					setRedeemStatus("Enter a code first.", false)
					return
				end
				codeActionRemote:FireServer({
					action = "RedeemCode",
					code = raw,
				})
			end)
		end
	end

	if questViewFrame then
		local viewClose = questViewFrame:FindFirstChild("CloseButton") or questViewFrame:FindFirstChild("BackButton")
		if viewClose then
			viewClose.Activated:Connect(function()
				switchView(questHomepage)
			end)
		end
	end

	local function render(snapshot)
		if not snapshot or not questHomepage then
			return
		end
		lastSnapshot = snapshot
		if questGui.Enabled then
			markActiveQuestsSeen(snapshot)
		end
		renderQuestItems(questHomepage, questViewFrame, navFrames, snapshot, switchView)
		updateVisitNpcListeners(snapshot.activeQuests or {})
		updateQuestBadges()
	end

	local initial = getSnapshotFn:InvokeServer()
	render(initial)
	-- GUIHUD may not be in PlayerGui yet; retry badge update once it appears
	task.spawn(function()
		if not playerGui:FindFirstChild("GUIHUD") then
			playerGui:WaitForChild("GUIHUD", 30)
		end
		updateQuestBadges()
	end)

	updatedRemote.OnClientEvent:Connect(function(newSnapshot)
		render(newSnapshot)
	end)

	questGui:GetPropertyChangedSignal("Enabled"):Connect(function()
		if questGui.Enabled then
			switchView(questHomepage)
			local latest = getSnapshotFn:InvokeServer()
			markActiveQuestsSeen(latest)
			render(latest)
		end
	end)
end

local function bindQuestGui(instance)
	if not instance:IsA("ScreenGui") then
		return
	end
	if instance.Parent ~= playerGui then
		return
	end
	setupQuestGui(instance)
end

for _, inst in ipairs(CollectionService:GetTagged("QuestGUI")) do
	task.spawn(bindQuestGui, inst)
end

CollectionService:GetInstanceAddedSignal("QuestGUI"):Connect(function(inst)
	task.spawn(bindQuestGui, inst)
end)

playerGui.ChildAdded:Connect(function(child)
	if child.Name == "GUIHUD" then
		updateQuestBadges()
	end
end)
