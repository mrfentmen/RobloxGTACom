local Players = game:GetService("Players")

local ShieldService = {}

local DEFAULT_MAX_SHIELD = 100
local BODY_ARMOR_RESTORE_AMOUNT = DEFAULT_MAX_SHIELD

local shieldByUserId = {}

local function getState(player)
	local state = shieldByUserId[player.UserId]
	if state then
		return state
	end

	state = {
		current = 0,
		max = DEFAULT_MAX_SHIELD,
	}
	shieldByUserId[player.UserId] = state
	return state
end

local function syncAttributes(player)
	local state = getState(player)
	local maxShield = math.max(1, math.floor(state.max or DEFAULT_MAX_SHIELD))
	local currentShield = math.clamp(math.floor(state.current or 0), 0, maxShield)

	state.max = maxShield
	state.current = currentShield

	player:SetAttribute("ShieldMax", maxShield)
	player:SetAttribute("ShieldCurrent", currentShield)
	player:SetAttribute("ShieldFraction", currentShield / maxShield)
end

local function resetShield(player)
	local state = getState(player)
	state.current = 0
	state.max = DEFAULT_MAX_SHIELD
	syncAttributes(player)
end

function ShieldService.GetSnapshot(player)
	local state = getState(player)
	return {
		current = state.current,
		max = state.max,
	}
end

function ShieldService.CanUseBodyArmor(player)
	local state = getState(player)
	if state.current >= state.max then
		return false, "Shield is already full"
	end
	return true
end

function ShieldService.ApplyBodyArmor(player)
	local canUse, reason = ShieldService.CanUseBodyArmor(player)
	if not canUse then
		return false, reason
	end

	local state = getState(player)
	state.current = math.clamp(state.current + BODY_ARMOR_RESTORE_AMOUNT, 0, state.max)
	syncAttributes(player)
	return true
end

function ShieldService.AddShield(player, amount)
	if not player then
		return 0, 0, DEFAULT_MAX_SHIELD
	end

	local addAmount = math.max(0, math.floor(amount or 0))
	if addAmount <= 0 then
		local state = getState(player)
		return 0, state.current, state.max
	end

	local state = getState(player)
	local before = state.current
	state.current = math.clamp(state.current + addAmount, 0, state.max)
	syncAttributes(player)

	return state.current - before, state.current, state.max
end

function ShieldService.AbsorbDamage(player, incomingDamage)
	local rawDamage = math.max(0, math.floor(incomingDamage or 0))
	if rawDamage <= 0 then
		return 0, 0
	end

	if not player then
		return rawDamage, 0
	end

	local state = getState(player)
	if state.current <= 0 then
		return rawDamage, 0
	end

	local absorbed = math.min(state.current, rawDamage)
	state.current = state.current - absorbed
	syncAttributes(player)

	return rawDamage - absorbed, absorbed
end

function ShieldService.ApplyDamage(player, incomingDamage)
	local rawDamage = math.max(0, math.floor(incomingDamage or 0))
	if rawDamage <= 0 then
		return 0, 0
	end

	if not player then
		return 0, 0
	end

	local character = player.Character
	if not character then
		return 0, 0
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return 0, 0
	end

	local damageToHealth, absorbedByShield = ShieldService.AbsorbDamage(player, rawDamage)
	if damageToHealth > 0 then
		humanoid:TakeDamage(damageToHealth)
	end

	return damageToHealth, absorbedByShield
end

function ShieldService.Init()
	Players.PlayerAdded:Connect(function(player)
		resetShield(player)

		player.CharacterAdded:Connect(function()
			-- Shield does not persist through death/respawn.
			resetShield(player)
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		shieldByUserId[player.UserId] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		resetShield(player)

		player.CharacterAdded:Connect(function()
			resetShield(player)
		end)
	end
end

return ShieldService