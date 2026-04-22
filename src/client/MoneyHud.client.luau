local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(MoneyRemotes.Updated)

local lastWalletMoney = 0
local warnedMissingTarget = false

local oldHud = playerGui:FindFirstChild("MoneyHud")
if oldHud then
	oldHud:Destroy()
end

local function withCommas(numberValue)
	local valueText = tostring(math.max(0, math.floor(numberValue or 0)))
	while true do
		local nextText, count = string.gsub(valueText, "^(%-?%d+)(%d%d%d)", "%1,%2")
		valueText = nextText
		if count == 0 then
			break
		end
	end
	return valueText
end

local function isMoneyTextTarget(instance)
	return instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox")
end

local function collectTargets()
	local targets = {}
	local seen = {}

	for _, instance in ipairs(CollectionService:GetTagged("MoneyAmount")) do
		if instance:IsDescendantOf(playerGui) and isMoneyTextTarget(instance) and not seen[instance] then
			seen[instance] = true
			table.insert(targets, instance)
		end
	end

	local fallback = playerGui:FindFirstChild("MoneyAmount", true)
	if fallback and isMoneyTextTarget(fallback) and not seen[fallback] then
		table.insert(targets, fallback)
	end

	return targets
end

local function updateMoneyDisplays()
	local targets = collectTargets()
	if #targets == 0 then
		if not warnedMissingTarget then
			warn("[MoneyHud] No PlayerGui text instance tagged or named 'MoneyAmount' was found")
			warnedMissingTarget = true
		end
		return
	end

	warnedMissingTarget = false
	local displayText = string.format("$%s", withCommas(lastWalletMoney))
	for _, target in ipairs(targets) do
		target.Text = displayText
	end
end

local function applySnapshot(snapshot)
	if typeof(snapshot) ~= "table" then
		return
	end

	lastWalletMoney = math.max(0, math.floor(snapshot.walletMoney or 0))
	updateMoneyDisplays()
end

updatedRemote.OnClientEvent:Connect(function(snapshot)
	applySnapshot(snapshot)
end)

CollectionService:GetInstanceAddedSignal("MoneyAmount"):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) then
		task.defer(updateMoneyDisplays)
	end
end)

playerGui.DescendantAdded:Connect(function(instance)
	if instance.Name == "MoneyAmount" then
		task.defer(updateMoneyDisplays)
	end
end)

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)

if ok then
	applySnapshot(snapshot)
else
	warn("[MoneyHud] Failed to fetch initial money snapshot")
end
