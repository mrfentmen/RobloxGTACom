local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local DownedRemotes = require(ReplicatedStorage.Shared.DownedRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remoteFolder = ReplicatedStorage:WaitForChild(DownedRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(DownedRemotes.GetSnapshot)
local updatedRemote = remoteFolder:WaitForChild(DownedRemotes.Updated)
local actionRemote = remoteFolder:WaitForChild(DownedRemotes.Action)

local TAG_DOWNED_GUI = "DownedGUI"
local resetBindable = Instance.new("BindableEvent")

local refs = {
	gui = nil,
	root = nil,
	autoReviveLabel = nil,
	bleedoutLabel = nil,
}

local function setUiVisible(visible)
	if refs.gui and refs.gui:IsA("ScreenGui") then
		refs.gui.Enabled = visible
	end
	if refs.root and refs.root:IsA("GuiObject") then
		refs.root.Visible = visible
	end
end

local function findTextByName(root, names)
	if not root then
		return nil
	end
	for _, candidate in ipairs(names) do
		local descendant = root:FindFirstChild(candidate, true)
		if descendant and descendant:IsA("TextLabel") then
			return descendant
		end
	end
	return nil
end

local function resolveDownedGui()
	refs.gui = nil
	refs.root = nil
	refs.autoReviveLabel = nil
	refs.bleedoutLabel = nil

	for _, tagged in ipairs(CollectionService:GetTagged(TAG_DOWNED_GUI)) do
		if tagged:IsDescendantOf(playerGui) then
			if tagged:IsA("ScreenGui") then
				refs.gui = tagged
				refs.root = tagged:FindFirstChildWhichIsA("GuiObject", true)
			elseif tagged:IsA("GuiObject") then
				refs.root = tagged
				refs.gui = tagged:FindFirstAncestorWhichIsA("ScreenGui")
			end
			break
		end
	end

	refs.autoReviveLabel = findTextByName(refs.root or refs.gui, { "ReviveTime", "AutoRevive", "AutoReviveLabel", "AutoReviveTimer", "Data1" })
	refs.bleedoutLabel = findTextByName(refs.root or refs.gui, { "Downed", "OfficialDeath", "Bleedout", "BleedoutLabel", "OfficialDeathTimer", "Data2" })

	setUiVisible(false)
	return refs.gui ~= nil or refs.root ~= nil
end

local function secondsText(value)
	if value == nil then
		return "--"
	end
	if value < 0 then
		return "disabled"
	end
	return string.format("%.1fs", math.max(0, value))
end

local function applySnapshot(snapshot)
	if not refs.gui and not refs.root then
		resolveDownedGui()
	end

	if typeof(snapshot) ~= "table" or not snapshot.isDowned then
		setUiVisible(false)
		return
	end

	setUiVisible(true)
	if refs.autoReviveLabel then
		refs.autoReviveLabel.Text = "Auto Revive: " .. secondsText(snapshot.autoReviveRemaining)
	end
	if refs.bleedoutLabel then
		if snapshot.officialDeathRemaining ~= nil and snapshot.officialDeathRemaining >= 0 then
			refs.bleedoutLabel.Text = "Official Death: " .. secondsText(snapshot.officialDeathRemaining)
		else
			refs.bleedoutLabel.Text = "Official Death: stomp or use Give Up"
		end
	end
end

local function bindResetButton()
	task.spawn(function()
		while true do
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", resetBindable)
			end)
			if ok then
				break
			end
			task.wait(1)
		end
	end)

	resetBindable.Event:Connect(function()
		if actionRemote then
			actionRemote:FireServer({ action = "SystemReset" })
		end
	end)
end

updatedRemote.OnClientEvent:Connect(applySnapshot)

bindResetButton()

local ok, snapshot = pcall(function()
	return getSnapshotRemote:InvokeServer()
end)
if ok then
	applySnapshot(snapshot)
end

CollectionService:GetInstanceAddedSignal(TAG_DOWNED_GUI):Connect(function(instance)
	if instance:IsDescendantOf(playerGui) then
		resolveDownedGui()
		local reOk, reSnapshot = pcall(function()
			return getSnapshotRemote:InvokeServer()
		end)
		if reOk then
			applySnapshot(reSnapshot)
		end
	end
end)

-- K key self-kill: ProximityPrompts on the local character cannot be triggered by
-- the owning player, so we use direct input instead.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.KeyCode ~= Enum.KeyCode.K then return end
	if localPlayer:GetAttribute("IsDowned") ~= true then return end
	if actionRemote then
		actionRemote:FireServer({ action = "GiveUp" })
	end
end)
