local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local BACK_TAG = "PhoneBackButton"
local HOME_TAG = "PhoneHomeButton"

local function tagIfMatches(inst)
    if not inst then return end
    if not inst:IsA("Instance") then return end
    local name = inst.Name
    if name == "BackButton" then
        if not CollectionService:HasTag(inst, BACK_TAG) then
            CollectionService:AddTag(inst, BACK_TAG)
        end
    elseif name == "HomeButton" or name == "GoHome" then
        if not CollectionService:HasTag(inst, HOME_TAG) then
            CollectionService:AddTag(inst, HOME_TAG)
        end
    end
end

local function tagDescendants(root)
    if not root then return end
    for _, d in ipairs(root:GetDescendants()) do
        tagIfMatches(d)
    end
end

-- Tag the PhoneGUI template inside StarterGui if present (so copies inherit tags)
local function tagStarterPhoneGui()
    local starterPhone = StarterGui:FindFirstChild("PhoneGUI", true)
    if starterPhone then
        tagDescendants(starterPhone)
        warn("[PhoneGuiTagger] Tagged StarterGui PhoneGUI descendants")
    end
end

tagStarterPhoneGui()

Players.PlayerAdded:Connect(function(player)
    -- Wait for PlayerGui to replicate
    local playerGui = player:WaitForChild("PlayerGui", 10)
    if not playerGui then return end

    -- Tag any existing PhoneGUI instance under this player's PlayerGui
    local phoneGui = playerGui:FindFirstChild("PhoneGUI", true)
    if phoneGui then
        tagDescendants(phoneGui)
        warn("[PhoneGuiTagger] Tagged PhoneGUI for player: " .. player.Name)
    end

    -- Tag Back/Home buttons that are added later
    playerGui.DescendantAdded:Connect(function(desc)
        -- small delay to ensure properties are present
        task.defer(function()
            tagIfMatches(desc)
        end)
    end)
end)

print("[PhoneGuiTagger] Initialized")
