--[[
MidClassDistrictPostApplyAudit_v2

Use after running MidClassDistrictChunker in APPLY mode.
]]

local CONFIG = {
	AUTO_FIX = false,
	APPLY_RENAMES = false,
	DISTRICT_PATH = { "CityAssets", "MidClassDistrict" },
	CHUNK_PREFIX = "Chunk_MC_",
	KNOWN_OVERRIDES = {
		["StreetGround"] = "Roads",
		["Decor"] = "Props",
	},

	RENAME_RULES = {
		{ chunk = "Chunk_MC_1_z1", category = "Buildings", from = "CarDealership", to = "BLD_CarDealership_01" },
		{ chunk = "Chunk_MC_1_z1", category = "Props", from = "School", to = "PRP_SchoolArea_01" },
		{ chunk = "Chunk_MC_0_z-1", category = "Buildings", from = "RESTRANT", to = "BLD_Restaurant_01" },
		{ chunk = "Chunk_MC_0_z-1", category = "Buildings", from = "Model", to = "BLD_MidClass_Unknown_01" },
		{ chunk = "Chunk_MC_0_z0", category = "Buildings", from = "Gym", to = "BLD_Gym_01" },
		{ chunk = "Chunk_MC_0_z0", category = "Props", from = "Center", to = "PRP_CenterArea_01" },
		{ chunk = "Chunk_MC_1_z0", category = "Buildings", from = "CenterTown", to = "BLD_CenterTown_01" },
		{ chunk = "Chunk_MC_0_z1", category = "Buildings", from = "School", to = "BLD_School_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "LakeTurn", to = "PRP_LakeTurn_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Lake Roks", to = "PRP_LakeRocks_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Fish", to = "PRP_Fish_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Jellyfish", to = "PRP_Jellyfish_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Magikarp, the Fish Pokemon", to = "PRP_Magikarp_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Model", toPrefix = "PRP_LakeModel" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Not So Hungry Monster Fish", to = "PRP_MonsterFish_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Fish (karasyonok karasyonok)", to = "PRP_FishKara_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "MeshPart", to = "PRP_LakeMesh_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Blowfish", to = "PRP_Blowfish_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Part", to = "PRP_LakePart_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Folder", to = "PRP_LakeFolder_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "HappyMask", to = "PRP_HappyMask_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Dead Body", to = "PRP_DeadBody_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "SCP-096", toPrefix = "PRP_SCP096" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "SCP-173", to = "PRP_SCP173_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Scp template", to = "PRP_SCPTemplate_01" },
		{ chunk = "Chunk_MC_1_z-1", category = "Props", from = "Treasure", to = "PRP_Treasure_01" },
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
		or string.find(lowered, "turn")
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
		or string.find(lowered, "office")
		or string.find(lowered, "school")
		or string.find(lowered, "gym")
		or string.find(lowered, "dealership")
		or string.find(lowered, "restaurant")
		or string.find(lowered, "restrant")
		or string.find(lowered, "centertown")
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
		error("Could not find workspace/CityAssets/MidClassDistrict")
	end

	print("[AUDIT-V2] running MidClassDistrict audit")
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
	print("MidClassDistrict Post-Apply Audit v2")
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
		warn("No chunk folders found for prefix " .. CONFIG.CHUNK_PREFIX .. ". Run MidClassDistrictChunker with DRY_RUN = false first, or verify CHUNK_PREFIX matches your chunk folder names.")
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
