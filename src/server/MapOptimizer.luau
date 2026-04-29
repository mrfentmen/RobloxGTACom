--[[
	MAP OPTIMIZER (Server)

	Runs once at server startup to apply performance settings to all static
	map geometry in workspace.MapFolder.

	What it does:
	  - Disables CastShadow on every BasePart  (biggest GPU win on large maps)
	  - Sets RenderFidelity to Automatic on MeshParts (engine picks best LOD)
	  - Sets CollisionFidelity to Hull on complex MeshParts (cheaper physics)
	  - Yields every 100 parts so startup doesn't freeze other services

	This runs server-side so clients always get the optimized version —
	no extra client load required.
]]

local MAP_FOLDER_NAME   = "MapFolder"
local YIELD_EVERY       = 100  -- parts processed before yielding

local function Init()
	local mapFolder = workspace:FindFirstChild(MAP_FOLDER_NAME)
	if not mapFolder then
		warn("[MapOptimizer] workspace." .. MAP_FOLDER_NAME .. " not found — skipping")
		return
	end

	local processed = 0
	local shadowsOff = 0
	local fidelitySet = 0

	for _, part in ipairs(mapFolder:GetDescendants()) do
		if part:IsA("BasePart") then
			if part.CastShadow then
				part.CastShadow = false
				shadowsOff += 1
			end

			if part:IsA("MeshPart") then
				-- Some Studio capability modes block these writes; skip safely.
				local ok = pcall(function()
					part.RenderFidelity    = Enum.RenderFidelity.Automatic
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

	print(string.format(
		"[MapOptimizer] Done — %d parts: %d shadows off, %d fidelity set",
		processed, shadowsOff, fidelitySet
	))
end

return { Init = Init }
