local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)
local MoneyRemotes = require(ReplicatedStorage.Shared.MoneyRemotes)

local localPlayer = Players.LocalPlayer
local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local actionRemote = remoteFolder:WaitForChild(InventoryRemotes.Action)
local updatedRemote = remoteFolder:WaitForChild(InventoryRemotes.Updated)

local moneyRemoteFolder = ReplicatedStorage:WaitForChild(MoneyRemotes.FolderName)
local getMoneySnapshotRemote = moneyRemoteFolder:WaitForChild(MoneyRemotes.GetSnapshot)
local moneyActionRemote = moneyRemoteFolder:WaitForChild(MoneyRemotes.Action)
local moneyUpdatedRemote = moneyRemoteFolder:WaitForChild(MoneyRemotes.Updated)

local function mapToText(map)
	local pieces = {}
	for itemId, amount in pairs(map) do
		table.insert(pieces, string.format("%s:%d", itemId, amount))
	end
	table.sort(pieces)
	if #pieces == 0 then
		return "empty"
	end
	return table.concat(pieces, ", ")
end

local function printSnapshot(prefix, snapshot, moneySnapshot)
	moneySnapshot = moneySnapshot or { walletMoney = 0, bankMoney = 0 }
	print(string.format(
		"%s wallet=$%d bank=$%d carried=[%s] safe=[%s]",
		prefix,
		moneySnapshot.walletMoney or 0,
		moneySnapshot.bankMoney or 0,
		mapToText(snapshot.carried),
		mapToText(snapshot.safe)
	))
end

local function showHelp()
	print("Inventory commands:")
	print("!inv")
	print("!deposit <itemId> <amount> (use Safe prompt first)")
	print("!withdraw <itemId> <amount> (use Safe prompt first)")
	print("!drop <itemId> <amount>")
	print("!dropall")
	print("!repair <weaponItemId>")
	print("!sellweapon <weaponItemId>")
	print("!grant <itemId> <amount> (Studio only)")
	print("!earn <amount> (Studio only)")
	print("!spend <amount>")
	print("!atmdeposit <amount> (must be near ATM)")
	print("!atmwithdraw <amount> (must be near ATM)")
end

updatedRemote.OnClientEvent:Connect(function(snapshot)
	local moneySnapshot = getMoneySnapshotRemote:InvokeServer()
	printSnapshot("Inventory updated:", snapshot, moneySnapshot)
end)

moneyUpdatedRemote.OnClientEvent:Connect(function(moneySnapshot)
	local snapshot = getSnapshotRemote:InvokeServer()
	printSnapshot("Money updated:", snapshot, moneySnapshot)
end)

localPlayer.Chatted:Connect(function(message)
	local args = string.split(string.lower(message), " ")
	local command = args[1]

	if command == "!inv" then
		local snapshot = getSnapshotRemote:InvokeServer()
		local moneySnapshot = getMoneySnapshotRemote:InvokeServer()
		printSnapshot("Inventory:", snapshot, moneySnapshot)
		return
	end

	if command == "!deposit" or command == "!withdraw" or command == "!drop" or command == "!grant" or command == "!repair" or command == "!sellweapon" then
		local itemId = args[2]
		local amount = tonumber(args[3]) or 1
		if not itemId then
			showHelp()
			return
		end

		if command == "!deposit" then
			actionRemote:FireServer({ action = "Deposit", itemId = itemId, amount = amount })
			return
		end

		if command == "!withdraw" then
			actionRemote:FireServer({ action = "Withdraw", itemId = itemId, amount = amount })
			return
		end

		if command == "!drop" then
			actionRemote:FireServer({ action = "DropItem", itemId = itemId, amount = amount })
			return
		end

		if command == "!repair" then
			actionRemote:FireServer({ action = "RepairWeapon", itemId = itemId })
			return
		end

		if command == "!sellweapon" then
			actionRemote:FireServer({ action = "SellWeapon", itemId = itemId })
			return
		end

		actionRemote:FireServer({ action = "DebugGrant", itemId = itemId, amount = amount })
		return
	end

	if command == "!dropall" then
		actionRemote:FireServer({ action = "DropAll" })
		return
	end

	if command == "!earn" then
		local amount = tonumber(args[2]) or 1
		moneyActionRemote:FireServer({ action = "DebugGainMoney", amount = amount })
		return
	end

	if command == "!spend" then
		local amount = tonumber(args[2]) or 1
		moneyActionRemote:FireServer({ action = "SpendMoney", amount = amount })
		return
	end

	if command == "!atmdeposit" then
		local amount = tonumber(args[2]) or 1
		moneyActionRemote:FireServer({ action = "ATMDepositMoney", amount = amount })
		return
	end

	if command == "!atmwithdraw" then
		local amount = tonumber(args[2]) or 1
		moneyActionRemote:FireServer({ action = "ATMWithdrawMoney", amount = amount })
		return
	end

	if command == "!invhelp" then
		showHelp()
	end
end)

showHelp()
