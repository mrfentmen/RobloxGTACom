-- ──────────────────────────────────────────────────────────────────────────────
-- JobPanel client
--
-- Standalone script for the Job Selection GUI (tag: JobsGUI) and
-- Level/Progression GUI (tag: LevelsGUI).
--
-- Listens to JobService remotes for snapshots containing job levels/XP.
-- Fired independently of the phone — these GUIs can open from the HUD or
-- any button tagged JobsButton / LevelsButton.
-- ──────────────────────────────────────────────────────────────────────────────

local Players          = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local JobConfig  = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JobConfig"))
local JobRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JobRemotes"))

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

-- ── Remotes ───────────────────────────────────────────────────────────────────
local jobRemoteFolder    = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local getSnapshotRemote  = jobRemoteFolder:WaitForChild(JobRemotes.GetSnapshot)
local jobActionRemote    = jobRemoteFolder:WaitForChild(JobRemotes.Action)
local jobUpdatedRemote   = jobRemoteFolder:WaitForChild(JobRemotes.Updated)

-- ── State ─────────────────────────────────────────────────────────────────────
local currentJobSnapshot    = nil
local jobsGuiResetters      = setmetatable({}, { __mode = "k" })
local jobsGuiSnapshotHandlers = setmetatable({}, { __mode = "k" })
local levelsGuiResetters    = setmetatable({}, { __mode = "k" })
local levelsGuiRefreshers   = setmetatable({}, { __mode = "k" })
local taggedButtonConnections = setmetatable({}, { __mode = "k" })

-- ── Utilities ─────────────────────────────────────────────────────────────────
local function setGuiVisible(instance, visible)
	if not instance then return end
	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
	elseif instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function findFirstDescendantByName(root, childName)
	if not root then return nil end
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == childName then
			return descendant
		end
	end
	return nil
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

local function resolveFirstTaggedGui(tagName)
	for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
		if tagged:IsDescendantOf(playerGui) and (tagged:IsA("ScreenGui") or tagged:IsA("GuiObject")) then
			return tagged
		end
	end
	return nil
end

local function openTaggedGui(tagName)
	local gui = resolveFirstTaggedGui(tagName)
	if gui then setGuiVisible(gui, true) end
	return gui
end

local function closeTaggedGui(tagName)
	local gui = resolveFirstTaggedGui(tagName)
	if gui then setGuiVisible(gui, false) end
	return gui
end

-- Binds buttonTag → open guiTag, calling onOpen(gui) once opened.
local function bindTaggedGuiOpen(buttonTag, guiTag, onOpen)
	local function connectIfValid(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			local openedGui = openTaggedGui(guiTag)
			if openedGui and onOpen then
				onOpen(openedGui)
			end
		end)
	end
	for _, tagged in ipairs(CollectionService:GetTagged(buttonTag)) do
		connectIfValid(tagged)
	end
	CollectionService:GetInstanceAddedSignal(buttonTag):Connect(connectIfValid)
end

local function bindTaggedGuiClose(buttonTag, guiTag)
	local function connectIfValid(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			closeTaggedGui(guiTag)
		end)
	end
	for _, tagged in ipairs(CollectionService:GetTagged(buttonTag)) do
		connectIfValid(tagged)
	end
	CollectionService:GetInstanceAddedSignal(buttonTag):Connect(connectIfValid)
end

-- ── Job-snapshot application ──────────────────────────────────────────────────
local function applyJobSnapshot(snapshot)
	if typeof(snapshot) ~= "table" then return end
	currentJobSnapshot = snapshot
	for _, onSnapshot in pairs(jobsGuiSnapshotHandlers) do
		if typeof(onSnapshot) == "function" then
			onSnapshot(snapshot)
		end
	end
	for _, refresh in pairs(levelsGuiRefreshers) do
		if typeof(refresh) == "function" then
			refresh(snapshot)
		end
	end
end

-- ── JobsGUI setup ─────────────────────────────────────────────────────────────
local function setupJobsGuiFlow(jobsGui)
	if not jobsGui then return end

	local existingReset = jobsGuiResetters[jobsGui]
	if existingReset then
		existingReset()
		return
	end

	local selectionFrame = findFirstDescendantByName(jobsGui, "Job Selection")
	local confirmFrame   = findFirstDescendantByName(jobsGui, "Confirm Job")
	if not selectionFrame or not confirmFrame
		or not selectionFrame:IsA("GuiObject") or not confirmFrame:IsA("GuiObject")
	then
		warn("[JobsGUI] Missing 'Job Selection' or 'Confirm Job' frame")
		return
	end

	local confirmTitle = findFirstDescendantByName(confirmFrame, "Title")
	if not (confirmTitle and confirmTitle:IsA("TextLabel")) then
		confirmTitle = nil
	end

	local jobButtonNameToId = {
		Fishing = "fishing",
		Thief   = "burglary",
		Hacking = "hacking",
	}
	local jobIdToConfirmName = {
		fishing = "Fishing",
		burglary = "Thief",
		hacking  = "Hacking",
	}
	local jobIdToNpcTag = {
		fishing  = "FishingJobGiver",
		burglary = "ThiefJobGiver",
		hacking  = "HackingJobGiver",
	}

	local selectedJobId  = nil
	local pendingNpcJobId = nil
	local confirmMode    = "menu"
	local promptConnections = setmetatable({}, { __mode = "k" })
	local guideBeam             = nil
	local guideFromAttachment   = nil
	local guideToAttachment     = nil

	local function findBasePartInInstance(instance)
		if not instance then return nil end
		if instance:IsA("BasePart") then return instance end
		if instance:IsA("Model") then
			if instance.PrimaryPart then return instance.PrimaryPart end
			return instance:FindFirstChildWhichIsA("BasePart", true)
		end
		return instance:FindFirstChildWhichIsA("BasePart", true)
	end

	local function clearGuideLine()
		if guideBeam             then guideBeam:Destroy();             guideBeam = nil end
		if guideFromAttachment   then guideFromAttachment:Destroy();   guideFromAttachment = nil end
		if guideToAttachment     then guideToAttachment:Destroy();     guideToAttachment = nil end
	end

	local function resolveJobGiverPart(jobId)
		local tagName = jobIdToNpcTag[jobId]
		if not tagName then return nil end
		for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
			if tagged:IsDescendantOf(workspace) then
				local basePart = findBasePartInInstance(tagged)
				if basePart then return basePart end
			end
		end
		return nil
	end

	local function createGuideLineToPart(targetPart)
		clearGuideLine()
		if not targetPart then return end
		local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
		local rootPart  = character and character:FindFirstChild("HumanoidRootPart")
		if not (rootPart and rootPart:IsA("BasePart")) then
			warn("[JobsGUI] Cannot create guide line: missing HumanoidRootPart")
			return
		end
		guideFromAttachment = Instance.new("Attachment")
		guideFromAttachment.Name   = "JobGuideFromAttachment"
		guideFromAttachment.Parent = rootPart

		guideToAttachment = Instance.new("Attachment")
		guideToAttachment.Name   = "JobGuideToAttachment"
		guideToAttachment.Parent = targetPart

		guideBeam = Instance.new("Beam")
		guideBeam.Name        = "JobGuideBeam"
		guideBeam.Attachment0 = guideFromAttachment
		guideBeam.Attachment1 = guideToAttachment
		guideBeam.Width0      = 0.18
		guideBeam.Width1      = 0.18
		guideBeam.FaceCamera  = true
		guideBeam.LightEmission = 1
		guideBeam.Transparency  = NumberSequence.new(0.1)
		guideBeam.Color         = ColorSequence.new(Color3.fromRGB(255, 214, 102))
		guideBeam.Parent        = rootPart
	end

	local confirmJobButtons = {}
	for _, confirmName in pairs(jobIdToConfirmName) do
		local candidate = findFirstDescendantByName(confirmFrame, confirmName)
		if candidate and candidate:IsA("GuiObject") then
			confirmJobButtons[confirmName] = candidate
		end
	end

	local function showOnlySelectedInConfirm(jobId)
		local showName = jobIdToConfirmName[jobId]
		for confirmName, guiObject in pairs(confirmJobButtons) do
			guiObject.Visible = (confirmName == showName)
		end
		if confirmTitle then
			confirmTitle.Text = showName and string.format("Confirm %s Job", showName) or "Confirm Job"
		end
	end

	local function showJobSelection()
		selectionFrame.Visible = true
		confirmFrame.Visible   = false
		selectedJobId  = nil
		confirmMode    = "menu"
		showOnlySelectedInConfirm(nil)
	end

	local function showConfirmFor(jobId, mode)
		selectedJobId = jobId
		if mode then confirmMode = mode end
		selectionFrame.Visible = false
		confirmFrame.Visible   = true
		showOnlySelectedInConfirm(jobId)
	end

	local function playerAlreadyOwnsJob(jobId)
		if typeof(jobId) ~= "string" then return false end
		local snapshot = currentJobSnapshot
		if typeof(snapshot) ~= "table" then return false end
		if snapshot.activeJobId == jobId then
			return true
		end
		local jobs = snapshot.jobs
		local jobState = typeof(jobs) == "table" and jobs[jobId] or nil
		if typeof(jobState) ~= "table" then
			return false
		end
		local totalXp = tonumber(jobState.totalXp) or 0
		return totalXp > 0
	end

	local function openNpcConfirmFor(jobId)
		pendingNpcJobId = jobId
		selectedJobId   = jobId
		setGuiVisible(jobsGui, true)
		showConfirmFor(jobId, "npc")
	end

	jobsGuiSnapshotHandlers[jobsGui] = function(snapshot)
		if pendingNpcJobId and typeof(snapshot) == "table" and snapshot.activeJobId == pendingNpcJobId then
			pendingNpcJobId = nil
			clearGuideLine()
		end
	end

	local function ensureJobGiverPrompt(instance, jobId)
		local giverPart = findBasePartInInstance(instance)
		if not giverPart then return end
		local prompt = giverPart:FindFirstChild("JobChangePrompt")
		if not (prompt and prompt:IsA("ProximityPrompt")) then
			prompt = Instance.new("ProximityPrompt")
			prompt.Name = "JobChangePrompt"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = giverPart
		end
		local displayName = jobIdToConfirmName[jobId] or jobId
		prompt.ActionText = string.format("Confirm %s Job", displayName)
		prompt.ObjectText = "Job Giver"
		prompt.Enabled    = true
		if not promptConnections[prompt] then
			promptConnections[prompt] = prompt.Triggered:Connect(function(triggeringPlayer)
				if triggeringPlayer and triggeringPlayer ~= localPlayer then return end
				openNpcConfirmFor(jobId)
			end)
		end
	end

	for jobId, tagName in pairs(jobIdToNpcTag) do
		for _, tagged in ipairs(CollectionService:GetTagged(tagName)) do
			if tagged:IsDescendantOf(workspace) then
				ensureJobGiverPrompt(tagged, jobId)
			end
		end
		local capturedJobId = jobId
		CollectionService:GetInstanceAddedSignal(tagName):Connect(function(instance)
			if instance:IsDescendantOf(workspace) then
				ensureJobGiverPrompt(instance, capturedJobId)
			end
		end)
	end

	for buttonName, jobId in pairs(jobButtonNameToId) do
		local selectButton = findFirstDescendantByName(selectionFrame, buttonName)
		if selectButton and selectButton:IsA("GuiObject") then
			local capturedJobId = jobId
			connectButton(selectButton, function()
				showConfirmFor(capturedJobId, "menu")
			end)
		end
	end

	local yesButton = findFirstDescendantByName(confirmFrame, "Yes")
	if yesButton and yesButton:IsA("GuiObject") then
		connectButton(yesButton, function()
			if not selectedJobId then
				warn("[JobsGUI] No job selected for confirmation")
				return
			end
			if confirmMode == "npc" then
				jobActionRemote:FireServer({ action = "PlayerSetActiveJob", jobId = selectedJobId })
				pendingNpcJobId = nil
				clearGuideLine()
				setGuiVisible(jobsGui, false)
				showJobSelection()
				return
			end
			if playerAlreadyOwnsJob(selectedJobId) then
				jobActionRemote:FireServer({ action = "PlayerSetActiveJob", jobId = selectedJobId })
				pendingNpcJobId = nil
				clearGuideLine()
				setGuiVisible(jobsGui, false)
				showJobSelection()
				return
			end
			pendingNpcJobId = selectedJobId
			local targetPart = resolveJobGiverPart(selectedJobId)
			if targetPart then
				createGuideLineToPart(targetPart)
			else
				warn(string.format("[JobsGUI] No NPC found for selected job '%s'", selectedJobId))
			end
			setGuiVisible(jobsGui, false)
			showJobSelection()
		end)
	end

	local noButton = findFirstDescendantByName(confirmFrame, "No")
	if noButton and noButton:IsA("GuiObject") then
		connectButton(noButton, showJobSelection)
	end

	local selectionClose = findFirstDescendantByName(selectionFrame, "CloseButton")
	if selectionClose and selectionClose:IsA("GuiObject") then
		connectButton(selectionClose, function()
			setGuiVisible(jobsGui, false)
			showJobSelection()
		end)
	end

	local confirmClose = findFirstDescendantByName(confirmFrame, "CloseButton")
	if confirmClose and confirmClose:IsA("GuiObject") then
		connectButton(confirmClose, function()
			setGuiVisible(jobsGui, false)
			showJobSelection()
		end)
	end

	jobsGuiResetters[jobsGui] = showJobSelection
	showJobSelection()
end

-- ── LevelsGUI setup ───────────────────────────────────────────────────────────
local function setupLevelsGuiFlow(levelsGui)
	if not levelsGui then return end

	local existingReset = levelsGuiResetters[levelsGui]
	if existingReset then
		existingReset()
		return
	end

	local levelsFrame          = findFirstDescendantByName(levelsGui, "Levels")
	local skillProgressionFrame = findFirstDescendantByName(levelsGui, "SkillProgression")
	if not levelsFrame or not skillProgressionFrame then
		warn("[LevelsGUI] Missing 'Levels' or 'SkillProgression' frame")
		return
	end

	local selectedJobId = nil

	local function setPage(showProgression)
		if levelsFrame:IsA("GuiObject") then
			levelsFrame.Visible = not showProgression
		end
		if skillProgressionFrame:IsA("GuiObject") then
			skillProgressionFrame.Visible = showProgression
		end
	end

	local progressionBg         = findFirstDescendantByName(skillProgressionFrame, "ProgressionBG")
	local progressionFill       = progressionBg and findFirstDescendantByName(progressionBg, "ProgressionFill")
	local currentProgressionBg  = findFirstDescendantByName(skillProgressionFrame, "CurrentProgressionBG")
	local currentJobIconRoot    = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Job")
	local currentLevelText      = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "TextLabel")
	local gain1Label            = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Gain1")
	local gain2Label            = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Gain2")
	local gain3Label            = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Gain3")

	local rowNameToJobId = {
		Fishing    = "fishing",
		Thief      = "burglary",
		Hacking    = "hacking",
		Stamina    = "stamina",
		Unemployed = "unemployed",
	}

	local jobIdToIconNames = {
		fishing    = { "Fishing" },
		burglary   = { "Thief" },
		hacking    = { "Hacking", "Hacker" },
		stamina    = { "Stamina" },
		unemployed = { "Unemployed" },
	}

	local allIconNames = {}
	for _, iconList in pairs(jobIdToIconNames) do
		for _, iconName in ipairs(iconList) do
			allIconNames[iconName] = true
		end
	end

	local tierCopyByJob = {
		fishing = {
			["0-4"]   = { "- Sewer access + Basic Rod", "- Starter fishing payouts", "- Build XP toward Lake unlock" },
			["5-9"]   = { "- Better consistency on catches", "- Higher average fish value", "- Nearing Lake access at 10" },
			["10-14"] = { "- Lake access unlocked", "- Rod II unlocked", "- Better mid-tier fish economy" },
			["15-19"] = { "- Faster climb to beach tier", "- Stronger catches in Lake zone", "- Preparing for Rod III" },
			["20-24"] = { "- Beach access unlocked", "- Rod III unlocked", "- High-value fish routes open" },
			["25-29"] = { "- Improved high-tier reliability", "- Better returns per run", "- Closing in on Rod IV" },
			["30-34"] = { "- Rod IV unlocked", "- Strong late-game fishing loop", "- Push toward Ultimate Rod" },
			["35-39"] = { "- Peak route optimization", "- Maximum fish value consistency", "- Final tier unlock at 40" },
			["40"]    = { "- Ultimate Rod unlocked", "- Full fishing progression complete", "- Best long-run fishing profits" },
		},
		burglary = {
			["0-4"]   = { "- Low-class burglary unlocked", "- Lockpick usage enabled", "- +0% payout bonus baseline" },
			["5-9"]   = { "- +10% payout bonus", "- More profit per successful run", "- Nearing middle-class access" },
			["10-14"] = { "- Middle-class burglary unlocked", "- +20% payout bonus", "- Better route earning potential" },
			["15-19"] = { "- +30% payout bonus", "- Stronger house-run payouts", "- Set up for high-class tier" },
			["20-24"] = { "- High-class burglary unlocked", "- +40% payout bonus", "- High-end burglary path online" },
			["25-29"] = { "- +50% payout bonus", "- Big jump in robbery profits", "- Dominant middle/high loops" },
			["30-34"] = { "- +60% payout bonus", "- Elite burglary revenue scaling", "- Consistent late-game value" },
			["35-39"] = { "- +70% payout bonus", "- Near-cap earning multiplier", "- Final cap at 40" },
			["40"]    = { "- +80% payout bonus cap", "- Full burglary progression complete", "- Maximum burglary profit output" },
		},
		hacking = {
			["0-4"]   = { "- Low-class ATM hacking unlocked", "- Hack Chip usage enabled", "- +0% payout bonus baseline" },
			["5-9"]   = { "- +10% payout bonus", "- Better returns per hack", "- Nearing mid-tier unlocks" },
			["10-14"] = { "- Middle-class ATMs unlocked", "- Signal Booster unlocked", "- +20% payout bonus" },
			["15-19"] = { "- +30% payout bonus", "- Strong mid-game hacking gains", "- Close to high-class tier" },
			["20-24"] = { "- High-class ATMs unlocked", "- Decryptor unlocked", "- +40% payout bonus" },
			["25-29"] = { "- +50% payout bonus", "- High-end ATM cycle improves", "- Preparing Quantum tier" },
			["30-34"] = { "- Quantum Spike unlocked", "- +60% payout bonus", "- Major late-game hack boost" },
			["35-39"] = { "- +70% payout bonus", "- Near-max hack economy", "- Bank/Ultimate unlock at 40" },
			["40"]    = { "- Bank District ATMs unlocked", "- Ultimate Deck unlocked", "- +80% payout bonus cap" },
		},
	}

	local function extractGoalRange(goalName)
		if typeof(goalName) ~= "string" then return nil, nil end
		local token = string.match(goalName, "^ProgressionGoal(.+)$")
		if not token then return nil, nil end
		local s, e = string.match(token, "^(%d+)%-(%d+)$")
		if s and e then return tonumber(s), tonumber(e) end
		local single = tonumber(token)
		if single then return single, single end
		return nil, nil
	end

	local function getCurrentLevel(snapshot, jobId)
		if not jobId then return 0 end
		local jobs  = snapshot and snapshot.jobs
		local state = jobs and jobs[jobId]
		if not state then return 0 end
		return math.max(0, math.floor(state.level or 0))
	end

	local function updateGoalVisuals(snapshot)
		if not progressionBg then return end
		local level = getCurrentLevel(snapshot, selectedJobId)
		for _, child in ipairs(progressionBg:GetChildren()) do
			if child:IsA("GuiObject") and string.match(child.Name, "^ProgressionGoal") then
				local startRange, endRange = extractGoalRange(child.Name)
				if startRange then
					local met = level >= endRange
					local unmetIcon = child:FindFirstChild("ProgressionGoalUnmet")
					local metIcon   = child:FindFirstChild("ProgressionGoalmet")
					if unmetIcon and unmetIcon:IsA("GuiObject") then unmetIcon.Visible = not met end
					if metIcon   and metIcon:IsA("GuiObject")   then metIcon.Visible   = met     end
				end
			end
		end
	end

	local function updateProgressFill(snapshot)
		if not (progressionFill and progressionFill:IsA("GuiObject")) then return end
		progressionFill.AnchorPoint = Vector2.new(0, 0.5)
		progressionFill.Position    = UDim2.new(0, 0, 0.5, 0)
		if not selectedJobId then
			progressionFill.Size = UDim2.new(0, 0, progressionFill.Size.Y.Scale, progressionFill.Size.Y.Offset)
			return
		end
		local level    = getCurrentLevel(snapshot, selectedJobId)
		local maxLevel = math.max(1, JobConfig.MAX_LEVEL or 40)
		local ratio    = math.clamp(level / maxLevel, 0, 1)
		progressionFill.Size = UDim2.new(ratio, 0, progressionFill.Size.Y.Scale, progressionFill.Size.Y.Offset)
	end

	local function setCurrentJobIcon(jobId)
		if not currentProgressionBg then return end
		local allowedNames = {}
		for _, iconName in ipairs(jobId and jobIdToIconNames[jobId] or {}) do
			allowedNames[iconName] = true
		end
		local function applyIconVisibility(iconParent)
			if not iconParent then return end
			for _, child in ipairs(iconParent:GetChildren()) do
				if child:IsA("GuiObject") and allIconNames[child.Name] then
					child.Visible = (jobId ~= nil and allowedNames[child.Name] == true)
				end
			end
		end
		applyIconVisibility(currentProgressionBg)
		applyIconVisibility(currentJobIconRoot)
	end

	local function setGainText(label, text)
		if label and label:IsA("TextLabel") then
			label.Text = text
		end
	end

	local function updateGoalDetails(snapshot, startRange, endRange)
		if currentProgressionBg and currentProgressionBg:IsA("GuiObject") then
			currentProgressionBg.Visible = true
		end
		setCurrentJobIcon(selectedJobId)
		if not selectedJobId then
			setGainText(currentLevelText, "--")
			setGainText(gain1Label, "- Placeholder")
			setGainText(gain2Label, "- Placeholder")
			setGainText(gain3Label, "- Placeholder")
			return
		end
		if not JobConfig.isValidJob(selectedJobId) then
			setGainText(currentLevelText, "--")
			setGainText(gain1Label, "- Progress data coming soon")
			setGainText(gain2Label, "- Rewards not configured yet")
			setGainText(gain3Label, "- Check back after unlock setup")
			return
		end
		local level     = getCurrentLevel(snapshot, selectedJobId)
		local tierKey   = (startRange == endRange) and tostring(endRange)
			or string.format("%d-%d", startRange, endRange)
		setGainText(currentLevelText, string.format("%02d", level))
		local copySet  = tierCopyByJob[selectedJobId]
		local tierCopy = copySet and copySet[tierKey] or nil
		if tierCopy then
			setGainText(gain1Label, tierCopy[1] or "- Reward pending")
			setGainText(gain2Label, tierCopy[2] or "- Reward pending")
			setGainText(gain3Label, tierCopy[3] or "- Reward pending")
		else
			local areaText  = JobConfig.getCurrentArea(selectedJobId, math.max(1, startRange))
			local bonusPct  = JobConfig.getPayoutBonusPercent(selectedJobId, endRange)
			setGainText(gain1Label, string.format("- %s area", areaText))
			if bonusPct > 0 then
				setGainText(gain2Label, string.format("- +%d%% earning", bonusPct))
			else
				setGainText(gain2Label, "- No payout bonus")
			end
			setGainText(gain3Label, "- Progress to unlock more perks")
		end
		local tierReached = level >= endRange
		if tierReached then
			setGainText(gain1Label, "Reached " .. (gain1Label and gain1Label.Text or ""))
			setGainText(gain2Label, "Reached " .. (gain2Label and gain2Label.Text or ""))
			setGainText(gain3Label, "Reached " .. (gain3Label and gain3Label.Text or ""))
		end
	end

	local function applyLevels(snapshot)
		for panelName, jobId in pairs(rowNameToJobId) do
			local panel      = findFirstDescendantByName(levelsFrame, panelName)
			local levelLabel = panel and findFirstDescendantByName(panel, "SkillLevel")
			if levelLabel and levelLabel:IsA("TextLabel") then
				if JobConfig.isValidJob(jobId) then
					levelLabel.Text = tostring(getCurrentLevel(snapshot, jobId))
				else
					levelLabel.Text = "--"
				end
			end
		end
		updateProgressFill(snapshot)
		updateGoalVisuals(snapshot)
	end

	levelsGuiRefreshers[levelsGui] = applyLevels
	applyLevels(currentJobSnapshot)

	local function bindRowToProgression(rowName)
		local row = findFirstDescendantByName(levelsFrame, rowName)
		if row and row:IsA("GuiObject") then
			connectButton(row, function()
				selectedJobId = rowNameToJobId[rowName]
				if currentProgressionBg and currentProgressionBg:IsA("GuiObject") then
					currentProgressionBg.Visible = false
				end
				updateProgressFill(currentJobSnapshot)
				updateGoalVisuals(currentJobSnapshot)
				setPage(true)
			end)
		end
	end

	bindRowToProgression("Fishing")
	bindRowToProgression("Hacking")
	bindRowToProgression("Thief")
	bindRowToProgression("Stamina")
	bindRowToProgression("Unemployed")

	if progressionBg then
		for _, child in ipairs(progressionBg:GetChildren()) do
			if child:IsA("GuiObject") and string.match(child.Name, "^ProgressionGoal") then
				local startRange, endRange = extractGoalRange(child.Name)
				if startRange then
					local capturedStart, capturedEnd = startRange, endRange
					connectButton(child, function()
						if not selectedJobId then return end
						updateGoalDetails(currentJobSnapshot, capturedStart, capturedEnd)
					end)
				end
			end
		end
	end

	local closeMain = levelsFrame:FindFirstChild("CloseButton")
	if closeMain and closeMain:IsA("GuiObject") then
		connectButton(closeMain, function()
			setGuiVisible(levelsGui, false)
			setPage(false)
		end)
	end

	local backButton = findFirstDescendantByName(skillProgressionFrame, "BackButton")
	if backButton and backButton:IsA("GuiObject") then
		connectButton(backButton, function() setPage(false) end)
	end

	local closeProgress = findFirstDescendantByName(skillProgressionFrame, "CloseButton")
	if closeProgress and closeProgress:IsA("GuiObject") then
		connectButton(closeProgress, function()
			setGuiVisible(levelsGui, false)
			setPage(false)
		end)
	end

	levelsGuiResetters[levelsGui] = function()
		selectedJobId = nil
		setPage(false)
		if currentProgressionBg and currentProgressionBg:IsA("GuiObject") then
			currentProgressionBg.Visible = false
		end
		applyLevels(currentJobSnapshot)
	end
	levelsGuiResetters[levelsGui]()
end

-- ── Snapshot listeners ────────────────────────────────────────────────────────
jobUpdatedRemote.OnClientEvent:Connect(applyJobSnapshot)

-- ── Initial snapshot ──────────────────────────────────────────────────────────
task.spawn(function()
	-- Wait for character so GUI clones are in PlayerGui
	if not localPlayer.Character then
		localPlayer.CharacterAdded:Wait()
	end
	task.wait()

	-- Fetch initial data
	local ok, snapshot = pcall(function()
		return getSnapshotRemote:InvokeServer()
	end)
	if ok and typeof(snapshot) == "table" then
		applyJobSnapshot(snapshot)
	else
		warn("[JobPanel] Failed to fetch initial job snapshot")
	end

	-- ── Wire HUD buttons ─────────────────────────────────────────────────────
	bindTaggedGuiOpen("JobsButton", "JobsGUI", setupJobsGuiFlow)
	for _, gui in ipairs(CollectionService:GetTagged("JobsGUI")) do
		if gui:IsDescendantOf(playerGui) then
			setupJobsGuiFlow(gui)
		end
	end
	CollectionService:GetInstanceAddedSignal("JobsGUI"):Connect(function(gui)
		if gui:IsDescendantOf(playerGui) then setupJobsGuiFlow(gui) end
	end)

	bindTaggedGuiOpen("LevelsButton", "LevelsGUI", setupLevelsGuiFlow)
	for _, gui in ipairs(CollectionService:GetTagged("LevelsGUI")) do
		if gui:IsDescendantOf(playerGui) then
			setupLevelsGuiFlow(gui)
		end
	end
	CollectionService:GetInstanceAddedSignal("LevelsGUI"):Connect(function(gui)
		if gui:IsDescendantOf(playerGui) then setupLevelsGuiFlow(gui) end
	end)

	print("[JobPanel] Ready")
end)
