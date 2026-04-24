local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local InventoryConfig = require(ReplicatedStorage.Shared.InventoryConfig)
local InventoryRemotes = require(ReplicatedStorage.Shared.InventoryRemotes)

local WeaponCaseDebugService = {}

local WEAPON_CASE_TAG = "WeaponCase"
local PROMPT_NAME = "WeaponCaseDebugPrompt"
local LATCHES_TAG = "Latches"
local TOP_TAG = "Top"
local SPAWN_LOCATION_TAG = "SpawnLocation"
local PREVIEW_TOOLS_FOLDER_NAME = "WeaponCasePreviewTools"

local function ensurePreviewToolsFolder()
local folder = ReplicatedStorage:FindFirstChild(PREVIEW_TOOLS_FOLDER_NAME)
if folder and not folder:IsA("Folder") then
folder:Destroy()
folder = nil
end
if not folder then
folder = Instance.new("Folder")
folder.Name = PREVIEW_TOOLS_FOLDER_NAME
folder.Parent = ReplicatedStorage
end
return folder
end

local function findToolTemplateByItemId(itemId)
if typeof(itemId) ~= "string" or itemId == "" then
return nil
end

local wanted = string.lower(itemId)
local roots = {
ServerStorage:FindFirstChild("Tools"),
ReplicatedStorage:FindFirstChild("Tools"),
}

for _, root in ipairs(roots) do
if root then
local direct = root:FindFirstChild(itemId, true)
if direct and direct:IsA("Tool") then
return direct
end

for _, descendant in ipairs(root:GetDescendants()) do
if descendant:IsA("Tool") then
local attrItemId = descendant:GetAttribute("ItemId")
if typeof(attrItemId) == "string" and string.lower(attrItemId) == wanted then
return descendant
end

local attrInventoryItemId = descendant:GetAttribute("InventoryItemId")
if typeof(attrInventoryItemId) == "string" and string.lower(attrInventoryItemId) == wanted then
return descendant
end

if string.lower(descendant.Name) == wanted then
return descendant
end
end
end
end
end

return nil
end

local function ensurePreviewToolsForCases()
local previewFolder = ensurePreviewToolsFolder()
local uniqueItemIds = {}

for _, caseDef in pairs(InventoryConfig.WeaponCases) do
if typeof(caseDef) == "table" and typeof(caseDef.rewards) == "table" then
for _, reward in ipairs(caseDef.rewards) do
if typeof(reward) == "table" and typeof(reward.itemId) == "string" then
uniqueItemIds[reward.itemId] = true
end
end
end
end

for itemId in pairs(uniqueItemIds) do
if not previewFolder:FindFirstChild(itemId) then
local template = findToolTemplateByItemId(itemId)
if template then
local clone = template:Clone()
clone.Name = itemId
clone.Parent = previewFolder
else
warn(string.format("[WeaponCase Preview] Missing tool template for itemId=%s", itemId))
end
end
end
end

local function ensureFocusRemote()
local folder = ReplicatedStorage:FindFirstChild(InventoryRemotes.FolderName)
if folder and not folder:IsA("Folder") then
folder:Destroy()
folder = nil
end
if not folder then
folder = Instance.new("Folder")
folder.Name = InventoryRemotes.FolderName
folder.Parent = ReplicatedStorage
end

local remote = folder:FindFirstChild(InventoryRemotes.WeaponCaseFocus)
if remote and not remote:IsA("RemoteEvent") then
remote:Destroy()
remote = nil
end
if not remote then
remote = Instance.new("RemoteEvent")
remote.Name = InventoryRemotes.WeaponCaseFocus
remote.Parent = folder
end
end

local function tagCaseParts(caseInstance)
if not caseInstance or not caseInstance.Parent then
return
end

local caseModel = caseInstance:IsA("Model") and caseInstance or caseInstance:FindFirstAncestorOfClass("Model")
if not caseModel then
return
end

local latches = caseModel:FindFirstChild("Latches")
if latches and latches:IsA("BasePart") then
CollectionService:AddTag(latches, LATCHES_TAG)
end

local top = caseModel:FindFirstChild("Top")
if top and top:IsA("BasePart") then
CollectionService:AddTag(top, TOP_TAG)
end

local spawnLocation = caseModel:FindFirstChild("SpawnLocation")
if spawnLocation and spawnLocation:IsA("BasePart") then
CollectionService:AddTag(spawnLocation, SPAWN_LOCATION_TAG)
end
end

local function removeDebugPrompts(caseInstance)
if not caseInstance or not caseInstance.Parent then
return
end

local caseModel = caseInstance:IsA("Model") and caseInstance or caseInstance:FindFirstAncestorOfClass("Model")
if not caseModel then
return
end

for _, descendant in ipairs(caseModel:GetDescendants()) do
if descendant:IsA("ProximityPrompt") and descendant.Name == PROMPT_NAME then
descendant:Destroy()
end
end
end

function WeaponCaseDebugService.Init()
ensureFocusRemote()
ensurePreviewToolsForCases()

for _, caseInstance in ipairs(CollectionService:GetTagged(WEAPON_CASE_TAG)) do
removeDebugPrompts(caseInstance)
tagCaseParts(caseInstance)
end

CollectionService:GetInstanceAddedSignal(WEAPON_CASE_TAG):Connect(function(caseInstance)
removeDebugPrompts(caseInstance)
tagCaseParts(caseInstance)
end)
end

return WeaponCaseDebugService
