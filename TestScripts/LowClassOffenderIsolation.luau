--[[
LowClassOffenderIsolation

Use this script to A/B test FPS impact from specific heavy LowClass models.

Modes:
- HIDE_TARGETS: moves configured targets from Workspace to ServerStorage stash.
- RESTORE_TARGETS: moves stashed targets back to their original parents.

Default mode is DRY_RUN.
]]

local ServerStorage = game:GetService("ServerStorage")

local CONFIG = {
	DRY_RUN = true,
	MODE = "HIDE_TARGETS", -- "HIDE_TARGETS" | "RESTORE_TARGETS"
	DISTRICT_PATH = { "CityAssets", "LowClassDistrict" },
	STASH_FOLDER_NAME = "LowClassIsolationStash",

	-- Paths are relative to LowClassDistrict.
	TARGET_RELATIVE_PATHS = {
		"Chunk_LC_1_z1/Buildings/BLD_FastFood_01/Burger King",
		"Chunk_LC_1_z1/Buildings/BLD_LowClassStores_01/Gun Store/WallGunsDisplay",
		"Chunk_LC_1_z1/Buildings/BLD_LowClassStores_01/Gun Store/Signage",
	},
}

local function findByPath(root: Instance, path: { string }): Instance?
	local current: Instance? = root
	for _, name in ipairs(path) do
		if not current then
			return nil
		end
		current = current:FindFirstChild(name)
	end
	return current
end

local function splitPath(path: string): { string }
	local parts = {}
	for part in string.gmatch(path, "[^/]+") do
		table.insert(parts, part)
	end
	return parts
end

local function getOrCreateFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = name
	created.Parent = parent
	return created
end

local function ensurePath(root: Instance, pathParts: { string }): Instance?
	local current: Instance = root
	for _, name in ipairs(pathParts) do
		current = getOrCreateFolder(current, name)
	end
	return current
end

local function ensureStashRoot(): Folder
	local existing = ServerStorage:FindFirstChild(CONFIG.STASH_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = CONFIG.STASH_FOLDER_NAME
	created.Parent = ServerStorage
	return created
end

local function runHide()
	local district = findByPath(workspace, CONFIG.DISTRICT_PATH)
	if not district then
		error("Could not find workspace/CityAssets/LowClassDistrict")
	end

	local stashRoot = ensureStashRoot()
	local hidden = 0
	local missing = 0

	for _, relativePath in ipairs(CONFIG.TARGET_RELATIVE_PATHS) do
		local target = findByPath(district, splitPath(relativePath))
		if not target then
			missing += 1
			print(string.format("[MISS] %s", relativePath))
			continue
		end

		local parent = target.Parent
		if not parent then
			missing += 1
			print(string.format("[MISS] no parent: %s", target:GetFullName()))
			continue
		end

		if CONFIG.DRY_RUN then
			print(string.format("[DRY-RUN HIDE] %s", target:GetFullName()))
			hidden += 1
		else
			local slot = getOrCreateFolder(stashRoot, string.format("Entry_%03d", hidden + 1))
			slot:SetAttribute("RelativePath", relativePath)
			slot:SetAttribute("OriginalParentPath", table.concat({ table.unpack(CONFIG.DISTRICT_PATH), table.concat(splitPath(relativePath), "/") }, "/"))
			target.Parent = slot
			print(string.format("[HIDDEN] %s", relativePath))
			hidden += 1
		end
	end

	print("-------------------")
	print("LowClass Offender Isolation")
	print(string.format("Mode: %s", CONFIG.DRY_RUN and "DRY_RUN" or "APPLY"))
	print(string.format("Action: %s", CONFIG.MODE))
	print(string.format("Targets hidden: %d", hidden))
	print(string.format("Targets missing: %d", missing))
	print("-------------------")
end

local function runRestore()
	local district = findByPath(workspace, CONFIG.DISTRICT_PATH)
	if not district then
		error("Could not find workspace/CityAssets/LowClassDistrict")
	end

	local stashRoot = ServerStorage:FindFirstChild(CONFIG.STASH_FOLDER_NAME)
	if not stashRoot or not stashRoot:IsA("Folder") then
		warn("No stash found. Nothing to restore.")
		return
	end

	local restored = 0
	local failed = 0

	for _, slot in ipairs(stashRoot:GetChildren()) do
		if not slot:IsA("Folder") then
			continue
		end

		local relativePath = slot:GetAttribute("RelativePath")
		if typeof(relativePath) ~= "string" then
			failed += 1
			print(string.format("[RESTORE-MISS] slot missing RelativePath: %s", slot:GetFullName()))
			continue
		end

		local pathParts = splitPath(relativePath)
		if #pathParts < 1 then
			failed += 1
			print(string.format("[RESTORE-MISS] bad path in slot: %s", slot:GetFullName()))
			continue
		end

		local targetName = pathParts[#pathParts]
		table.remove(pathParts, #pathParts)

		local parentFolder = ensurePath(district, pathParts)
		if not parentFolder then
			failed += 1
			print(string.format("[RESTORE-MISS] could not resolve parent for: %s", relativePath))
			continue
		end

		local target = slot:FindFirstChild(targetName)
		if not target then
			-- fallback: restore first child if name changed
			local children = slot:GetChildren()
			target = children[1]
		end

		if not target then
			failed += 1
			print(string.format("[RESTORE-MISS] no hidden object in slot for: %s", relativePath))
			continue
		end

		if CONFIG.DRY_RUN then
			print(string.format("[DRY-RUN RESTORE] %s -> %s", target:GetFullName(), relativePath))
			restored += 1
		else
			target.Parent = parentFolder
			slot:Destroy()
			print(string.format("[RESTORED] %s", relativePath))
			restored += 1
		end
	end

	print("-------------------")
	print("LowClass Offender Isolation")
	print(string.format("Mode: %s", CONFIG.DRY_RUN and "DRY_RUN" or "APPLY"))
	print(string.format("Action: %s", CONFIG.MODE))
	print(string.format("Targets restored: %d", restored))
	print(string.format("Restore failures: %d", failed))
	print("-------------------")
end

if CONFIG.MODE == "HIDE_TARGETS" then
	runHide()
elseif CONFIG.MODE == "RESTORE_TARGETS" then
	runRestore()
else
	error("Invalid CONFIG.MODE. Use HIDE_TARGETS or RESTORE_TARGETS")
end
