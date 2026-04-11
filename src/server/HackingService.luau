local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HackingConfig = require(ReplicatedStorage.Shared.HackingConfig)
local JobConfig = require(ReplicatedStorage.Shared.JobConfig)
local InventoryService = require(script.Parent.InventoryService)
local MoneyService = require(script.Parent.MoneyService)
local JobService = require(script.Parent.JobService)

local HackingService = {}

local atmCooldownByPart = {}
local providerRegistered = false

local function now()
	return os.clock()
end

local function hasTagInHierarchy(instance, tagName)
	local current = instance
	while current do
		if CollectionService:HasTag(current, tagName) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function getStringAttributeInHierarchy(instance, attrName)
	local current = instance
	while current do
		local value = current:GetAttribute(attrName)
		if typeof(value) == "string" then
			return value
		end
		current = current.Parent
	end
	return nil
end

local function isTaggedHackATM(instance)
	return hasTagInHierarchy(instance, HackingConfig.Tags.LowATM)
		or hasTagInHierarchy(instance, HackingConfig.Tags.MiddleATM)
		or hasTagInHierarchy(instance, HackingConfig.Tags.HighATM)
		or hasTagInHierarchy(instance, HackingConfig.Tags.BankATM)
end

local function getAreaType(instance)
	if hasTagInHierarchy(instance, HackingConfig.Tags.BankATM) then
		return "bank"
	end
	if hasTagInHierarchy(instance, HackingConfig.Tags.HighATM) then
		return "high"
	end
	if hasTagInHierarchy(instance, HackingConfig.Tags.MiddleATM) then
		return "middle"
	end
	if hasTagInHierarchy(instance, HackingConfig.Tags.LowATM) then
		return "low"
	end

	local attr = getStringAttributeInHierarchy(instance, "HackingAreaType")
	if attr then
		return HackingConfig.normalizeAreaType(attr)
	end
	local fallback = getStringAttributeInHierarchy(instance, "AreaType")
	if fallback then
		return HackingConfig.normalizeAreaType(fallback)
	end
	return "low"
end

local function isHackableATM(instance)
	if not instance or not instance.Parent then
		return false
	end
	if instance:IsA("BasePart") and (instance:GetAttribute("IsATM") == true or string.lower(instance.Name) == "atm") then
		return true
	end
	if isTaggedHackATM(instance) then
		return true
	end
	return typeof(instance:GetAttribute("HackingAreaType")) == "string"
		or typeof(instance:GetAttribute("AreaType")) == "string"
end

local function getJobTier(jobId)
	for index, configuredJobId in ipairs(JobConfig.JobOrder) do
		if configuredJobId == jobId then
			return index
		end
	end
	return 0
end

local function hasRequiredHackingTier(player)
	local activeJobId = JobService.GetJobId(player)
	if activeJobId == "hacking" then
		return true
	end
	-- Backward-compatible fallback for future tier trees that might sit above hacking.
	return getJobTier(activeJobId) >= getJobTier("hacking")
end

local function hasAreaAccess(player, atmInstance)
	local level = JobService.GetJobLevel(player, "hacking")
	local areaType = getAreaType(atmInstance)
	if not hasRequiredHackingTier(player) then
		return false, areaType, level, "inactive_job"
	end
	return level >= HackingConfig.getAreaUnlockLevel(areaType), areaType, level, "level_locked"
end

local function isOnCooldown(map, key)
	local expiresAt = map[key]
	if typeof(expiresAt) ~= "number" then
		return false
	end
	return now() < expiresAt
end

local function setCooldown(map, key, seconds)
	map[key] = now() + seconds
end

local function applyHackingPayoutBonus(player, amount)
	local level = JobService.GetJobLevel(player, "hacking")
	local bonusPercent = JobConfig.getPayoutBonusPercent("hacking", level)
	return math.max(0, math.floor((amount * (1 + (bonusPercent / 100))) + 0.5))
end

local function isHackingToolEquipped(player, itemId)
	local character = player.Character
	if not character then
		return false
	end

	local wanted = string.lower(itemId)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			local toolItemId = child:GetAttribute("ItemId") or child:GetAttribute("InventoryItemId")
			if typeof(toolItemId) == "string" and string.lower(toolItemId) == wanted then
				return true
			end
			if string.lower(child.Name) == wanted then
				return true
			end
		end
	end

	return false
end

local function getEquippedAllowedHackingTool(player, allowedItemIds)
	for _, itemId in ipairs(allowedItemIds) do
		if isHackingToolEquipped(player, itemId) then
			return itemId
		end
	end
	return nil
end

local function hasAnyAllowedHackingToolCarried(player, allowedItemIds)
	for _, itemId in ipairs(allowedItemIds) do
		if InventoryService.GetCarriedCount(player, itemId) > 0 then
			return true
		end
	end
	return false
end

local function getHackFailure(player, atmInstance)
	if not isHackableATM(atmInstance) then
		return "This ATM cannot be hacked"
	end

	if isOnCooldown(atmCooldownByPart, atmInstance) then
		return "ATM is cooling down"
	end

	local hasAccess, areaType, _, accessReason = hasAreaAccess(player, atmInstance)
	if not hasAccess then
		if accessReason == "inactive_job" then
			return "Need Hacking tier to hack ATMs"
		end
		return string.format("Need Hacking level %d", HackingConfig.getAreaUnlockLevel(areaType))
	end

	local allowedTools = HackingConfig.getAllowedToolItemIds(areaType)
	local requiredToolHint = HackingConfig.getRequiredToolHint(areaType)
	if not hasAnyAllowedHackingToolCarried(player, allowedTools) then
		return string.format("Need %s or better to hack this ATM", requiredToolHint)
	end

	if not getEquippedAllowedHackingTool(player, allowedTools) then
		return string.format("Equip %s or better to hack", requiredToolHint)
	end

	return nil, areaType
end

function HackingService.GetATMInfo(player, atmInstance)
	if not isHackableATM(atmInstance) then
		return {
			available = false,
		}
	end

	local areaType = getAreaType(atmInstance)
	local reason = getHackFailure(player, atmInstance)
	return {
		available = true,
		areaType = areaType,
		label = HackingConfig.getATMLabel(areaType),
		buttonText = "Hack",
		ready = reason == nil,
		reason = reason,
	}
end

function HackingService.TryHackATM(player, atmInstance)
	local reason, areaType = getHackFailure(player, atmInstance)
	if reason then
		return false, reason
	end

	local level = JobService.GetJobLevel(player, "hacking")
	local successChance = HackingConfig.getHackSuccessChance(areaType, level)
	local randomSource = Random.new(math.floor(now() * 1000) + player.UserId)

	setCooldown(atmCooldownByPart, atmInstance, HackingConfig.ATM_COOLDOWN_SECONDS)

	if randomSource:NextNumber() > successChance then
		return false, string.format("Hack failed (%.0f%% success chance)", successChance * 100)
	end

	local range = HackingConfig.getCashRange(areaType)
	local baseRoll = randomSource:NextInteger(range.min, range.max)
	local payout = applyHackingPayoutBonus(player, baseRoll)

	MoneyService.AddMoney(player, payout)
	JobService.AddXp(player, "hacking", HackingConfig.XP.HackATM)

	return true, string.format("Hacked %s for $%d", HackingConfig.getATMLabel(areaType), payout), payout
end

function HackingService.Init()
	if providerRegistered then
		return
	end

	MoneyService.RegisterATMHackProvider(HackingService)
	providerRegistered = true
end

return HackingService
