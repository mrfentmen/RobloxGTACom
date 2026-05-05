--[[
	MAP OPTIMIZER (Server)

	Runs once at server startup to apply performance settings to all static
	map geometry.

	What it does:
	  - Disables CastShadow on every BasePart  (biggest GPU win on large maps)
	  - Sets RenderFidelity to Automatic on MeshParts (engine picks best LOD)
	  - Sets CollisionFidelity to Hull on complex MeshParts (cheaper physics)
	  - Yields every 100 parts so startup doesn't freeze other services

	This runs server-side so clients always get the optimized version —
	no extra client load required.
]]

local MAP_ROOT_CANDIDATES = {
	"MapFolder",
	"Map",
	"World",
	"City",
	"MapRoot",
}
local YIELD_EVERY = 100 -- parts processed before yielding

local function countBaseParts(root: Instance): number
	local count = 0
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("BasePart") then
			count += 1
		end
	end
	return count
end

local function resolveRoots(): ({Instance}, string)
	local roots = {}
	for _, name in ipairs(MAP_ROOT_CANDIDATES) do
		local candidate = workspace:FindFirstChild(name)
		if candidate and countBaseParts(candidate) > 0 then
			table.insert(roots, candidate)
		end
	end
	if #roots > 0 then
		return roots, "named map roots"
	end
	return { workspace }, "workspace fallback"
end

local function shouldOptimizePart(part: BasePart): boolean
	if not part.Anchored then
		return false
	end
	if part:FindFirstAncestorWhichIsA("Tool") then
		return false
	end
	local modelAncestor = part:FindFirstAncestorWhichIsA("Model")
	if modelAncestor then
		if modelAncestor:FindFirstChildOfClass("Humanoid") then
			return false
		end
		if modelAncestor:FindFirstChildOfClass("VehicleSeat") then
			return false
		end
	end
	return true
end

local function Init()
	local roots, sourceLabel = resolveRoots()

	local processed = 0
	local skipped = 0
	local shadowsOff = 0
	local fidelitySet = 0

	for _, root in ipairs(roots) do
		for _, part in ipairs(root:GetDescendants()) do
			if part:IsA("BasePart") then
				if not shouldOptimizePart(part) then
					skipped += 1
					continue
				end

				if part.CastShadow then
					part.CastShadow = false
					shadowsOff += 1
				end

				if part:IsA("MeshPart") then
					-- Some Studio capability modes block these writes; skip safely.
					local ok = pcall(function()
						part.RenderFidelity = Enum.RenderFidelity.Automatic
						part.CollisionFidelity = Enum.CollisionFidelity.Hull
					end)
					if ok then
						fidelitySet += 1
					end
				end

				processed += 1
				if processed % YIELD_EVERY == 0 then
					task.wait()
				end
			end
		end
	end

	print(string.format(
		"[MapOptimizer] Done (%s) — %d parts optimized, %d skipped: %d shadows off, %d fidelity set",
		sourceLabel, processed, skipped, shadowsOff, fidelitySet
	))
end

return { Init = Init }
