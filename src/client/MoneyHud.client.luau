local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local MONEY_TARGET_TAGS = { "MoneyAmount", "CashAmount", "CashValue" }
local MONEY_TARGET_NAMES = { "MoneyAmount", "CashAmount", "CashValue", "CashValueAmount" }

local remoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(MoneyRemotes.Updated)
local WARN_WHEN_TARGET_MISSING = false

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

	for _, tagName in ipairs(MONEY_TARGET_TAGS) do
		for _, instance in ipairs(CollectionService:GetTagged(tagName)) do
			if instance:IsDescendantOf(playerGui) and isMoneyTextTarget(instance) and not seen[instance] then
				seen[instance] = true
				table.insert(targets, instance)
			end
		end
	end

	for _, name in ipairs(MONEY_TARGET_NAMES) do
		local fallback = playerGui:FindFirstChild(name, true)
		if fallback and isMoneyTextTarget(fallback) and not seen[fallback] then
			seen[fallback] = true
			table.insert(targets, fallback)
		end
	end

	for _, descendant in ipairs(playerGui:GetDescendants()) do
		if isMoneyTextTarget(descendant) and not seen[descendant] then
			if descendant:GetAttribute("MoneyAmount") ~= nil
				or descendant:GetAttribute("CashAmount") ~= nil
				or descendant:GetAttribute("CashValue") ~= nil then
				seen[descendant] = true
				table.insert(targets, descendant)
			end
		end
	end

	return targets
end

local function updateMoneyDisplays(startupCall: boolean?)
	local targets = collectTargets()
	if #targets == 0 then
		-- Suppress the warning during the initial call: the target GUI may simply
		-- not have loaded yet. Reactive listeners (DescendantAdded /
		-- GetInstanceAddedSignal) will call this again when it appears.
		if WARN_WHEN_TARGET_MISSING and not startupCall and not warnedMissingTarget then
			warn("[MoneyHud] No PlayerGui money text target was found (checked MoneyAmount/CashAmount/CashValue tags, names, and attributes)")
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

for _, tagName in ipairs(MONEY_TARGET_TAGS) do
	CollectionService:GetInstanceAddedSignal(tagName):Connect(function(instance)
		if instance:IsDescendantOf(playerGui) then
			task.defer(updateMoneyDisplays)
		end
	end)
end

playerGui.DescendantAdded:Connect(function(instance)
	for _, name in ipairs(MONEY_TARGET_NAMES) do
		if instance.Name == name then
			task.defer(updateMoneyDisplays)
			return
		end
	end
	if instance:GetAttribute("MoneyAmount") ~= nil or instance:GetAttribute("CashAmount") ~= nil or instance:GetAttribute("CashValue") ~= nil then
		task.defer(updateMoneyDisplays)
	end
end)

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)

if ok then
	task.defer(function()
		-- Pass startupCall=true so the first attempt never warns when no
		-- target is found — the GUI may simply not exist in this place yet.
		local targets = collectTargets()
		if #targets > 0 then
			applySnapshot(snapshot)
		else
			-- Store the value anyway so reactive listeners can apply it later.
			if typeof(snapshot) == "table" then
				lastWalletMoney = math.max(0, math.floor(snapshot.walletMoney or 0))
			end
		end
	end)
else
	warn("[MoneyHud] Failed to fetch initial money snapshot")
end
