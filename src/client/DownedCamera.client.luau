local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local CAMERA_HARD_FALLBACK_Y = -60

-- Track whether we have overridden the camera subject
local subjectOverrideActive = false
local lastCameraAdjustTime = 0
local CAMERA_ADJUST_COOLDOWN = 0.5

local function setDownedCameraSubject(character)
	local camera = Workspace.CurrentCamera
	if not camera or not character then return end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		camera.CameraSubject = root
		subjectOverrideActive = true
	end
end

local function restoreCameraSubject(character)
	if not subjectOverrideActive then return end
	local camera = Workspace.CurrentCamera
	if not camera then return end
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	subjectOverrideActive = false
end

-- Watch for IsDowned attribute changes
local function onAttributeChanged()
	local character = localPlayer.Character
	if localPlayer:GetAttribute("IsDowned") == true then
		setDownedCameraSubject(character)
	else
		restoreCameraSubject(character)
	end
end

localPlayer:GetAttributeChangedSignal("IsDowned"):Connect(onAttributeChanged)

-- Re-apply on character respawn in case subject reference is stale
localPlayer.CharacterAdded:Connect(function(character)
	subjectOverrideActive = false
	task.wait() -- let attributes replicate
	if localPlayer:GetAttribute("IsDowned") == true then
		setDownedCameraSubject(character)
	end
end)

-- Fallback: rescue camera if it ends up underground (debounced to avoid constant updates)
RunService.RenderStepped:Connect(function()
	if localPlayer:GetAttribute("IsDowned") ~= true then
		return
	end

	local camera = Workspace.CurrentCamera
	local character = localPlayer.Character
	if not camera or not character then return end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then return end

	local camPos = camera.CFrame.Position
	-- Only adjust camera every 0.5 seconds to prevent frame-by-frame jitter
	if camPos.Y < CAMERA_HARD_FALLBACK_Y then
		local now = os.clock()
		if now - lastCameraAdjustTime >= CAMERA_ADJUST_COOLDOWN then
			lastCameraAdjustTime = now
			local desiredPos = root.Position + Vector3.new(0, 6.5, 12)
			camera.CFrame = CFrame.lookAt(desiredPos, root.Position + Vector3.new(0, 2, 0))
		end
	end
end)
