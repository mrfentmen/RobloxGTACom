local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local localPlayer = Players.LocalPlayer
local remoteFolder = ReplicatedStorage:WaitForChild(InventoryRemotes.FolderName)
local getSnapshotRemote = remoteFolder:WaitForChild(InventoryRemotes.GetSnapshot)
local actionRemote = remoteFolder:WaitForChild(InventoryRemotes.Action)
local updatedRemote = remoteFolder:WaitForChild(InventoryRemotes.Updated)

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

local function printSnapshot(prefix, snapshot)
	print(string.format("%s carried=[%s] safe=[%s]", prefix, mapToText(snapshot.carried), mapToText(snapshot.safe)))
end

local function showHelp()
	print("Inventory commands:")
	print("!inv")
	print("!deposit <itemId> <amount>")
	print("!withdraw <itemId> <amount>")
	print("!drop <itemId> <amount>")
	print("!dropall")
	print("!grant <itemId> <amount> (Studio only)")
end

updatedRemote.OnClientEvent:Connect(function(snapshot)
	printSnapshot("Inventory updated:", snapshot)
end)

localPlayer.Chatted:Connect(function(message)
	local args = string.split(string.lower(message), " ")
	local command = args[1]

	if command == "!inv" then
		local snapshot = getSnapshotRemote:InvokeServer()
		printSnapshot("Inventory:", snapshot)
		return
	end

	if command == "!deposit" or command == "!withdraw" or command == "!drop" or command == "!grant" then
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

		actionRemote:FireServer({ action = "DebugGrant", itemId = itemId, amount = amount })
		return
	end

	if command == "!dropall" then
		actionRemote:FireServer({ action = "DropAll" })
		return
	end

	if command == "!invhelp" then
		showHelp()
	end
end)

showHelp()
