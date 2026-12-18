local Config = require("config")

-- DataTable asset paths
local Tables = {
	Gathers = "/Game/JH/Tables/Gathers.Gathers",
	Fishing = "/Game/JH/Tables/Fishing.Fishing",
}

---@param message string
local function log(message)
	print("[HarvestMastery] " .. tostring(message) .. "\n")
end

---@param value number
local function clampFactor(value)
	return math.max(1.0, tonumber(value) or 1.0)
end

local GatherFactor = clampFactor(Config.GatherFactor)
local FishingFactor = clampFactor(Config.FishingFactor)

local function modifyGatherTable(dataTable)
	if not dataTable:IsValid() then
		return false
	end

	local modifiedCount = 0

	dataTable:ForEachRow(function(rowName, row)
		if not Config.GatherTypes[row.GatherType] then
			return
		end

		for i = 1, #row.Actions do
			local action = row.Actions[i].Action
			if action then
				action.Num = action.Num * GatherFactor
				modifiedCount = modifiedCount + 1
			end
		end
	end)

	log("Gathers: modified " .. modifiedCount .. " rows.")
	return true
end

local function modifyFishingTable(dataTable)
	if not dataTable:IsValid() then
		return false
	end

	local modifiedCount = 0

	dataTable:ForEachRow(function(rowName, row)
		row.Exp = row.Exp * FishingFactor
		modifiedCount = modifiedCount + 1
	end)

	log("Fishing: modified " .. modifiedCount .. " rows.")
	return true
end

local function getDataTable(path)
	local ok, asset = pcall(function()
		return LoadAsset(path)
	end)

	if ok and asset and asset:IsValid() then
		return asset
	end

	return nil
end

local function applyChanges()
	local gathers = getDataTable(Tables.Gathers)
	local fishing = getDataTable(Tables.Fishing)

	if not gathers or not fishing then
		log("DataTables not available yet.")
		return false
	end

	log("Found DataTables.")

	-- TODO: Persist the original values in a serialized file temporarily to make the script idempotent across
	-- hot-reloads.
	local ok, err = pcall(function()
		modifyGatherTable(gathers)
		modifyFishingTable(fishing)
	end)

	if not ok then
		log("Modification error: " .. tostring(err))
		return false
	end

	log("DataTable modifications completed.")
	return true
end

local function start()
	log("Initializing...")
	log("Gather factor: " .. GatherFactor)
	log("Fishing factor: " .. FishingFactor)

	-- NOTE: LoadAsset must execute on the game thread.
	ExecuteInGameThread(function()
		if not applyChanges() then
			log("Could not apply changes. Check asset paths.")
		end
	end)
end

start()
