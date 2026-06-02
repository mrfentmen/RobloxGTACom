local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local JobRemotes = require(ReplicatedStorage.Shared.JobRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder       = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local getSnapshotRemote  = remoteFolder:WaitForChild(JobRemotes.GetSnapshot)
local updatedRemote      = remoteFolder:WaitForChild(JobRemotes.Updated)

local currentSnapshot = nil

-- ── Colour palette ───────────────────────────────────────────────────────────
local C = {
	bg        = Color3.fromRGB(18,  22,  30),
	titleBar  = Color3.fromRGB(28,  36,  52),
	panel     = Color3.fromRGB(28,  36,  52),
	inputBg   = Color3.fromRGB(35,  42,  53),
	textMain  = Color3.fromRGB(220, 230, 255),
	textSub   = Color3.fromRGB(130, 155, 185),
	textAccent= Color3.fromRGB(160, 185, 255),
	jobGold   = Color3.fromRGB(255, 220, 100),
	xpBlue    = Color3.fromRGB(75,  140, 255),
	xpBgDark  = Color3.fromRGB(35,  46,  68),
	skillOn   = Color3.fromRGB(35,  55,  95),
	skillOff  = Color3.fromRGB(30,  35,  45),
	dotOn     = Color3.fromRGB(80,  180, 120),
	dotOff    = Color3.fromRGB(60,  70,  85),
	divider   = Color3.fromRGB(38,  48,  68),
	levelBadge= Color3.fromRGB(52,  88,  185),
}

-- ── ScreenGui ────────────────────────────────────────────────────────────────
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "PlayerProgressHud"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.IgnoreGuiInset = true
screenGui.Parent = playerGui

-- Backdrop
local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
backdrop.BackgroundTransparency = 0.5
backdrop.BorderSizePixel = 0
backdrop.Parent = screenGui

-- Main card
local card = Instance.new("Frame")
card.Size = UDim2.fromOffset(480, 400)
card.Position = UDim2.new(0.5, -240, 0.5, -200)
card.BackgroundColor3 = C.bg
card.BorderSizePixel = 0
card.Parent = screenGui
Instance.new("UICorner", card).CornerRadius = UDim.new(0, 14)

-- Title bar
local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 50)
titleBar.BackgroundColor3 = C.titleBar
titleBar.BorderSizePixel = 0
titleBar.Parent = card
Instance.new("UICorner", titleBar).CornerRadius = UDim.new(0, 14)
-- fill bottom corners on title bar
local titleFill = Instance.new("Frame")
titleFill.Size = UDim2.new(1, 0, 0, 14)
titleFill.Position = UDim2.fromOffset(0, 36)
titleFill.BackgroundColor3 = C.titleBar
titleFill.BorderSizePixel = 0
titleFill.Parent = titleBar

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -20, 1, 0)
titleLabel.Position = UDim2.fromOffset(18, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Player Progress"
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextColor3 = C.textMain
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 20
titleLabel.Parent = titleBar

local closeHint = Instance.new("TextLabel")
closeHint.Size = UDim2.fromOffset(90, 30)
closeHint.Position = UDim2.new(1, -100, 0.5, -15)
closeHint.BackgroundTransparency = 1
closeHint.Text = "[B] Close"
closeHint.TextColor3 = C.textSub
closeHint.Font = Enum.Font.Gotham
closeHint.TextSize = 13
closeHint.Parent = titleBar

-- ── Content area ─────────────────────────────────────────────────────────────
local content = Instance.new("Frame")
content.Size = UDim2.new(1, -28, 1, -66)
content.Position = UDim2.fromOffset(14, 58)
content.BackgroundTransparency = 1
content.Parent = card

-- Level badge (left block)
local levelBadge = Instance.new("Frame")
levelBadge.Size = UDim2.fromOffset(110, 110)
levelBadge.Position = UDim2.fromOffset(0, 0)
levelBadge.BackgroundColor3 = C.levelBadge
levelBadge.BorderSizePixel = 0
levelBadge.Parent = content
Instance.new("UICorner", levelBadge).CornerRadius = UDim.new(0, 12)

local levelWordLabel = Instance.new("TextLabel")
levelWordLabel.Size = UDim2.new(1, 0, 0, 24)
levelWordLabel.Position = UDim2.fromOffset(0, 16)
levelWordLabel.BackgroundTransparency = 1
levelWordLabel.Text = "LEVEL"
levelWordLabel.TextColor3 = Color3.fromRGB(160, 185, 255)
levelWordLabel.Font = Enum.Font.GothamBold
levelWordLabel.TextSize = 12
levelWordLabel.Parent = levelBadge

local levelNumber = Instance.new("TextLabel")
levelNumber.Name = "LevelNumber"
levelNumber.Size = UDim2.new(1, 0, 0, 60)
levelNumber.Position = UDim2.fromOffset(0, 34)
levelNumber.BackgroundTransparency = 1
levelNumber.Text = "1"
levelNumber.TextColor3 = Color3.fromRGB(255, 255, 255)
levelNumber.Font = Enum.Font.GothamBold
levelNumber.TextSize = 52
levelNumber.Parent = levelBadge

-- XP section (right of badge)
local xpSection = Instance.new("Frame")
xpSection.Size = UDim2.fromOffset(330, 110)
xpSection.Position = UDim2.fromOffset(126, 0)
xpSection.BackgroundTransparency = 1
xpSection.Parent = content

local xpTitle = Instance.new("TextLabel")
xpTitle.Size = UDim2.new(1, 0, 0, 20)
xpTitle.BackgroundTransparency = 1
xpTitle.Text = "EXPERIENCE"
xpTitle.TextXAlignment = Enum.TextXAlignment.Left
xpTitle.TextColor3 = C.textAccent
xpTitle.Font = Enum.Font.GothamBold
xpTitle.TextSize = 12
xpTitle.Parent = xpSection

local xpValueLabel = Instance.new("TextLabel")
xpValueLabel.Name = "XpValueLabel"
xpValueLabel.Size = UDim2.new(1, 0, 0, 34)
xpValueLabel.Position = UDim2.fromOffset(0, 20)
xpValueLabel.BackgroundTransparency = 1
xpValueLabel.Text = "0 / 100 XP"
xpValueLabel.TextXAlignment = Enum.TextXAlignment.Left
xpValueLabel.TextColor3 = C.textMain
xpValueLabel.Font = Enum.Font.GothamSemibold
xpValueLabel.TextSize = 22
xpValueLabel.Parent = xpSection

local xpBarBg = Instance.new("Frame")
xpBarBg.Size = UDim2.new(1, 0, 0, 14)
xpBarBg.Position = UDim2.fromOffset(0, 60)
xpBarBg.BackgroundColor3 = C.xpBgDark
xpBarBg.BorderSizePixel = 0
xpBarBg.ClipsDescendants = true
xpBarBg.Parent = xpSection
Instance.new("UICorner", xpBarBg).CornerRadius = UDim.new(0, 7)

local xpBarFill = Instance.new("Frame")
xpBarFill.Name = "XpBarFill"
xpBarFill.Size = UDim2.new(0, 0, 1, 0)
xpBarFill.BackgroundColor3 = C.xpBlue
xpBarFill.BorderSizePixel = 0
xpBarFill.Parent = xpBarBg
Instance.new("UICorner", xpBarFill).CornerRadius = UDim.new(0, 7)

local xpNextLabel = Instance.new("TextLabel")
xpNextLabel.Name = "XpNextLabel"
xpNextLabel.Size = UDim2.new(1, 0, 0, 18)
xpNextLabel.Position = UDim2.fromOffset(0, 80)
xpNextLabel.BackgroundTransparency = 1
xpNextLabel.Text = "100 XP to next level"
xpNextLabel.TextXAlignment = Enum.TextXAlignment.Left
xpNextLabel.TextColor3 = C.textSub
xpNextLabel.Font = Enum.Font.Gotham
xpNextLabel.TextSize = 13
xpNextLabel.Parent = xpSection

-- Divider 1
local function makeDivider(parent, y)
	local d = Instance.new("Frame")
	d.Size = UDim2.new(1, 0, 0, 1)
	d.Position = UDim2.fromOffset(0, y)
	d.BackgroundColor3 = C.divider
	d.BorderSizePixel = 0
	d.Parent = parent
end
makeDivider(content, 122)

-- Job row
local jobKeyLabel = Instance.new("TextLabel")
jobKeyLabel.Size = UDim2.fromOffset(44, 24)
jobKeyLabel.Position = UDim2.fromOffset(0, 134)
jobKeyLabel.BackgroundTransparency = 1
jobKeyLabel.Text = "JOB"
jobKeyLabel.TextXAlignment = Enum.TextXAlignment.Left
jobKeyLabel.TextColor3 = C.textAccent
jobKeyLabel.Font = Enum.Font.GothamBold
jobKeyLabel.TextSize = 12
jobKeyLabel.Parent = content

local jobNameLabel = Instance.new("TextLabel")
jobNameLabel.Name = "JobNameLabel"
jobNameLabel.Size = UDim2.fromOffset(340, 26)
jobNameLabel.Position = UDim2.fromOffset(48, 132)
jobNameLabel.BackgroundTransparency = 1
jobNameLabel.Text = "Civilian"
jobNameLabel.TextXAlignment = Enum.TextXAlignment.Left
jobNameLabel.TextColor3 = C.jobGold
jobNameLabel.Font = Enum.Font.GothamSemibold
jobNameLabel.TextSize = 20
jobNameLabel.Parent = content

local jobDescLabel = Instance.new("TextLabel")
jobDescLabel.Name = "JobDescLabel"
jobDescLabel.Size = UDim2.new(1, 0, 0, 18)
jobDescLabel.Position = UDim2.fromOffset(0, 160)
jobDescLabel.BackgroundTransparency = 1
jobDescLabel.Text = ""
jobDescLabel.TextXAlignment = Enum.TextXAlignment.Left
jobDescLabel.TextColor3 = C.textSub
jobDescLabel.Font = Enum.Font.Gotham
jobDescLabel.TextSize = 13
jobDescLabel.Parent = content

-- Divider 2
makeDivider(content, 188)

-- Skills header
local skillsHeader = Instance.new("TextLabel")
skillsHeader.Size = UDim2.new(1, 0, 0, 22)
skillsHeader.Position = UDim2.fromOffset(0, 196)
skillsHeader.BackgroundTransparency = 1
skillsHeader.Text = "SKILLS"
skillsHeader.TextXAlignment = Enum.TextXAlignment.Left
skillsHeader.TextColor3 = C.textAccent
skillsHeader.Font = Enum.Font.GothamBold
skillsHeader.TextSize = 12
skillsHeader.Parent = content

-- Skills container
local skillsContainer = Instance.new("ScrollingFrame")
skillsContainer.Name = "SkillsContainer"
skillsContainer.Size = UDim2.new(1, 0, 0, 110)
skillsContainer.Position = UDim2.fromOffset(0, 222)
skillsContainer.BackgroundTransparency = 1
skillsContainer.BorderSizePixel = 0
skillsContainer.CanvasSize = UDim2.fromOffset(0, 0)
skillsContainer.AutomaticCanvasSize = Enum.AutomaticSize.Y
skillsContainer.ScrollBarThickness = 6
skillsContainer.ScrollBarImageColor3 = C.divider
skillsContainer.Parent = content

local skillsGrid = Instance.new("UIGridLayout")
skillsGrid.CellSize = UDim2.fromOffset(144, 30)
skillsGrid.CellPadding = UDim2.fromOffset(6, 6)
skillsGrid.FillDirection = Enum.FillDirection.Horizontal
skillsGrid.SortOrder = Enum.SortOrder.LayoutOrder
skillsGrid.Parent = skillsContainer

-- ── Helper: rebuild skill chips ───────────────────────────────────────────────
local function rebuildSkills(snapshot)
	for _, child in ipairs(skillsContainer:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end
	if not snapshot then return end

	local jobDef = JobConfig.Jobs[snapshot.jobId]
	if not jobDef then return end

	local unlockedSet = {}
	for _, skillId in ipairs(snapshot.unlockedSkills) do
		unlockedSet[skillId] = true
	end

	for i, skill in ipairs(jobDef.skills) do
		local isOn = unlockedSet[skill.id] == true

		local chip = Instance.new("Frame")
		chip.BackgroundColor3 = isOn and C.skillOn or C.skillOff
		chip.BorderSizePixel = 0
		chip.LayoutOrder = i
		chip.Parent = skillsContainer
		Instance.new("UICorner", chip).CornerRadius = UDim.new(0, 6)

		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(8, 8)
		dot.Position = UDim2.fromOffset(8, 11)
		dot.BackgroundColor3 = isOn and C.dotOn or C.dotOff
		dot.BorderSizePixel = 0
		dot.Parent = chip
		Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Size = UDim2.new(1, -24, 1, 0)
		nameLabel.Position = UDim2.fromOffset(22, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Text = string.format("Lv %d  %s", skill.requiredLevel, skill.name)
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextColor3 = isOn and C.textMain or C.textSub
		nameLabel.Font = isOn and Enum.Font.GothamSemibold or Enum.Font.Gotham
		nameLabel.TextSize = 13
		nameLabel.Parent = chip
	end
end

-- ── Apply snapshot to UI ──────────────────────────────────────────────────────
local function applySnapshot(snapshot)
	currentSnapshot = snapshot
	if not snapshot then return end

	local activeJob = snapshot.activeJob
	if not activeJob then
		return
	end

	local level = activeJob.level
	local xpProgress = activeJob.xpProgress
	local xpForNext = activeJob.xpForNextLevel
	local isMax = level >= JobConfig.MAX_LEVEL

	levelNumber.Text = tostring(level)

	if isMax then
		xpValueLabel.Text = "MAX LEVEL"
		xpNextLabel.Text = ""
		local tw = TweenService:Create(xpBarFill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { Size = UDim2.new(1, 0, 1, 0) })
		tw:Play()
	else
		xpValueLabel.Text = string.format("%d / %d XP", xpProgress, xpForNext)
		xpNextLabel.Text = string.format("%d XP to next level", xpForNext - xpProgress)
		local fraction = xpForNext > 0 and math.clamp(xpProgress / xpForNext, 0, 1) or 0
		local tw = TweenService:Create(xpBarFill, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { Size = UDim2.new(fraction, 0, 1, 0) })
		tw:Play()
	end

	local jobDef = JobConfig.Jobs[activeJob.jobId]
	if jobDef then
		jobNameLabel.Text = jobDef.displayName
		jobDescLabel.Text = activeJob.progressSummary
	else
		jobNameLabel.Text = "Unknown"
		jobDescLabel.Text = ""
	end

	rebuildSkills(activeJob)
end

-- ── Remote hookup ─────────────────────────────────────────────────────────────
task.spawn(function()
	local snapshot = getSnapshotRemote:InvokeServer()
	applySnapshot(snapshot)
end)

updatedRemote.OnClientEvent:Connect(function(snapshot)
	applySnapshot(snapshot)
end)

-- ── B key toggle ──────────────────────────────────────────────────────────────
if RunService:IsStudio() then
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		if input.KeyCode == Enum.KeyCode.B then
			screenGui.Enabled = not screenGui.Enabled
		end
	end)
end
