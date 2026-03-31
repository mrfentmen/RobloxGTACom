local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer

local ATTR_ANIMATION_STATE = "DownedAnimationState"
local ANIM_STATE_NORMAL = "normal"

local CUSTOM_ANIMATION_ATTR = {
	downed = "DownedAnimId",
	carried = "CarriedAnimId",
	stomp = "StompAnimId",
	official_dead = "OfficialDeathAnimId",
}

local DEFAULT_ANIMATION_IDS = {
	downed = 0,
	carried = 0,
	stomp = 0,
	official_dead = 0,
}

local humanoid = nil
local animator = nil
local activeTrack = nil
local activeState = nil

local function normalizeAnimationId(rawValue)
	if typeof(rawValue) == "number" then
		if rawValue <= 0 then
			return nil
		end
		return string.format("rbxassetid://%d", math.floor(rawValue))
	end

	if typeof(rawValue) ~= "string" then
		return nil
	end

	if rawValue == "" then
		return nil
	end

	if string.find(rawValue, "rbxassetid://", 1, true) == 1 then
		return rawValue
	end

	local digits = string.match(rawValue, "%d+")
	if not digits then
		return nil
	end
	return "rbxassetid://" .. digits
end

local function getAnimationAssetIdForState(animationState)
	local customAttrName = CUSTOM_ANIMATION_ATTR[animationState]
	if customAttrName then
		local customId = normalizeAnimationId(localPlayer:GetAttribute(customAttrName))
		if customId then
			return customId
		end
	end

	return normalizeAnimationId(DEFAULT_ANIMATION_IDS[animationState])
end

local function stopActiveTrack()
	if not activeTrack then
		return
	end
	activeTrack:Stop(0.12)
	activeTrack:Destroy()
	activeTrack = nil
end

local function applyAnimationState(animationState)
	if animationState == activeState then
		return
	end
	activeState = animationState

	stopActiveTrack()
	if animationState == ANIM_STATE_NORMAL then
		return
	end

	if not animator then
		return
	end

	local animationAssetId = getAnimationAssetIdForState(animationState)
	if not animationAssetId then
		return
	end

	local animation = Instance.new("Animation")
	animation.AnimationId = animationAssetId

	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	animation:Destroy()

	if not ok or not track then
		return
	end

	track.Priority = Enum.AnimationPriority.Action
	track.Looped = animationState ~= "official_dead" and animationState ~= "stomp"
	track:Play(0.12, 1, 1)
	activeTrack = track
end

local function bindCharacter(character)
	stopActiveTrack()
	activeState = nil

	humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then
		animator = nil
		return
	end

	animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	local animationState = localPlayer:GetAttribute(ATTR_ANIMATION_STATE)
	if typeof(animationState) == "string" then
		applyAnimationState(animationState)
	end
end

localPlayer:GetAttributeChangedSignal(ATTR_ANIMATION_STATE):Connect(function()
	local animationState = localPlayer:GetAttribute(ATTR_ANIMATION_STATE)
	if typeof(animationState) ~= "string" then
		applyAnimationState(ANIM_STATE_NORMAL)
		return
	end
	applyAnimationState(animationState)
end)

localPlayer.CharacterAdded:Connect(bindCharacter)
if localPlayer.Character then
	bindCharacter(localPlayer.Character)
end
