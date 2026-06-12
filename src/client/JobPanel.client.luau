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
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")

local JobConfig  = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JobConfig"))
local JobRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JobRemotes"))
local InventoryRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InventoryRemotes"))

local localPlayer = Players.LocalPlayer
local playerGui   = localPlayer:WaitForChild("PlayerGui")

-- ── Remotes ───────────────────────────────────────────────────────────────────
local jobRemoteFolder    = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local getSnapshotRemote  = jobRemoteFolder:WaitForChild(JobRemotes.GetSnapshot)
local jobActionRemote    = jobRemoteFolder:WaitForChild(JobRemotes.Action)
local jobUpdatedRemote   = jobRemoteFolder:WaitForChild(JobRemotes.Updated)
local inventoryRemoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local inventoryActionRemote = inventoryRemoteFolder:WaitForChild(InventoryRemotes.Action)

-- ── State ─────────────────────────────────────────────────────────────────────
local currentJobSnapshot    = nil
local jobsGuiResetters      = setmetatable({}, { __mode = "k" })
local jobsGuiSnapshotHandlers = setmetatable({}, { __mode = "k" })
local levelsGuiResetters    = setmetatable({}, { __mode = "k" })
local levelsGuiRefreshers   = setmetatable({}, { __mode = "k" })
local taggedButtonConnections = setmetatable({}, { __mode = "k" })
local HUD_EXCLUSIVE_GUI_TAGS = {
	"EmotesGUI",
	"QuestGUI",
	"JobsGUI",
	"LevelsGUI",
	"SettingsGUI",
	"GameSettingsGUI",
}

-- ── Utilities ─────────────────────────────────────────────────────────────────
local function ensureGuiChainVisible(instance)
	local current = instance
	while current do
		if current:IsA("ScreenGui") then
			current.Enabled = true
			break
		end
		if current:IsA("GuiObject") then
			current.Visible = true
		end
		current = current.Parent
	end
end

local function setGuiVisible(instance, visible)
	if not instance then return end
	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
	elseif instance:IsA("GuiObject") then
		instance.Visible = visible
		if visible then
			ensureGuiChainVisible(instance)
		end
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

local function closeExclusiveHudGuis(exceptTag)
	for _, tagName in ipairs(HUD_EXCLUSIVE_GUI_TAGS) do
		if tagName ~= exceptTag then
			closeTaggedGui(tagName)
		end
	end
end

-- Binds buttonTag → open guiTag, calling onOpen(gui) once opened.
local function bindTaggedGuiOpen(buttonTag, guiTag, onOpen)
	local function connectIfValid(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			closeExclusiveHudGuis(guiTag)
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

local function bindTaggedInventoryAction(buttonTag, payload)
	local function connectIfValid(instance)
		if not instance:IsDescendantOf(playerGui) then return end
		connectButton(instance, function()
			inventoryActionRemote:FireServer(payload)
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
	local lockpickFrame  = findFirstDescendantByName(jobsGui, "LockPick")
	if not selectionFrame or not confirmFrame
		or not selectionFrame:IsA("GuiObject") or not confirmFrame:IsA("GuiObject")
	then
		warn("[JobsGUI] Missing 'Job Selection' or 'Confirm Job' frame")
		return
	end
	if lockpickFrame and not lockpickFrame:IsA("GuiObject") then
		lockpickFrame = nil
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
	local promptJobIds = setmetatable({}, { __mode = "k" })
	local handledPromptAt = setmetatable({}, { __mode = "k" })
	local guideBeam             = nil
	local guideFromAttachment   = nil
	local guideToAttachment     = nil

	local function playerHasClaimedStarterReward(jobId)
		if typeof(jobId) ~= "string" then return false end
		local snapshot = currentJobSnapshot
		if typeof(snapshot) ~= "table" then return false end
		local claimed = snapshot.starterRewardsClaimed
		return typeof(claimed) == "table" and claimed[jobId] == true
	end

	local function isBurglaryJobActive()
		local snapshot = currentJobSnapshot
		if typeof(snapshot) ~= "table" then
			return false
		end
		return snapshot.activeJobId == "burglary"
	end

	local function resolveBurglaryLockpickGui()
		return resolveFirstTaggedGui("BuyLockPick") or resolveFirstTaggedGui("BuyLockPIck")
	end

	local function shouldOpenBurglaryLockpickShop()
		return isBurglaryJobActive() and (resolveBurglaryLockpickGui() ~= nil or lockpickFrame ~= nil)
	end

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

	local function setJobsPage(pageName)
		selectionFrame.Visible = pageName == "selection"
		confirmFrame.Visible = pageName == "confirm"
		if lockpickFrame then
			lockpickFrame.Visible = pageName == "lockpick"
		end
	end

	local function showJobSelection()
		setJobsPage("selection")
		selectedJobId  = nil
		confirmMode    = "menu"
		showOnlySelectedInConfirm(nil)
	end

	local function showConfirmFor(jobId, mode)
		selectedJobId = jobId
		if mode then confirmMode = mode end
		setJobsPage("confirm")
		showOnlySelectedInConfirm(jobId)
	end

	local function showLockpickShop()
		selectedJobId = "burglary"
		confirmMode = "npc"
		local taggedLockpickGui = resolveBurglaryLockpickGui()
		if taggedLockpickGui then
			closeExclusiveHudGuis(nil)
			setGuiVisible(jobsGui, false)
			setGuiVisible(taggedLockpickGui, true)
			return
		end
		setJobsPage("lockpick")
	end

	local function playerAlreadyOwnsJob(jobId)
		if typeof(jobId) ~= "string" then return false end
		local snapshot = currentJobSnapshot
		if typeof(snapshot) ~= "table" then return false end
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
		closeExclusiveHudGuis("JobsGUI")
		setGuiVisible(jobsGui, true)
		showConfirmFor(jobId, "npc")
	end

	local function handleJobPromptTriggered(prompt, triggeringPlayer)
		local jobId = promptJobIds[prompt]
		if not jobId then
			return
		end
		if triggeringPlayer and triggeringPlayer ~= localPlayer then
			return
		end

		local lastHandledAt = handledPromptAt[prompt] or 0
		local now = os.clock()
		if now - lastHandledAt < 0.15 then
			return
		end
		handledPromptAt[prompt] = now

		if jobId == "burglary" and shouldOpenBurglaryLockpickShop() then
			pendingNpcJobId = nil
			clearGuideLine()
			closeExclusiveHudGuis("JobsGUI")
			setGuiVisible(jobsGui, true)
			showLockpickShop()
			return
		end

		openNpcConfirmFor(jobId)
	end

	jobsGuiSnapshotHandlers[jobsGui] = function(snapshot)
		if pendingNpcJobId and typeof(snapshot) == "table" and snapshot.activeJobId == pendingNpcJobId then
			pendingNpcJobId = nil
			clearGuideLine()
		end
		for prompt, promptJobId in pairs(promptJobIds) do
			if prompt and prompt.Parent then
				local displayName = jobIdToConfirmName[promptJobId] or promptJobId
				if promptJobId == "burglary" and shouldOpenBurglaryLockpickShop() then
					prompt.ActionText = "Buy Lockpicks"
					prompt.ObjectText = "Thief Giver"
				else
					prompt.ActionText = string.format("Confirm %s Job", displayName)
					prompt.ObjectText = "Job Giver"
				end
			end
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
		if jobId == "burglary" and shouldOpenBurglaryLockpickShop() then
			prompt.ActionText = "Buy Lockpicks"
			prompt.ObjectText = "Thief Giver"
		else
			prompt.ActionText = string.format("Confirm %s Job", displayName)
			prompt.ObjectText = "Job Giver"
		end
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
		prompt.Style = Enum.ProximityPromptStyle.Default
		prompt.Enabled    = true
		promptJobIds[prompt] = jobId
		if not promptConnections[prompt] then
			promptConnections[prompt] = prompt.Triggered:Connect(function(triggeringPlayer)
				handleJobPromptTriggered(prompt, triggeringPlayer)
			end)
		end
	end

	ProximityPromptService.PromptTriggered:Connect(function(prompt, triggeringPlayer)
		handleJobPromptTriggered(prompt, triggeringPlayer)
	end)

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

	if lockpickFrame then
		local lockpickNo = findFirstDescendantByName(lockpickFrame, "No")
		if lockpickNo and lockpickNo:IsA("GuiObject") then
			connectButton(lockpickNo, function()
				setGuiVisible(jobsGui, false)
				showJobSelection()
			end)
		end

		local lockpickClose = findFirstDescendantByName(lockpickFrame, "CloseButton")
		if lockpickClose and lockpickClose:IsA("GuiObject") then
			connectButton(lockpickClose, function()
				setGuiVisible(jobsGui, false)
				showJobSelection()
			end)
		end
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
	local selectedPreviewLevel = nil
	local minorGoalsByLevel = {}
	local majorCardsByLevel = {}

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
	local currentProgressionMini = progressionBg and findFirstDescendantByName(progressionBg, "CurrentProgressionMini")
	local currentProgressionBg  = findFirstDescendantByName(skillProgressionFrame, "CurrentProgressionBG")
	local currentJobIconRoot    = skillProgressionFrame
	local currentLevelText      = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "TextLabel")
	local gain1Label            = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Gain1")
	local gain2Label            = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Gain2")
	local gain3Label            = currentProgressionBg and findFirstDescendantByName(currentProgressionBg, "Gain3")
	local LEVELS_PER_MAJOR      = 5
	local MAX_LEVEL             = math.max(1, JobConfig.MAX_LEVEL or 40)
	local TRACK_SIDE_PADDING    = 28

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
	allIconNames.BGICON = true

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

	local rewardPreviewLevelsByJob = {
		fishing = {
			[15] = true,
			[25] = true,
			[35] = true,
			[40] = true,
		},
		hacking = {
			[5] = true,
			[15] = true,
			[25] = true,
			[35] = true,
			[40] = true,
		},
	}

	local function setGainText(label, text)
		if label and label:IsA("TextLabel") then
			label.Text = text
		end
	end

	local function setLevelDisplayText(label, level)
		setGainText(label, tostring(math.max(0, math.floor(tonumber(level) or 0))))
	end

	local function setLabelFrame(label, position, size, yOffset, extraHeight, textSize)
		if not (label and label:IsA("TextLabel")) then
			return
		end
		label.Position = UDim2.new(position.X.Scale, position.X.Offset, position.Y.Scale, position.Y.Offset + yOffset)
		label.Size = UDim2.new(size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset + extraHeight)
		label.TextWrapped = true
		label.TextYAlignment = Enum.TextYAlignment.Top
		if textSize then
			label.TextSize = textSize
		end
	end

	local function setDetailPanelVisible(visible)
		if currentProgressionBg and currentProgressionBg:IsA("GuiObject") then
			currentProgressionBg.Visible = visible == true
		end
	end

	local function getPreviewRange(requiredLevel)
		local level = math.max(1, math.floor(tonumber(requiredLevel) or 1))
		if level >= MAX_LEVEL then
			return MAX_LEVEL, MAX_LEVEL
		end
		return math.max(0, level - LEVELS_PER_MAJOR), math.max(0, level - 1)
	end

	local function getGoalTemplate()
		if not progressionBg then
			return nil
		end
		for _, child in ipairs(progressionBg:GetChildren()) do
			if child:IsA("GuiObject") and string.match(child.Name, "^ProgressionGoal") then
				return child
			end
		end
		return nil
	end

	local function getMiniTemplate()
		if currentProgressionMini and currentProgressionMini:IsA("GuiObject") then
			return currentProgressionMini
		end
		return nil
	end

	local function estimateWidth(guiObject, fallback)
		if not guiObject or not guiObject:IsA("GuiObject") then
			return fallback
		end
		if guiObject.AbsoluteSize.X > 0 then
			return guiObject.AbsoluteSize.X
		end
		if guiObject.Size.X.Offset > 0 then
			return guiObject.Size.X.Offset
		end
		return fallback
	end

	local baseGoalTemplate = getGoalTemplate()
	local baseMiniTemplate = getMiniTemplate()
	local baseTrackWidth = math.max(1, progressionBg and progressionBg.AbsoluteSize.X > 0 and progressionBg.AbsoluteSize.X or 520)
	local baseGoalWidth = estimateWidth(baseGoalTemplate, 18)
	local baseMiniWidth = estimateWidth(baseMiniTemplate, 180)
	local baseGoalSize = baseGoalTemplate and baseGoalTemplate.Size or UDim2.new(0, 18, 0, 18)
	local baseMiniSize = baseMiniTemplate and baseMiniTemplate.Size or UDim2.new(0, 180, 0, 120)
	local baseMiniGain1Label = baseMiniTemplate and findFirstDescendantByName(baseMiniTemplate, "Gain1")
	local baseMiniGain2Label = baseMiniTemplate and findFirstDescendantByName(baseMiniTemplate, "Gain2")
	local baseMiniGain3Label = baseMiniTemplate and findFirstDescendantByName(baseMiniTemplate, "Gain3")
	local baseMiniGain1Position = baseMiniGain1Label and baseMiniGain1Label.Position or UDim2.new(0, 0, 0, 0)
	local baseMiniGain2Position = baseMiniGain2Label and baseMiniGain2Label.Position or UDim2.new(0, 0, 0, 0)
	local baseMiniGain3Position = baseMiniGain3Label and baseMiniGain3Label.Position or UDim2.new(0, 0, 0, 0)
	local baseMiniGain1Size = baseMiniGain1Label and baseMiniGain1Label.Size or UDim2.new(0, 0, 0, 0)
	local baseMiniGain2Size = baseMiniGain2Label and baseMiniGain2Label.Size or UDim2.new(0, 0, 0, 0)
	local baseMiniGain3Size = baseMiniGain3Label and baseMiniGain3Label.Size or UDim2.new(0, 0, 0, 0)
	local baseDetailGain1Position = gain1Label and gain1Label.Position or UDim2.new(0, 0, 0, 0)
	local baseDetailGain2Position = gain2Label and gain2Label.Position or UDim2.new(0, 0, 0, 0)
	local baseDetailGain3Position = gain3Label and gain3Label.Position or UDim2.new(0, 0, 0, 0)
	local baseDetailGain1Size = gain1Label and gain1Label.Size or UDim2.new(0, 0, 0, 0)
	local baseDetailGain2Size = gain2Label and gain2Label.Size or UDim2.new(0, 0, 0, 0)
	local baseDetailGain3Size = gain3Label and gain3Label.Size or UDim2.new(0, 0, 0, 0)
	local TRACK_RIGHT_PADDING = math.max(math.floor(baseMiniWidth * 1.3), 160)
	local MAJOR_LEVEL_BUFFER = math.max(math.floor(baseGoalWidth * 2.1), 34)
	local TRACK_SPACING_MULTIPLIER = 1.2
	local EXTRA_LEVEL_SPACING = 14

	local function getTrackHost()
		if progressionBg and progressionBg.Parent and progressionBg.Parent:IsA("ScrollingFrame") then
			return progressionBg.Parent
		end
		return nil
	end

	local function getTrackMetrics()
		local stepPx = math.max(
			math.floor(baseGoalWidth * 2 * TRACK_SPACING_MULTIPLIER) + EXTRA_LEVEL_SPACING,
			math.floor((baseGoalWidth + 10) * TRACK_SPACING_MULTIPLIER) + EXTRA_LEVEL_SPACING,
			28
		)
		local majorBuffer = math.max(math.floor(MAJOR_LEVEL_BUFFER * TRACK_SPACING_MULTIPLIER), MAJOR_LEVEL_BUFFER)
		local majorBufferCount = math.max(0, math.floor((MAX_LEVEL - 1) / LEVELS_PER_MAJOR))
		local totalWidth = TRACK_SIDE_PADDING + ((MAX_LEVEL - 1) * stepPx) + (majorBufferCount * majorBuffer) + (majorBuffer * 0.5)
		return {
			goalWidth = baseGoalWidth,
			miniWidth = baseMiniWidth,
			majorBuffer = majorBuffer,
			stepPx = stepPx,
			totalWidth = totalWidth,
		}
	end

	local function getTrackXForProgressUnits(progressUnits)
		local metrics = getTrackMetrics()
		local clampedUnits = math.clamp(progressUnits, 1, MAX_LEVEL)
		local wholeLevel = math.floor(clampedUnits)
		local nextLevel = math.min(MAX_LEVEL, wholeLevel + 1)
		local alpha = clampedUnits - wholeLevel

		local function getLevelX(level)
			local clampedLevel = math.clamp(math.floor(level), 1, MAX_LEVEL)
			local zeroBasedLevel = clampedLevel - 1
			local completedMajorBreaks = math.floor(zeroBasedLevel / LEVELS_PER_MAJOR)
			local x = TRACK_SIDE_PADDING + (zeroBasedLevel * metrics.stepPx) + (completedMajorBreaks * metrics.majorBuffer)
			if clampedLevel % LEVELS_PER_MAJOR == 0 then
				x += metrics.majorBuffer * 0.5
			end
			return x
		end

		if wholeLevel >= MAX_LEVEL then
			return getLevelX(MAX_LEVEL)
		end

		local startX = getLevelX(wholeLevel)
		local endX = getLevelX(nextLevel)
		return startX + ((endX - startX) * alpha)
	end

	local function applyTrackStretchCompensation(guiObject, templateSize)
		if not guiObject or not guiObject:IsA("GuiObject") then
			return
		end
		local currentTrackWidth = progressionBg and progressionBg.AbsoluteSize.X or 0
		if currentTrackWidth <= 0 then
			currentTrackWidth = getTrackMetrics().totalWidth
		end
		local widthRatio = math.min(1, baseTrackWidth / math.max(1, currentTrackWidth))
		guiObject.Size = UDim2.new(templateSize.X.Scale * widthRatio, templateSize.X.Offset, templateSize.Y.Scale, templateSize.Y.Offset)
	end

	local function applyCompactDescriptionLayout(line1Label, line2Label, line3Label)
		setLabelFrame(line1Label, baseMiniGain1Position, baseMiniGain1Size, 0, 8, 11)
		setLabelFrame(line2Label, baseMiniGain2Position, baseMiniGain2Size, 8, 8, 11)
		setLabelFrame(line3Label, baseMiniGain3Position, baseMiniGain3Size, 16, 10, 11)
	end

	local function applyDetailDescriptionLayout()
		setLabelFrame(gain1Label, baseDetailGain1Position, baseDetailGain1Size, 0, 10)
		setLabelFrame(gain2Label, baseDetailGain2Position, baseDetailGain2Size, 10, 10)
		setLabelFrame(gain3Label, baseDetailGain3Position, baseDetailGain3Size, 20, 12)
	end

	local function syncTrackExtent()
		if not progressionBg or not progressionBg:IsA("GuiObject") then
			return
		end
		local metrics = getTrackMetrics()
		progressionBg.Size = UDim2.new(0, metrics.totalWidth, progressionBg.Size.Y.Scale, progressionBg.Size.Y.Offset)
		local host = getTrackHost()
		if host then
			host.CanvasSize = UDim2.new(0, metrics.totalWidth + TRACK_RIGHT_PADDING, 0, 0)
		end
	end

	local getTrackXForLevel
	local getCurrentLevel

	local function scrollTrackToCurrentLevel(snapshot, jobId)
		local host = getTrackHost()
		if not host then
			return
		end
		local currentLevel = math.max(1, getCurrentLevel(snapshot, jobId))
		local currentX = getTrackXForLevel(currentLevel)
		local viewportWidth = host.AbsoluteSize.X > 0 and host.AbsoluteSize.X or 0
		local canvasWidth = host.CanvasSize.X.Offset
		local maxCanvasX = math.max(0, canvasWidth - viewportWidth)
		local targetX = math.clamp(math.floor(math.max(0, currentX - TRACK_SIDE_PADDING)), 0, maxCanvasX)
		host.CanvasPosition = Vector2.new(targetX, host.CanvasPosition.Y)
	end

	local function getJobState(snapshot, jobId)
		local jobs = snapshot and snapshot.jobs
		local state = jobs and jobs[jobId]
		if typeof(state) ~= "table" then
			return nil
		end
		return state
	end

	getCurrentLevel = function(snapshot, jobId)
		local state = getJobState(snapshot, jobId)
		if not state then return 0 end
		return math.max(0, math.floor(state.level or 0))
	end

	local function getCurrentProgressUnits(snapshot, jobId)
		local state = getJobState(snapshot, jobId)
		local currentLevel = math.max(1, math.floor(state and state.level or 1))
		local xpProgress = math.max(0, math.floor(state and state.xpProgress or 0))
		local xpForNextLevel = math.max(1, math.floor(state and state.xpForNextLevel or 1))
		if currentLevel >= MAX_LEVEL then
			return MAX_LEVEL
		end
		return math.clamp(currentLevel + math.clamp(xpProgress / xpForNextLevel, 0, 1), 0, MAX_LEVEL)
	end

	local function getNextMajorPreviewLevel(snapshot, jobId)
		local currentLevel = math.max(1, getCurrentLevel(snapshot, jobId))
		return math.min(MAX_LEVEL, math.max(LEVELS_PER_MAJOR, math.ceil(currentLevel / LEVELS_PER_MAJOR) * LEVELS_PER_MAJOR))
	end

	getTrackXForLevel = function(level)
		return getTrackXForProgressUnits(level)
	end

	local function getTrackXForProgress(snapshot, jobId)
		local progressUnits = getCurrentProgressUnits(snapshot, jobId)
		local metrics = getTrackMetrics()
		if progressUnits >= MAX_LEVEL then
			return getTrackXForProgressUnits(MAX_LEVEL)
		end
		return getTrackXForProgressUnits(progressUnits)
	end

	local function positionGuiOnTrack(guiObject, xOffset)
		if not progressionBg or not progressionBg:IsA("GuiObject") or not guiObject or not guiObject:IsA("GuiObject") then
			return
		end
		guiObject.AnchorPoint = Vector2.new(0.5, 0.5)
		local trackWidth = progressionBg.AbsoluteSize.X
		if trackWidth <= 0 then
			trackWidth = getTrackMetrics().totalWidth
		end
		local clampedX = math.clamp(xOffset, TRACK_SIDE_PADDING, math.max(TRACK_SIDE_PADDING, trackWidth))
		guiObject.Position = UDim2.new(clampedX / trackWidth, 0, 0.5, 0)
	end

	local function applyIconVisibility(iconParent, jobId)
		if not iconParent then return end
		local allowedNames = {}
		for _, iconName in ipairs(jobId and jobIdToIconNames[jobId] or {}) do
			allowedNames[iconName] = true
		end
		if jobId ~= nil then
			allowedNames.BGICON = true
		end
		for _, child in ipairs(iconParent:GetDescendants()) do
			if (child:IsA("ImageLabel") or child:IsA("ImageButton")) and allIconNames[child.Name] then
				child.Visible = (jobId ~= nil and allowedNames[child.Name] == true)
			end
		end
	end

	local function applySelectedJobIconVisibility(iconParent, jobId)
		if not iconParent then return end
		local allowedNames = {}
		for _, iconName in ipairs(jobId and jobIdToIconNames[jobId] or {}) do
			allowedNames[iconName] = true
		end
		if jobId ~= nil then
			allowedNames.BGICON = true
		end
		for _, child in ipairs(iconParent:GetChildren()) do
			if (child:IsA("ImageLabel") or child:IsA("ImageButton")) and allIconNames[child.Name] then
				child.Visible = (jobId ~= nil and allowedNames[child.Name] == true)
			end
		end
	end

	local function previewHasRewardIcon(jobId, neededLevel)
		local rewardLevels = rewardPreviewLevelsByJob[jobId]
		return rewardLevels ~= nil and rewardLevels[neededLevel] == true
	end

	local function getPreviewIconJobId(jobId, neededLevel)
		if previewHasRewardIcon(jobId, neededLevel) then
			return jobId
		end
		return nil
	end

	local function buildPreviewLines(jobId, neededLevel)
		local startRange, endRange = getPreviewRange(neededLevel)
		local tierKey = (startRange == endRange) and tostring(endRange)
			or string.format("%d-%d", startRange, endRange)
		local copySet = tierCopyByJob[jobId]
		local tierCopy = copySet and copySet[tierKey] or nil
		if tierCopy then
			return tierCopy[1] or "", tierCopy[2] or "", tierCopy[3] or ""
		end

		local jobData = JobConfig.Jobs[jobId]
		local unlockedAtLevel = {}
		if jobData and typeof(jobData) == "table" and typeof(jobData.skills) == "table" then
			for _, skill in ipairs(jobData.skills) do
				if typeof(skill) == "table" and tonumber(skill.requiredLevel) == neededLevel then
					table.insert(unlockedAtLevel, string.format("- Unlock: %s", tostring(skill.name or skill.id or "Skill")))
				end
			end
		end

		local areaText = JobConfig.getCurrentArea(jobId, neededLevel)
		local bonusPct = JobConfig.getPayoutBonusPercent(jobId, neededLevel)
		local line1 = unlockedAtLevel[1] or string.format("- Area: %s", tostring(areaText))
		local line2 = unlockedAtLevel[2] or (bonusPct > 0 and string.format("- +%d%% payout bonus", bonusPct) or string.format("- Unlock at level %d", neededLevel))
		local line3 = unlockedAtLevel[3] or "- Keep leveling for next unlock"
		return line1, line2, line3
	end

	local function populateMajorCard(card, snapshot, jobId, level)
		if not card or not card:IsA("GuiObject") then
			return
		end
		applyTrackStretchCompensation(card, baseMiniSize)
		applyIconVisibility(card, getPreviewIconJobId(jobId, level))
		local levelBg = findFirstDescendantByName(card, "LevelBG")
		local textLabel = (levelBg and findFirstDescendantByName(levelBg, "TextLabel")) or findFirstDescendantByName(card, "TextLabel")
		local line1Label = findFirstDescendantByName(card, "Gain1")
		local line2Label = findFirstDescendantByName(card, "Gain2")
		local line3Label = findFirstDescendantByName(card, "Gain3")
		setLevelDisplayText(textLabel, level)
		applyCompactDescriptionLayout(line1Label, line2Label, line3Label)
		local line1, line2, line3 = buildPreviewLines(jobId, level)
		setGainText(line1Label, line1)
		setGainText(line2Label, line2)
		setGainText(line3Label, line3)
		card:SetAttribute("GoalLevel", level)
	end

	local function ensureTimelineNodes()
		if not progressionBg then
			return
		end
		syncTrackExtent()
		local goalTemplate = getGoalTemplate()
		local miniTemplate = getMiniTemplate()
		if not goalTemplate or not miniTemplate then
			return
		end

		goalTemplate.Visible = false
		miniTemplate.Visible = false

		for level = 1, MAX_LEVEL do
			if level % LEVELS_PER_MAJOR == 0 then
				local card = majorCardsByLevel[level]
				if not card or card.Parent ~= progressionBg then
					card = miniTemplate:Clone()
					card.Name = string.format("CurrentProgressionMini%d", level)
					card.Visible = true
					card.Parent = progressionBg
					majorCardsByLevel[level] = card
				end
			else
				local goal = minorGoalsByLevel[level]
				if not goal or goal.Parent ~= progressionBg then
					goal = goalTemplate:Clone()
					goal.Name = string.format("ProgressionGoalDynamic%d", level)
					goal.Visible = true
					goal.Parent = progressionBg
					minorGoalsByLevel[level] = goal
				end
			end
		end
	end

	local function updateTimeline(snapshot)
		if not progressionBg then
			return
		end
		ensureTimelineNodes()
		if not selectedJobId then
			for _, goal in pairs(minorGoalsByLevel) do
				if goal then goal.Visible = false end
			end
			for _, card in pairs(majorCardsByLevel) do
				if card then card.Visible = false end
			end
			return
		end

		for level = 1, MAX_LEVEL do
			local xOffset = getTrackXForLevel(level)
			if level % LEVELS_PER_MAJOR == 0 then
				local card = majorCardsByLevel[level]
				if card then
					card.Visible = true
					positionGuiOnTrack(card, xOffset)
					populateMajorCard(card, snapshot, selectedJobId, level)
				end
			else
				local goal = minorGoalsByLevel[level]
				if goal then
					goal.Visible = true
					goal:SetAttribute("GoalLevel", level)
					applyTrackStretchCompensation(goal, baseGoalSize)
					positionGuiOnTrack(goal, xOffset)
					local met = getCurrentLevel(snapshot, selectedJobId) >= level
					local unmetIcon = goal:FindFirstChild("ProgressionGoalUnmet")
					local metIcon = goal:FindFirstChild("ProgressionGoalmet")
					if unmetIcon and unmetIcon:IsA("GuiObject") then unmetIcon.Visible = not met end
					if metIcon and metIcon:IsA("GuiObject") then metIcon.Visible = met end
				end
			end
		end
	end

	local function updateProgressFill(snapshot)
		if not (progressionFill and progressionFill:IsA("GuiObject")) then return end
		local fillWidth = 0
		if selectedJobId then
			fillWidth = getTrackXForProgress(snapshot, selectedJobId)
		end
		progressionFill.AnchorPoint = Vector2.new(0, 0.5)
		progressionFill.Position    = UDim2.new(0, 0, 0.5, 0)
		progressionFill.Size = UDim2.new(0, fillWidth, progressionFill.Size.Y.Scale, progressionFill.Size.Y.Offset)
	end

	local function updateGoalDetails(snapshot, previewLevel)
		setDetailPanelVisible(true)
		local neededLevel = math.max(1, math.floor(tonumber(previewLevel) or 1))
		applySelectedJobIconVisibility(currentJobIconRoot, selectedJobId)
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
		selectedPreviewLevel = neededLevel
		setLevelDisplayText(currentLevelText, neededLevel)
		applyDetailDescriptionLayout()
		local line1, line2, line3 = buildPreviewLines(selectedJobId, neededLevel)
		setGainText(gain1Label, line1)
		setGainText(gain2Label, line2)
		setGainText(gain3Label, line3)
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
		updateTimeline(snapshot)
		updateProgressFill(snapshot)
		if selectedJobId then
			local previewLevel = selectedPreviewLevel or getNextMajorPreviewLevel(snapshot, selectedJobId)
			selectedPreviewLevel = previewLevel
			if skillProgressionFrame.Visible then
				updateGoalDetails(snapshot, previewLevel)
			end
		end
	end

	levelsGuiRefreshers[levelsGui] = applyLevels
	ensureTimelineNodes()
	applyLevels(currentJobSnapshot)

	local function bindRowToProgression(rowName)
		local row = findFirstDescendantByName(levelsFrame, rowName)
		if row and row:IsA("GuiObject") then
			connectButton(row, function()
				selectedJobId = rowNameToJobId[rowName]
				selectedPreviewLevel = getNextMajorPreviewLevel(currentJobSnapshot, selectedJobId)
				updateTimeline(currentJobSnapshot)
				updateProgressFill(currentJobSnapshot)
				updateGoalDetails(currentJobSnapshot, selectedPreviewLevel)
				setPage(true)
				task.defer(function()
					scrollTrackToCurrentLevel(currentJobSnapshot, selectedJobId)
				end)
			end)
		end
	end

	bindRowToProgression("Fishing")
	bindRowToProgression("Hacking")
	bindRowToProgression("Thief")
	bindRowToProgression("Stamina")
	bindRowToProgression("Unemployed")

	if progressionBg then
		skillProgressionFrame.Active = true
		skillProgressionFrame.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			if not currentProgressionBg or not currentProgressionBg:IsA("GuiObject") or not currentProgressionBg.Visible then
				return
			end
			local p = input.Position
			local cardPos = currentProgressionBg.AbsolutePosition
			local cardSize = currentProgressionBg.AbsoluteSize
			local insideCard = p.X >= cardPos.X and p.X <= (cardPos.X + cardSize.X)
				and p.Y >= cardPos.Y and p.Y <= (cardPos.Y + cardSize.Y)
			if not insideCard then
				setDetailPanelVisible(false)
			end
		end)

		for level, goal in pairs(minorGoalsByLevel) do
			if goal and goal:IsA("GuiObject") then
				connectButton(goal, function()
					if not selectedJobId then return end
					updateGoalDetails(currentJobSnapshot, level)
				end)
			end
		end

		for level, card in pairs(majorCardsByLevel) do
			if card and card:IsA("GuiObject") then
				connectButton(card, function()
					if not selectedJobId then return end
					updateGoalDetails(currentJobSnapshot, level)
				end)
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
		connectButton(backButton, function()
			setDetailPanelVisible(false)
			setPage(false)
		end)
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
		selectedPreviewLevel = nil
		setPage(false)
		setDetailPanelVisible(false)
		updateTimeline(currentJobSnapshot)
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
	bindTaggedInventoryAction("BuyLockPIck", { action = "BuyPawnItem", itemId = "lockpick" })
	bindTaggedInventoryAction("BuyLockPick", { action = "BuyPawnItem", itemId = "lockpick" })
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
