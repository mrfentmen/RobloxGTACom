local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local function requireModule(moduleScript, label)
	local ok, result = pcall(require, moduleScript)
	if not ok then
		error(string.format("[ServerInit] Failed to require %s: %s", label, tostring(result)), 0)
	end
	return result
end

local MapOptimizer = requireModule(script:WaitForChild("MapOptimizer"), "MapOptimizer")
local SoundSanitizer = requireModule(script:WaitForChild("SoundSanitizer"), "SoundSanitizer")
local SoundManager = requireModule(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundManager"), "SoundManager")
local InventoryService = requireModule(script:WaitForChild("InventoryService"), "InventoryService")
local MoneyService = requireModule(script:WaitForChild("MoneyService"), "MoneyService")
local GamePassService = requireModule(script:WaitForChild("GamePassService"), "GamePassService")
local ReceiptRouter = requireModule(script:WaitForChild("ReceiptRouter"), "ReceiptRouter")
local ProductService = requireModule(script:WaitForChild("ProductService"), "ProductService")
local SubscriptionService = requireModule(script:WaitForChild("SubscriptionService"), "SubscriptionService")
local BoostService = requireModule(script:WaitForChild("BoostService"), "BoostService")
local DownedService = requireModule(script:WaitForChild("DownedService"), "DownedService")
local ShieldService = requireModule(script:WaitForChild("ShieldService"), "ShieldService")
local CombatService = requireModule(script:WaitForChild("CombatService"), "CombatService")
local JobService = requireModule(script:WaitForChild("JobService"), "JobService")
local PhoneService = requireModule(script.PhoneService, "PhoneService")
local FishingService = requireModule(script:WaitForChild("FishingService"), "FishingService")
local BurglaryService = requireModule(script:WaitForChild("BurglaryService"), "BurglaryService")
local HackingService = requireModule(script:WaitForChild("HackingService"), "HackingService")
local PropertyOwnershipService = requireModule(script:WaitForChild("PropertyOwnershipService"), "PropertyOwnershipService")
local WeaponCaseDebugService = requireModule(script:WaitForChild("WeaponCaseDebugService"), "WeaponCaseDebugService")
local QuestService = requireModule(script:WaitForChild("QuestService"), "QuestService")
local CodeService = requireModule(script:WaitForChild("CodeService"), "CodeService")
local CarService = requireModule(script:WaitForChild("CarService"), "CarService")
local MapChunkStreamingService = requireModule(script:WaitForChild("MapChunkStreamingService"), "MapChunkStreamingService")
requireModule(script:WaitForChild("AmmoManagerInit"), "AmmoManagerInit")
requireModule(script:WaitForChild("AmmoPickup"), "AmmoPickup")

local function printMissingSoundAssignments()
	return SoundManager.printMissingAssignments("[SoundManagerDebug]")
end

_G.PrintMissingSoundAssignments = printMissingSoundAssignments

task.spawn(MapOptimizer.Init)    -- background: must not delay PhoneService or other Init calls
SoundSanitizer.Init()            -- run immediately so invalid SoundIds are cleared before other systems start
if RunService:IsStudio() then
	printMissingSoundAssignments()
end
task.spawn(MapChunkStreamingService.Init) -- optional runtime chunk load/unload (requires workspace attribute)
ReceiptRouter.Init()
InventoryService.Init()
MoneyService.Init()
GamePassService.Init()
ProductService.Init()
SubscriptionService.Init()
BoostService.Init()
DownedService.Init()
ShieldService.Init()
CombatService.Init()
JobService.Init()
PhoneService.Init()
task.spawn(FishingService.Init)
PropertyOwnershipService.Init()
BurglaryService.Init()
HackingService.Init()
WeaponCaseDebugService.Init()
QuestService.Init()
CodeService.Init()
CarService.Init()
