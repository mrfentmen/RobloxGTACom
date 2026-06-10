local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)
local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local AdminConfig = require(ReplicatedStorage.Shared.AdminConfig)
local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local JobRemotes = require(ReplicatedStorage.Shared.JobRemotes)
local ProductConfig = require(ReplicatedStorage.Shared.ProductConfig)
local SubscriptionConfig = require(ReplicatedStorage.Shared.SubscriptionConfig)
local GamePassConfig = require(ReplicatedStorage.Shared.GamePassConfig)
local AdminPurchaseRemotes = require(ReplicatedStorage.Shared.AdminPurchaseRemotes)

local localPlayer = Players.LocalPlayer
local FPS_HUD_ATTRIBUTE_NAME = "EnableTempPerfHud"
local HUD_DEBUG_SUMMARY_ATTRIBUTE = "GuiHudDebugSummary"
local HUD_DEBUG_PROFILE_ATTRIBUTE = "GuiHudDebugProfile"
local HUD_DEBUG_VIEWPORT_ATTRIBUTE = "GuiHudDebugViewport"
local HUD_DEBUG_INPUT_ATTRIBUTE = "GuiHudDebugInput"

if not RunService:IsStudio() and not AdminConfig.isAdmin(localPlayer.UserId) then
	return
end

local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local actionRemote = remoteFolder:WaitForChild(InventoryRemotes.Action)

local moneyRemoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local moneyActionRemote = moneyRemoteFolder:WaitForChild(MoneyRemotes.Action)

local jobRemoteFolder = ReplicatedStorage:WaitForChild(JobRemotes.FolderName)
local jobActionRemote = jobRemoteFolder:WaitForChild(JobRemotes.Action)

local adminPurchaseFolder = ReplicatedStorage:WaitForChild(AdminPurchaseRemotes.FolderName)
local adminPurchaseActionRemote = adminPurchaseFolder:WaitForChild(AdminPurchaseRemotes.Action)

local function themeColor(r, g, b)
	return Color3.fromRGB(r, g, b)
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "DevAdminPanel"
screenGui.ResetOnSpawn = false
screenGui.Enabled = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "Root"
root.Size = UDim2.fromOffset(510, 430)
root.Position = UDim2.new(0.5, -255, 0.5, -215)
root.BackgroundColor3 = themeColor(22, 27, 34)
root.BorderSizePixel = 0
root.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = root

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 30)
title.Position = UDim2.fromOffset(10, 8)
title.BackgroundTransparency = 1
title.Text = "Dev Admin Panel (F8)"
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = themeColor(230, 238, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.Parent = root

local subtitle = Instance.new("TextLabel")
subtitle.Size = UDim2.new(1, -20, 0, 20)
subtitle.Position = UDim2.fromOffset(10, 36)
subtitle.BackgroundTransparency = 1
subtitle.Text = "Admins and Studio only. Split tabs for cleaner testing."
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.TextColor3 = themeColor(160, 170, 190)
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 12
subtitle.Parent = root

local generalPage = Instance.new("Frame")
generalPage.Name = "GeneralPage"
generalPage.BackgroundTransparency = 1
generalPage.Position = UDim2.fromOffset(0, 64)
generalPage.Size = UDim2.new(1, 0, 1, -88)
generalPage.Parent = root

local weaponsPage = Instance.new("Frame")
weaponsPage.Name = "WeaponsPage"
weaponsPage.BackgroundTransparency = 1
weaponsPage.Position = UDim2.fromOffset(0, 64)
weaponsPage.Size = UDim2.new(1, 0, 1, -88)
weaponsPage.Visible = false
weaponsPage.Parent = root

local jobsPage = Instance.new("Frame")
jobsPage.Name = "JobsPage"
jobsPage.BackgroundTransparency = 1
jobsPage.Position = UDim2.fromOffset(0, 64)
jobsPage.Size = UDim2.new(1, 0, 1, -88)
jobsPage.Visible = false
jobsPage.Parent = root

local hudPage = Instance.new("Frame")
hudPage.Name = "HudPage"
hudPage.BackgroundTransparency = 1
hudPage.Position = UDim2.fromOffset(0, 64)
hudPage.Size = UDim2.new(1, 0, 1, -88)
hudPage.Visible = false
hudPage.Parent = root

local storePage = Instance.new("Frame")
storePage.Name = "StorePage"
storePage.BackgroundTransparency = 1
storePage.Position = UDim2.fromOffset(0, 64)
storePage.Size = UDim2.new(1, 0, 1, -88)
storePage.Visible = false
storePage.Parent = root

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -20, 0, 24)
statusLabel.Position = UDim2.fromOffset(10, 400)
statusLabel.BackgroundTransparency = 1
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextColor3 = themeColor(145, 220, 145)
statusLabel.Text = "Ready"
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.Parent = root

local function createLabel(parent, text, y)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -20, 0, 18)
	label.Position = UDim2.fromOffset(10, y)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = themeColor(205, 215, 230)
	label.Font = Enum.Font.GothamSemibold
	label.TextSize = 13
	label.Parent = parent
	return label
end

local function createTextBox(parent, placeholder, x, y, width)
	local box = Instance.new("TextBox")
	box.Size = UDim2.fromOffset(width, 30)
	box.Position = UDim2.fromOffset(x, y)
	box.BackgroundColor3 = themeColor(35, 42, 53)
	box.TextColor3 = themeColor(240, 245, 255)
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = themeColor(140, 155, 180)
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.Font = Enum.Font.Gotham
	box.TextSize = 13
	box.ClearTextOnFocus = false
	box.BorderSizePixel = 0
	box.Parent = parent

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 6)
	boxCorner.Parent = box

	return box
end

local function createButton(parent, text, x, y, width, color)
	local button = Instance.new("TextButton")
	button.Size = UDim2.fromOffset(width, 30)
	button.Position = UDim2.fromOffset(x, y)
	button.BackgroundColor3 = color
	button.TextColor3 = themeColor(245, 250, 255)
	button.Text = text
	button.Font = Enum.Font.GothamSemibold
	button.TextSize = 13
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Parent = parent

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 6)
	buttonCorner.Parent = button

	return button
end

local generalTabButton = createButton(root, "General", 236, 10, 54, themeColor(73, 121, 206))
local weaponsTabButton = createButton(root, "Weapons", 292, 10, 58, themeColor(52, 63, 81))
local jobsTabButton    = createButton(root, "Jobs",    352, 10, 40, themeColor(52, 63, 81))
local storeTabButton   = createButton(root, "Store",   394, 10, 52, themeColor(52, 63, 81))
local hudTabButton     = createButton(root, "HUD",     448, 10, 52, themeColor(52, 63, 81))

local function setTab(activeName)
	generalPage.Visible = activeName == "general"
	weaponsPage.Visible = activeName == "weapons"
	jobsPage.Visible    = activeName == "jobs"
	storePage.Visible   = activeName == "store"
	hudPage.Visible     = activeName == "hud"
	generalTabButton.BackgroundColor3 = activeName == "general" and themeColor(73, 121, 206) or themeColor(52, 63, 81)
	weaponsTabButton.BackgroundColor3 = activeName == "weapons" and themeColor(73, 121, 206) or themeColor(52, 63, 81)
	jobsTabButton.BackgroundColor3    = activeName == "jobs"    and themeColor(73, 121, 206) or themeColor(52, 63, 81)
	storeTabButton.BackgroundColor3   = activeName == "store"   and themeColor(73, 121, 206) or themeColor(52, 63, 81)
	hudTabButton.BackgroundColor3     = activeName == "hud"     and themeColor(73, 121, 206) or themeColor(52, 63, 81)
end

generalTabButton.MouseButton1Click:Connect(function()
	setTab("general")
end)
weaponsTabButton.MouseButton1Click:Connect(function()
	setTab("weapons")
end)
jobsTabButton.MouseButton1Click:Connect(function()
	setTab("jobs")
end)
storeTabButton.MouseButton1Click:Connect(function()
	setTab("store")
end)
hudTabButton.MouseButton1Click:Connect(function()
	setTab("hud")
end)

createLabel(generalPage, "Target Player", 6)
local targetBox = createTextBox(generalPage, "me", 10, 28, 400)
targetBox.Text = "me"
local fpsDebugButton = createButton(generalPage, "FPS HUD: ON", 415, 28, 85, themeColor(47, 155, 91))

createLabel(generalPage, "Spawn Item", 68)
local itemBox = createTextBox(generalPage, "item id", 10, 90, 250)
itemBox.Text = "cash"
local itemAmountBox = createTextBox(generalPage, "amount", 270, 90, 70)
itemAmountBox.Text = "1"
local spawnItemButton = createButton(generalPage, "Spawn", 345, 90, 65, themeColor(58, 119, 208))

createLabel(generalPage, "Money", 130)
local moneyAmountBox = createTextBox(generalPage, "money amount", 10, 152, 170)
moneyAmountBox.Text = "100"
local addMoneyButton = createButton(generalPage, "Add Money", 190, 152, 80, themeColor(47, 155, 91))
local addShieldButton = createButton(generalPage, "Add Shield", 275, 152, 85, themeColor(60, 120, 200))
local damageAmountBox = createTextBox(generalPage, "dmg", 365, 152, 40)
damageAmountBox.Text = "25"
local takeDamageButton = createButton(generalPage, "Take Damage", 410, 152, 95, themeColor(170, 58, 58))

createLabel(generalPage, "States", 192)
local normalButton = createButton(generalPage, "Normal", 10, 214, 75, themeColor(58, 119, 208))
local injuredButton = createButton(generalPage, "Injured", 90, 214, 75, themeColor(194, 133, 42))
local downedButton = createButton(generalPage, "Downed", 170, 214, 75, themeColor(176, 89, 55))
local frozenButton = createButton(generalPage, "Frozen", 250, 214, 75, themeColor(68, 144, 180))
local killButton = createButton(generalPage, "Kill", 330, 214, 80, themeColor(170, 58, 58))

createLabel(generalPage, "Quick Items", 254)
local quickItemNames = {}
for itemId, _ in pairs(InventoryConfig.Items) do
	table.insert(quickItemNames, itemId)
end
table.sort(quickItemNames)

local quickItemsLabel = Instance.new("TextLabel")
quickItemsLabel.Size = UDim2.new(1, -20, 0, 42)
quickItemsLabel.Position = UDim2.fromOffset(10, 276)
quickItemsLabel.BackgroundColor3 = themeColor(35, 42, 53)
quickItemsLabel.TextColor3 = themeColor(205, 215, 230)
quickItemsLabel.TextXAlignment = Enum.TextXAlignment.Left
quickItemsLabel.TextYAlignment = Enum.TextYAlignment.Top
quickItemsLabel.TextWrapped = true
quickItemsLabel.Text = " " .. table.concat(quickItemNames, ", ")
quickItemsLabel.Font = Enum.Font.Gotham
quickItemsLabel.TextSize = 12
quickItemsLabel.BorderSizePixel = 0
quickItemsLabel.Parent = generalPage

local quickItemsCorner = Instance.new("UICorner")
quickItemsCorner.CornerRadius = UDim.new(0, 6)
quickItemsCorner.Parent = quickItemsLabel

createLabel(weaponsPage, "Target Player", 6)
local weaponTargetBox = createTextBox(weaponsPage, "me", 10, 28, 400)
weaponTargetBox.Text = "me"

createLabel(weaponsPage, "Weapon Item", 68)
local weaponItemBox = createTextBox(weaponsPage, "knife / sword / bat / pipe / pistol", 10, 90, 250)
weaponItemBox.Text = "knife"
local weaponSpawnButton = createButton(weaponsPage, "Spawn", 270, 90, 65, themeColor(58, 119, 208))
local weaponInspectButton = createButton(weaponsPage, "Inspect", 340, 90, 70, themeColor(81, 115, 176))

createLabel(weaponsPage, "Durability", 130)
local durabilityBox = createTextBox(weaponsPage, "0-max", 10, 152, 90)
durabilityBox.Text = "50"
local setDurabilityButton = createButton(weaponsPage, "Set Durability", 110, 152, 125, themeColor(183, 130, 52))
local fullDurabilityButton = createButton(weaponsPage, "Max", 240, 152, 46, themeColor(53, 146, 101))

createLabel(weaponsPage, "Economy", 192)
local repairButton = createButton(weaponsPage, "Repair", 10, 214, 95, themeColor(53, 146, 101))
local sellButton = createButton(weaponsPage, "Sell Weapon", 110, 214, 110, themeColor(164, 96, 60))

local weaponHelp = Instance.new("TextLabel")
weaponHelp.Size = UDim2.new(1, -20, 0, 92)
weaponHelp.Position = UDim2.fromOffset(10, 254)
weaponHelp.BackgroundColor3 = themeColor(35, 42, 53)
weaponHelp.TextColor3 = themeColor(205, 215, 230)
weaponHelp.TextXAlignment = Enum.TextXAlignment.Left
weaponHelp.TextYAlignment = Enum.TextYAlignment.Top
weaponHelp.TextWrapped = true
weaponHelp.Text = " Weapon test tab\n - Spawn: drops weapon near target\n - Inspect: current durability and value\n - Set Durability: force durability for testing\n - Repair/Sell: same actions as players, from panel\n - Pistol uses pistolammo when fired"
weaponHelp.Font = Enum.Font.Gotham
weaponHelp.TextSize = 12
weaponHelp.BorderSizePixel = 0
weaponHelp.Parent = weaponsPage

local weaponHelpCorner = Instance.new("UICorner")
weaponHelpCorner.CornerRadius = UDim.new(0, 6)
weaponHelpCorner.Parent = weaponHelp

local function parseAmount(text, fallback)
	local value = tonumber(text)
	if value == nil then
		return fallback
	end
	value = math.floor(value)
	if value < 1 then
		return fallback
	end
	return value
end

local function parseNonNegative(text, fallback)
	local value = tonumber(text)
	if value == nil then
		return fallback
	end
	value = math.floor(value)
	if value < 0 then
		return fallback
	end
	return value
end

local function getTargetName(box)
	local text = string.gsub(box.Text, "^%s+", "")
	text = string.gsub(text, "%s+$", "")
	if text == "" then
		return "me"
	end
	return text
end

local function sendAction(payload)
	actionRemote:FireServer(payload)
	statusLabel.Text = "Sent: " .. payload.action
end

local function sendMoneyAction(payload)
	moneyActionRemote:FireServer(payload)
	statusLabel.Text = "Sent: " .. payload.action
end

local function isFpsHudEnabled()
	return workspace:GetAttribute(FPS_HUD_ATTRIBUTE_NAME) ~= false
end

local function refreshFpsHudButton()
	local enabled = isFpsHudEnabled()
	fpsDebugButton.Text = enabled and "FPS HUD: ON" or "FPS HUD: OFF"
	fpsDebugButton.BackgroundColor3 = enabled and themeColor(47, 155, 91) or themeColor(170, 58, 58)
end

refreshFpsHudButton()
workspace:GetAttributeChangedSignal(FPS_HUD_ATTRIBUTE_NAME):Connect(refreshFpsHudButton)

fpsDebugButton.MouseButton1Click:Connect(function()
	local enabled = not isFpsHudEnabled()
	workspace:SetAttribute(FPS_HUD_ATTRIBUTE_NAME, enabled)
	statusLabel.Text = enabled and "Temp FPS HUD opened" or "Temp FPS HUD closed"
end)

spawnItemButton.MouseButton1Click:Connect(function()
	local itemId = string.lower(itemBox.Text)
	if not InventoryConfig.isValidItem(itemId) then
		statusLabel.Text = "Invalid item id"
		return
	end
	if itemId == "cash" then
		local cashAmount = parseAmount(moneyAmountBox.Text, 100)
		sendMoneyAction({
			action = "DebugSpawnCash",
			targetName = getTargetName(targetBox),
			amount = cashAmount,
		})
	else
		local amount = parseAmount(itemAmountBox.Text, 1)
		sendAction({
			action = "DebugGrant",
			targetName = getTargetName(targetBox),
			itemId = itemId,
			amount = amount,
		})
	end
end)

addMoneyButton.MouseButton1Click:Connect(function()
	local amount = parseAmount(moneyAmountBox.Text, 100)
	sendMoneyAction({
		action = "DebugGainMoney",
		targetName = getTargetName(targetBox),
		amount = amount,
	})
end)

addShieldButton.MouseButton1Click:Connect(function()
	local amount = parseAmount(moneyAmountBox.Text, 25)
	sendAction({
		action = "DebugAddShield",
		targetName = getTargetName(targetBox),
		amount = amount,
	})
end)

takeDamageButton.MouseButton1Click:Connect(function()
	local amount = parseAmount(damageAmountBox.Text, 25)
	sendAction({
		action = "DebugTakeDamage",
		targetName = getTargetName(targetBox),
		amount = amount,
	})
end)

local function bindStateButton(button, stateName)
	button.MouseButton1Click:Connect(function()
		sendAction({
			action = "DebugSetState",
			targetName = getTargetName(targetBox),
			stateName = stateName,
		})
	end)
end

bindStateButton(normalButton, "normal")
bindStateButton(injuredButton, "injured")
bindStateButton(downedButton, "downed")
bindStateButton(frozenButton, "frozen")
bindStateButton(killButton, "kill")

local function normalizeWeaponItemId()
	return string.lower(string.gsub(weaponItemBox.Text, "%s+", ""))
end

weaponSpawnButton.MouseButton1Click:Connect(function()
	local itemId = normalizeWeaponItemId()
	if not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
		statusLabel.Text = "Invalid weapon item id"
		return
	end
	sendAction({
		action = "DebugGrant",
		targetName = getTargetName(weaponTargetBox),
		itemId = itemId,
		amount = 1,
	})
end)

weaponInspectButton.MouseButton1Click:Connect(function()
	local itemId = normalizeWeaponItemId()
	if not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
		statusLabel.Text = "Invalid weapon item id"
		return
	end
	sendAction({
		action = "DebugInspectWeapon",
		targetName = getTargetName(weaponTargetBox),
		itemId = itemId,
	})
end)

setDurabilityButton.MouseButton1Click:Connect(function()
	local itemId = normalizeWeaponItemId()
	if not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
		statusLabel.Text = "Invalid weapon item id"
		return
	end
	local durability = parseNonNegative(durabilityBox.Text, 0)
	sendAction({
		action = "DebugSetWeaponDurability",
		targetName = getTargetName(weaponTargetBox),
		itemId = itemId,
		durability = durability,
	})
end)

fullDurabilityButton.MouseButton1Click:Connect(function()
	local itemId = normalizeWeaponItemId()
	if not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
		statusLabel.Text = "Invalid weapon item id"
		return
	end
	local maxDurability = InventoryConfig.getWeaponMaxDurability(itemId)
	durabilityBox.Text = tostring(maxDurability)
	sendAction({
		action = "DebugSetWeaponDurability",
		targetName = getTargetName(weaponTargetBox),
		itemId = itemId,
		durability = maxDurability,
	})
end)

repairButton.MouseButton1Click:Connect(function()
	local itemId = normalizeWeaponItemId()
	if not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
		statusLabel.Text = "Invalid weapon item id"
		return
	end
	sendAction({
		action = "RepairWeapon",
			targetName = getTargetName(weaponTargetBox),
		itemId = itemId,
	})
end)

sellButton.MouseButton1Click:Connect(function()
	local itemId = normalizeWeaponItemId()
	if not InventoryConfig.isValidItem(itemId) or not InventoryConfig.isWeaponItem(itemId) then
		statusLabel.Text = "Invalid weapon item id"
		return
	end
	sendAction({
		action = "SellWeapon",
			targetName = getTargetName(weaponTargetBox),
		itemId = itemId,
	})
end)

-- ── Jobs Page ──────────────────────────────────────────────────────────────
createLabel(jobsPage, "Target Player", 6)
local jobTargetBox = createTextBox(jobsPage, "me", 10, 28, 490)
jobTargetBox.Text = "me"

createLabel(jobsPage, "Job", 68)

local selectedJobIndex = 1

local jobCycleLabel = Instance.new("TextLabel")
jobCycleLabel.Size = UDim2.fromOffset(200, 30)
jobCycleLabel.Position = UDim2.fromOffset(46, 90)
jobCycleLabel.BackgroundColor3 = themeColor(35, 42, 53)
jobCycleLabel.TextColor3 = themeColor(240, 245, 255)
jobCycleLabel.Font = Enum.Font.GothamSemibold
jobCycleLabel.TextSize = 13
jobCycleLabel.BorderSizePixel = 0
jobCycleLabel.Parent = jobsPage
local jobCycleLabelCorner = Instance.new("UICorner")
jobCycleLabelCorner.CornerRadius = UDim.new(0, 6)
jobCycleLabelCorner.Parent = jobCycleLabel

local jobPrevButton = createButton(jobsPage, "◀", 10, 90, 30, themeColor(52, 63, 81))
local jobNextButton = createButton(jobsPage, "▶", 252, 90, 30, themeColor(52, 63, 81))
local setJobButton  = createButton(jobsPage, "Set Job", 292, 90, 85, themeColor(47, 155, 91))

local function updateJobCycleLabel()
	local jobId = JobConfig.JobOrder[selectedJobIndex]
	local job = JobConfig.Jobs[jobId]
	jobCycleLabel.Text = string.format(" %s  (1-%d)", job.displayName, JobConfig.MAX_LEVEL)
end
updateJobCycleLabel()

jobPrevButton.MouseButton1Click:Connect(function()
	selectedJobIndex -= 1
	if selectedJobIndex < 1 then selectedJobIndex = #JobConfig.JobOrder end
	updateJobCycleLabel()
end)

jobNextButton.MouseButton1Click:Connect(function()
	selectedJobIndex += 1
	if selectedJobIndex > #JobConfig.JobOrder then selectedJobIndex = 1 end
	updateJobCycleLabel()
end)

setJobButton.MouseButton1Click:Connect(function()
	local jobId = JobConfig.JobOrder[selectedJobIndex]
	jobActionRemote:FireServer({
		action     = "SetActiveJob",
		targetName = getTargetName(jobTargetBox),
		jobId      = jobId,
	})
	statusLabel.Text = "Active job: " .. jobId
end)

createLabel(jobsPage, "Set Level  (1-" .. JobConfig.MAX_LEVEL .. ")", 132)
local levelBox = createTextBox(jobsPage, "level", 10, 154, 90)
levelBox.Text = "1"
local setLevelButton = createButton(jobsPage, "Set Level", 106, 154, 100, themeColor(58, 119, 208))

setLevelButton.MouseButton1Click:Connect(function()
	local level = tonumber(levelBox.Text)
	if not level then statusLabel.Text = "Invalid level"; return end
	level = math.clamp(math.floor(level), 1, JobConfig.MAX_LEVEL)
	jobActionRemote:FireServer({
		action     = "SetJobLevel",
		targetName = getTargetName(jobTargetBox),
		jobId      = JobConfig.JobOrder[selectedJobIndex],
		level      = level,
	})
	statusLabel.Text = "Set " .. JobConfig.JobOrder[selectedJobIndex] .. " level: " .. level
end)

createLabel(jobsPage, "Add XP", 194)
local xpAmountBox = createTextBox(jobsPage, "xp amount", 10, 216, 120)
xpAmountBox.Text = "500"
local addXpButton = createButton(jobsPage, "Add XP", 136, 216, 80, themeColor(47, 155, 91))

addXpButton.MouseButton1Click:Connect(function()
	local amount = tonumber(xpAmountBox.Text)
	if not amount or amount <= 0 then statusLabel.Text = "Invalid XP amount"; return end
	amount = math.floor(amount)
	jobActionRemote:FireServer({
		action     = "AddJobXP",
		targetName = getTargetName(jobTargetBox),
		jobId      = JobConfig.JobOrder[selectedJobIndex],
		amount     = amount,
	})
	statusLabel.Text = "Added " .. amount .. " XP to " .. JobConfig.JobOrder[selectedJobIndex]
end)

local jobsHelpText = Instance.new("TextLabel")
jobsHelpText.Size = UDim2.new(1, -20, 0, 76)
jobsHelpText.Position = UDim2.fromOffset(10, 258)
jobsHelpText.BackgroundColor3 = themeColor(35, 42, 53)
jobsHelpText.TextColor3 = themeColor(205, 215, 230)
jobsHelpText.TextXAlignment = Enum.TextXAlignment.Left
jobsHelpText.TextYAlignment = Enum.TextYAlignment.Top
jobsHelpText.TextWrapped = true
jobsHelpText.Font = Enum.Font.Gotham
jobsHelpText.TextSize = 12
jobsHelpText.BorderSizePixel = 0
jobsHelpText.Parent = jobsPage
local jobsHelpCorner = Instance.new("UICorner")
jobsHelpCorner.CornerRadius = UDim.new(0, 6)
jobsHelpCorner.Parent = jobsHelpText
local jobHelpLines = {}
for _, jobId in ipairs(JobConfig.JobOrder) do
	local job = JobConfig.Jobs[jobId]
	table.insert(jobHelpLines, string.format(" %-10s  %s", job.displayName, job.description))
end
jobsHelpText.Text = table.concat(jobHelpLines, "\n")

-- ── HUD Page ───────────────────────────────────────────────────────────────
createLabel(hudPage, "HUD Debug Summary", 6)

local hudSummaryLabel = Instance.new("TextLabel")
hudSummaryLabel.Size = UDim2.new(1, -20, 0, 220)
hudSummaryLabel.Position = UDim2.fromOffset(10, 28)
hudSummaryLabel.BackgroundColor3 = themeColor(35, 42, 53)
hudSummaryLabel.TextColor3 = themeColor(220, 230, 245)
hudSummaryLabel.TextXAlignment = Enum.TextXAlignment.Left
hudSummaryLabel.TextYAlignment = Enum.TextYAlignment.Top
hudSummaryLabel.TextWrapped = true
hudSummaryLabel.Text = "Waiting for HUD debug data..."
hudSummaryLabel.Font = Enum.Font.Code
hudSummaryLabel.TextSize = 12
hudSummaryLabel.BorderSizePixel = 0
hudSummaryLabel.Parent = hudPage

local hudSummaryCorner = Instance.new("UICorner")
hudSummaryCorner.CornerRadius = UDim.new(0, 6)
hudSummaryCorner.Parent = hudSummaryLabel

local function refreshHudDebugPanel()
	local summary = playerGui:GetAttribute(HUD_DEBUG_SUMMARY_ATTRIBUTE)
	local profile = playerGui:GetAttribute(HUD_DEBUG_PROFILE_ATTRIBUTE)
	local viewport = playerGui:GetAttribute(HUD_DEBUG_VIEWPORT_ATTRIBUTE)
	local inputSummary = playerGui:GetAttribute(HUD_DEBUG_INPUT_ATTRIBUTE)

	hudSummaryLabel.Text = string.format(
		"Profile: %s\nViewport: %s\nInput: %s\n\nSummary:\n%s",
		tostring(profile or "unknown"),
		tostring(viewport or "0x0"),
		tostring(inputSummary or "unavailable"),
		tostring(summary or "Waiting for HUD debug data...")
	)
end

refreshHudDebugPanel()
playerGui:GetAttributeChangedSignal(HUD_DEBUG_SUMMARY_ATTRIBUTE):Connect(refreshHudDebugPanel)
playerGui:GetAttributeChangedSignal(HUD_DEBUG_PROFILE_ATTRIBUTE):Connect(refreshHudDebugPanel)
playerGui:GetAttributeChangedSignal(HUD_DEBUG_VIEWPORT_ATTRIBUTE):Connect(refreshHudDebugPanel)
playerGui:GetAttributeChangedSignal(HUD_DEBUG_INPUT_ATTRIBUTE):Connect(refreshHudDebugPanel)

-- Store Page (admin test purchases) --------------------------------------------
local function sendStoreAction(payload)
	adminPurchaseActionRemote:FireServer(payload)
	statusLabel.Text = "Sent: " .. tostring(payload.action)
end

local function resolveTargetPlayer(box)
	local name = getTargetName(box)
	if name == "me" then return localPlayer end
	local lower = string.lower(name)
	for _, p in ipairs(Players:GetPlayers()) do
		if string.lower(p.Name):sub(1, #lower) == lower then return p end
	end
	return localPlayer
end

local function storeSortedKeys(tbl, byField)
	local arr = {}
	for k in pairs(tbl) do arr[#arr + 1] = k end
	table.sort(arr, function(a, b)
		if byField then
			return (tonumber(tbl[a][byField]) or 0) < (tonumber(tbl[b][byField]) or 0)
		end
		return a < b
	end)
	return arr
end

createLabel(storePage, "Target Player", 6)
local storeTargetBox = createTextBox(storePage, "me", 10, 28, 250)
storeTargetBox.Text = "me"
local viceToggle = createButton(storePage, "Vice: ?", 270, 28, 110, themeColor(52, 63, 81))
local skipCrateToggle = createButton(storePage, "SkipCrate: ?", 385, 28, 115, themeColor(52, 63, 81))

local VICE_ATTR = SubscriptionConfig.VicePremium.attribute or "VicePremium"
local SKIP_ATTR = (GamePassConfig.AttributePrefix or "GP_") .. "SkipCrate"

local function isOnFor(attr)
	local target = resolveTargetPlayer(storeTargetBox)
	return target:GetAttribute(attr) == true
end
local function paintToggle(btn, label, on)
	btn.Text = label .. (on and ": ON" or ": OFF")
	btn.BackgroundColor3 = on and themeColor(47, 155, 91) or themeColor(120, 60, 60)
end
local function refreshToggles()
	paintToggle(viceToggle, "Vice", isOnFor(VICE_ATTR))
	paintToggle(skipCrateToggle, "SkipCrate", isOnFor(SKIP_ATTR))
end

viceToggle.MouseButton1Click:Connect(function()
	local newOn = not isOnFor(VICE_ATTR)
	sendStoreAction({ action = "SetVice", targetName = getTargetName(storeTargetBox), on = newOn })
	paintToggle(viceToggle, "Vice", newOn)
end)
skipCrateToggle.MouseButton1Click:Connect(function()
	local newOn = not isOnFor(SKIP_ATTR)
	sendStoreAction({ action = "SetGamePass", key = "SkipCrate", targetName = getTargetName(storeTargetBox), on = newOn })
	paintToggle(skipCrateToggle, "SkipCrate", newOn)
end)
storeTargetBox:GetPropertyChangedSignal("Text"):Connect(refreshToggles)
refreshToggles()

local function makeCycleRow(labelText, y, keys, getDisplay, onGive)
	createLabel(storePage, labelText, y)
	local idx = 1
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromOffset(200, 30)
	label.Position = UDim2.fromOffset(46, y + 22)
	label.BackgroundColor3 = themeColor(35, 42, 53)
	label.TextColor3 = themeColor(240, 245, 255)
	label.Font = Enum.Font.GothamSemibold
	label.TextSize = 13
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.BorderSizePixel = 0
	label.Parent = storePage
	local lc = Instance.new("UICorner") lc.CornerRadius = UDim.new(0, 6) lc.Parent = label
	local prev = createButton(storePage, "\xE2\x97\x80", 10, y + 22, 30, themeColor(52, 63, 81))
	local nxt = createButton(storePage, "\xE2\x96\xB6", 252, y + 22, 30, themeColor(52, 63, 81))
	local give = createButton(storePage, "Give", 292, y + 22, 100, themeColor(47, 155, 91))
	local function upd()
		if #keys == 0 then label.Text = " (none)" return end
		label.Text = " " .. getDisplay(keys[idx])
	end
	prev.MouseButton1Click:Connect(function() idx -= 1 if idx < 1 then idx = math.max(1, #keys) end upd() end)
	nxt.MouseButton1Click:Connect(function() idx += 1 if idx > #keys then idx = 1 end upd() end)
	give.MouseButton1Click:Connect(function() if keys[idx] then onGive(keys[idx]) end end)
	upd()
end

local currencyKeys = storeSortedKeys(ProductConfig.Currency, "amount")
makeCycleRow("Currency", 68, currencyKeys,
	function(key) local d = ProductConfig.Currency[key] return string.format("%s  ($%d)", d.displayName or key, d.amount or 0) end,
	function(key) sendStoreAction({ action = "GiveCurrency", key = key, targetName = getTargetName(storeTargetBox) }) end)

local weaponKeys = storeSortedKeys(ProductConfig.Weapons)
makeCycleRow("Weapons", 130, weaponKeys,
	function(key) local d = ProductConfig.Weapons[key] return (d.displayName or key) .. ((not d.item or d.item == "") and "  (no id)" or "") end,
	function(key) sendStoreAction({ action = "GiveWeapon", key = key, targetName = getTargetName(storeTargetBox) }) end)

local itemKeys = storeSortedKeys(ProductConfig.Items)
makeCycleRow("Items", 192, itemKeys,
	function(key) return ProductConfig.Items[key].displayName or key end,
	function(key) sendStoreAction({ action = "GiveItem", key = key, targetName = getTargetName(storeTargetBox) }) end)

local boostKeys = storeSortedKeys(ProductConfig.Boosts)
makeCycleRow("Boosts", 254, boostKeys,
	function(key) local d = ProductConfig.Boosts[key] return string.format("%s  (%dm)", d.displayName or key, math.floor((d.durationSeconds or 0) / 60)) end,
	function(key) sendStoreAction({ action = "GiveBoost", key = key, targetName = getTargetName(storeTargetBox) }) end)

-- ── F8 toggle ───────────────────────────────────────────────────────────────
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F8 then
		screenGui.Enabled = not screenGui.Enabled
	end
end)
