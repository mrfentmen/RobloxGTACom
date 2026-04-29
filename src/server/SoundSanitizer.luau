-- SoundSanitizer (Server)
-- Runs once at startup. Blanks any Sound instances with invalid asset IDs
-- (rbxassetid://0, rbxassetid://90) across all accessible containers.
-- Logs a single summary line and is silent if nothing needs fixing.

local INVALID_IDS = {
	["rbxassetid://0"]  = true,
	["rbxassetid://90"] = true,
	["0"]               = true,
	["90"]              = true,
}

local SCAN_ROOTS = {
	workspace,
	game:GetService("ReplicatedStorage"),
	game:GetService("StarterGui"),
	game:GetService("StarterPlayer"),
}

-- ServerStorage may have hidden model content (quickhide, etc.)
local ok, serverStorage = pcall(function()
	return game:GetService("ServerStorage")
end)
if ok and serverStorage then
	table.insert(SCAN_ROOTS, serverStorage)
end

local function Init()
	local fixed = 0
	for _, root in ipairs(SCAN_ROOTS) do
		for _, instance in ipairs(root:GetDescendants()) do
			if instance:IsA("Sound") then
				local id = tostring(instance.SoundId):lower()
				if INVALID_IDS[id] then
					instance.SoundId = ""
					fixed += 1
				end
			end
		end
	end
	if fixed > 0 then
		print(string.format("[SoundSanitizer] Cleared %d invalid SoundId(s) (rbxassetid://0, rbxassetid://90)", fixed))
	end
end

return { Init = Init }
