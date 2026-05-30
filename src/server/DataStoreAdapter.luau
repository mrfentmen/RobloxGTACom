local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DataStoreAdapter = {}

local STUDIO_LIVE_ATTR = "UseLiveDataStoresInStudio"
local studioBuckets = {}
local studioNoticePrinted = false

local function shouldUseStudioMockStores()
	return RunService:IsStudio() and Workspace:GetAttribute(STUDIO_LIVE_ATTR) ~= true
end

local function deepCopy(value, seen)
	if typeof(value) ~= "table" then
		return value
	end

	seen = seen or {}
	if seen[value] then
		return seen[value]
	end

	local copy = {}
	seen[value] = copy
	for key, entry in pairs(value) do
		copy[deepCopy(key, seen)] = deepCopy(entry, seen)
	end
	return copy
end

local function getBucket(name, scope)
	local bucketKey = scope and string.format("%s::%s", name, scope) or name
	local bucket = studioBuckets[bucketKey]
	if not bucket then
		bucket = {}
		studioBuckets[bucketKey] = bucket
	end
	return bucket
end

local function printStudioNoticeOnce()
	if studioNoticePrinted then
		return
	end
	studioNoticePrinted = true
	print(string.format(
		"[DataStoreAdapter] Using in-memory DataStore mock in Studio. Set Workspace.%s=true to use live DataStores.",
		STUDIO_LIVE_ATTR
	))
end

local function createStudioMockStore(name, scope)
	local bucket = getBucket(name, scope)

	return {
		GetAsync = function(_, key)
			return deepCopy(bucket[key])
		end,
		SetAsync = function(_, key, value)
			bucket[key] = deepCopy(value)
			return nil
		end,
		UpdateAsync = function(_, key, transform)
			local oldValue = deepCopy(bucket[key])
			local newValue = transform(oldValue)
			if newValue ~= nil then
				bucket[key] = deepCopy(newValue)
			end
			return deepCopy(bucket[key])
		end,
		RemoveAsync = function(_, key)
			local oldValue = deepCopy(bucket[key])
			bucket[key] = nil
			return oldValue
		end,
	}
end

function DataStoreAdapter.GetDataStore(name, scope)
	if shouldUseStudioMockStores() then
		printStudioNoticeOnce()
		return createStudioMockStore(name, scope)
	end
	return DataStoreService:GetDataStore(name, scope)
end

return DataStoreAdapter