local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local CarRemotes = require(ReplicatedStorage.Shared.CarRemotes)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") -- luacheck: ignore

local remotesFolder = ReplicatedStorage:WaitForChild(CarRemotes.FolderName)
local openedRemote = remotesFolder:WaitForChild(CarRemotes.DealershipOpened)
local actionRemote = remotesFolder:WaitForChild(CarRemotes.DealershipAction)

-- Wait for the GUI tagged "DealershipGUI" (built in Studio, cloned into PlayerGui)
local screenGui
repeat
	local tagged = CollectionService:GetTagged("DealershipGUI")
	if #tagged > 0 then
		screenGui = tagged[1]
	else
		task.wait(0.1)
	end
until screenGui

-- Resolve elements from the existing hierarchy
local frame = screenGui:WaitForChild("Frame")
local listContainer = frame:WaitForChild("ListContainer")
local list = listContainer:WaitForChild("List")
local itemTemplate = list:WaitForChild("CarItemTemplate")
local closeButton = listContainer:WaitForChild("CloseButton")

local titleLabel    = frame:FindFirstChild("Title")
local walletLabel   = frame:FindFirstChild("WalletLabel")
local carForSaleLabel = frame:FindFirstChild("CarForSale")
local hintLabel     = frame:FindFirstChild("HintLabel")

-- Keep the template hidden; it is only used as a clone source
itemTemplate.Visible = false

screenGui.Enabled = false

local function closeUi()
	screenGui.Enabled = false
	actionRemote:FireServer({ action = "CloseDealership" })
end

local function clearRows()
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("Frame") and child ~= itemTemplate then
			child:Destroy()
		end
	end
end

local function makeRow(vehicle)
	local row = itemTemplate:Clone()
	row.Name = "VehicleRow_" .. tostring(vehicle.templateName or "")
	row.Visible = true

	local nameLabel = row:FindFirstChild("ItemName")
	if nameLabel then
		nameLabel.Text = tostring(vehicle.displayName or vehicle.templateName or "Vehicle")
	end

	local priceLabel = row:FindFirstChild("CarPrice")
	if priceLabel then
		priceLabel.Text = string.format("$%d", tonumber(vehicle.price) or 0)
	end

	local buyButton = row:FindFirstChild("BuyCar")
	if buyButton then
		local buttonLabel = buyButton:FindFirstChildWhichIsA("TextLabel")
		local isOwned = vehicle.owned == true
		if buttonLabel then
			buttonLabel.Text = isOwned and "Spawn Owned" or "Buy Car"
		end

		buyButton.Activated:Connect(function()
			actionRemote:FireServer({
				action = "PurchaseVehicle",
				templateName = vehicle.templateName,
			})
		end)
	end

	row.Parent = list
end

local function render(payload)
	clearRows()

	local tier = tostring(payload.tier or "")
	local tierDisplay = string.upper(string.sub(tier, 1, 1)) .. string.sub(tier, 2)

	if titleLabel then
		titleLabel.Text = tierDisplay .. " Dealership"
	end

	if walletLabel then
		walletLabel.Text = string.format("$%d", tonumber(payload.wallet) or 0)
	end

	local vehicles = payload.vehicles
	local vehicleCount = (typeof(vehicles) == "table") and #vehicles or 0

	if carForSaleLabel then
		carForSaleLabel.Text = string.format("%d vehicle%s for sale", vehicleCount, vehicleCount == 1 and "" or "s")
	end

	if hintLabel then
		hintLabel.Text = string.format("Browse %s tier vehicles", tierDisplay)
	end

	if vehicleCount == 0 then
		return
	end

	for _, vehicle in ipairs(vehicles) do
		if typeof(vehicle) == "table" then
			makeRow(vehicle)
		end
	end
end

closeButton.Activated:Connect(closeUi)

openedRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	render(payload)
	screenGui.Enabled = true
end)

