--[[
LowClassDistrictPostApplyAudit_v2

Use after running LowClassDistrictChunker in APPLY mode.
]]

local CONFIG = {
	AUTO_FIX = false,
	APPLY_RENAMES = false,
	DISTRICT_PATH = { "CityAssets", "LowClassDistrict" },
	CHUNK_PREFIX = "Chunk_LC_",
	KNOWN_OVERRIDES = {
		["StreetGround"] = "Roads",
		["Decor"] = "Props",
	},

	-- Fill these after your first report run.
	RENAME_RULES = {
		{ chunk = "Chunk_LC_1_z0", category = "Buildings", from = "Skate Park", to = "BLD_SkatePark_01" },
		{ chunk = "Chunk_LC_1_z0", category = "Buildings", from = "PoliceStation", to = "BLD_PoliceStation_01" },
		{ chunk = "Chunk_LC_1_z0", category = "Buildings", from = "BoxingGym", to = "BLD_BoxingGym_01" },
		{ chunk = "Chunk_LC_1_z1", category = "Buildings", from = "Fast Food ", to = "BLD_FastFood_01" },
		{ chunk = "Chunk_LC_1_z1", category = "Buildings", from = "Low Class Stores", to = "BLD_LowClassStores_01" },

		{ chunk = "Chunk_LC_1_z1", category = "Props", from = "Neighborhood2", to = "PRP_Neighborhood_02" },
		{ chunk = "Chunk_LC_1_z2", category = "Props", from = "Tunnel", to = "PRP_Tunnel_01" },
		{ chunk = "Chunk_LC_2_z0", category = "Props", from = "Neighborhood1", to = "PRP_Neighborhood_01" },
		{ chunk = "Chunk_LC_2_z-2", category = "Props", from = "MeshPart", to = "PRP_ForestMesh_01" },
	},
}

local CATEGORIES = {
	Buildings = true,
	Roads = true,
	Props = true,
	Gameplay = true,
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

local function isChunkFolder(folder: Instance): boolean
	return folder:IsA("Folder") and string.find(folder.Name, "^" .. CONFIG.CHUNK_PREFIX) ~= nil
end

local function inferCategoryByName(instanceName: string): string?
	local forced = CONFIG.KNOWN_OVERRIDES[instanceName]
	if forced then
		return forced
	end

	local lowered = string.lower(instanceName)

	if string.sub(instanceName, 1, 4) == "BLD_" then
		return "Buildings"
	end
	if string.sub(instanceName, 1, 4) == "PRP_" then
		return "Props"
	end
	if string.sub(instanceName, 1, 3) == "RD_" then
		return "Roads"
	end
	if string.sub(instanceName, 1, 4) == "GMP_" then
		return "Gameplay"
	end

	if string.find(lowered, "road")
		or string.find(lowered, "street")
		or string.find(lowered, "sidewalk")
		or string.find(lowered, "curb")
		or string.find(lowered, "lane")
		or string.find(lowered, "intersection")
		or string.find(lowered, "junction")
		or string.find(lowered, "roundabout")
		or string.find(lowered, "tunnel")
		or string.find(lowered, "bridge")
		or string.find(lowered, "avenue")
		or string.find(lowered, "boulevard")
	then
		return "Roads"
	end

	if string.find(lowered, "prompt")
		or string.find(lowered, "trigger")
		or string.find(lowered, "spawn")
		or string.find(lowered, "npc")
	then
		return "Gameplay"
	end

	if string.find(lowered, "building")
		or string.find(lowered, "house")
		or string.find(lowered, "apartment")
		or string.find(lowered, "shop")
		or string.find(lowered, "police")
		or string.find(lowered, "gym")
		or string.find(lowered, "food")
		or string.find(lowered, "store")
		or string.find(lowered, "skate")
	then
		return "Buildings"
	end

	if string.find(lowered, "decor")
		or string.find(lowered, "tree")
		or string.find(lowered, "nature")
		or string.find(lowered, "bench")
		or string.find(lowered, "lamp")
		or string.find(lowered, "fish")
		or string.find(lowered, "lake")
		or string.find(lowered, "trailer")
		or string.find(lowered, "forest")
		or string.find(lowered, "rock")
	then
		return "Props"
	end

	return nil
end

local function ensureCategoryFolder(chunkFolder: Instance, category: string): Folder
	local categoryFolder = chunkFolder:FindFirstChild(category)
	if categoryFolder and categoryFolder:IsA("Folder") then
		return categoryFolder
	end
	local created = Instance.new("Folder")
	created.Name = category
	created.Parent = chunkFolder
	return created
end

local function applyRenameRules(district: Instance): (number, number, number)
	local renamed = 0
	local missingTargets = 0
	local alreadyRenamed = 0

	for _, rule in ipairs(CONFIG.RENAME_RULES) do
		local chunkFolder = district:FindFirstChild(rule.chunk)
		if not chunkFolder or not chunkFolder:IsA("Folder") then
			missingTargets += 1
			print(string.format("[RENAME-MISS] chunk not found: %s", rule.chunk))
			continue
		end

		local categoryFolder = chunkFolder:FindFirstChild(rule.category)
		if not categoryFolder or not categoryFolder:IsA("Folder") then
			missingTargets += 1
			print(string.format("[RENAME-MISS] category not found: %s/%s", rule.chunk, rule.category))
			continue
		end

		local matches = {}
		for _, child in ipairs(categoryFolder:GetChildren()) do
			if child.Name == rule.from then
				table.insert(matches, child)
			end
		end

		if rule.to then
			if categoryFolder:FindFirstChild(rule.to) then
				alreadyRenamed += 1
				print(string.format("[RENAME-SKIP] already renamed: %s/%s/%s", rule.chunk, rule.category, rule.to))
				continue
			end

			if #matches == 0 then
				missingTargets += 1
				print(string.format("[RENAME-MISS] source not found: %s/%s/%s", rule.chunk, rule.category, rule.from))
				continue
			end

			local target = matches[1]
			if CONFIG.APPLY_RENAMES then
				target.Name = rule.to
				print(string.format("[RENAMED] %s -> %s", rule.from, rule.to))
			else
				print(string.format("[RENAME-DRY] %s -> %s", target:GetFullName(), rule.to))
			end
			renamed += 1
		else
			local foundPrefixed = false
			for _, child in ipairs(categoryFolder:GetChildren()) do
				if string.find(child.Name, "^" .. rule.toPrefix .. "_%d%d$") then
					foundPrefixed = true
					break
				end
			end

			if foundPrefixed and #matches == 0 then
				alreadyRenamed += 1
				print(string.format("[RENAME-SKIP] already renamed with prefix: %s/%s/%s", rule.chunk, rule.category, rule.toPrefix))
				continue
			end

			if #matches == 0 then
				missingTargets += 1
				print(string.format("[RENAME-MISS] source not found: %s/%s/%s", rule.chunk, rule.category, rule.from))
				continue
			end

			for index, target in ipairs(matches) do
				local newName = string.format("%s_%02d", rule.toPrefix, index)
				if CONFIG.APPLY_RENAMES then
					target.Name = newName
					print(string.format("[RENAMED] %s -> %s", rule.from, newName))
				else
					print(string.format("[RENAME-DRY] %s -> %s", target:GetFullName(), newName))
				end
				renamed += 1
			end
		end
	end

	return renamed, missingTargets, alreadyRenamed
end

local function auditAndOptionallyFix()
	local district = findByPath(workspace, CONFIG.DISTRICT_PATH)
	if not district then
		error("Could not find workspace/CityAssets/LowClassDistrict")
	end

	print("[AUDIT-V2] running LowClassDistrict audit")
	local renamedCount, renameMisses, renameSkips = applyRenameRules(district)

	local chunks = 0
	local checked = 0
	local suspicious = 0
	local moved = 0
	local unknown = 0

	for _, maybeChunk in ipairs(district:GetChildren()) do
		if isChunkFolder(maybeChunk) then
			chunks += 1
			for _, categoryFolder in ipairs(maybeChunk:GetChildren()) do
				if categoryFolder:IsA("Folder") and CATEGORIES[categoryFolder.Name] then
					for _, child in ipairs(categoryFolder:GetChildren()) do
						checked += 1
						local inferred = inferCategoryByName(child.Name)
						if inferred == nil then
							unknown += 1
							print(string.format("[AMBIGUOUS] %s has ambiguous name for category inference", child:GetFullName()))
						elseif inferred ~= categoryFolder.Name then
							suspicious += 1
							print(string.format("[AUDIT] %s appears in %s but looks like %s", child:GetFullName(), categoryFolder.Name, inferred))
							if CONFIG.AUTO_FIX then
								local target = ensureCategoryFolder(maybeChunk, inferred)
								child.Parent = target
								moved += 1
								print(string.format("[FIX] moved to %s", target:GetFullName()))
							end
						end
					end
				end
			end
		end
	end

	print("-------------------")
	print("LowClassDistrict Post-Apply Audit v2")
	print(string.format("Mode: %s", CONFIG.AUTO_FIX and "AUTO_FIX" or "REPORT_ONLY"))
	print(string.format("Rename mode: %s", CONFIG.APPLY_RENAMES and "APPLY_RENAMES" or "RENAME_DRY_RUN"))
	print(string.format("Chunks found: %d", chunks))
	print(string.format("Objects checked: %d", checked))
	print(string.format("Suspicious placements: %d", suspicious))
	print(string.format("Ambiguous names (manual review): %d", unknown))
	print(string.format("Moved by auto-fix: %d", moved))
	print(string.format("Renamed by rules: %d", renamedCount))
	print(string.format("Rename skips (already done): %d", renameSkips))
	print(string.format("Rename misses: %d", renameMisses))
	print("-------------------")

	if chunks == 0 then
		warn("No chunk folders found for prefix " .. CONFIG.CHUNK_PREFIX .. ". Run LowClassDistrictChunker with DRY_RUN = false first, or verify CHUNK_PREFIX matches your chunk folder names.")
		return
	end

	if not CONFIG.APPLY_RENAMES then
		warn("Rename dry run mode. Set CONFIG.APPLY_RENAMES = true to apply configured renames.")
	end
	if not CONFIG.AUTO_FIX then
		warn("Report-only mode. Set CONFIG.AUTO_FIX = true to apply suggested category moves.")
	end
end

auditAndOptionallyFix()
