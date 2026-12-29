local objectCache = require("object_cache")

local M = {}

---@param arr TArray<any>?
---@return boolean
local function clearArray(arr)
	if not arr or arr:GetArrayNum() == 0 then
		return false
	end
	arr:Empty()
	return true
end

---@param dt UDataTable?
---@param label string
---@param log ToyBoxLog
---@param clearRow fun(rowData: any): boolean
---@return integer?
local function clearTable(dt, label, log, clearRow)
	if not dt or not dt:IsValid() then
		return nil
	end
	local cleared = 0
	local total = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData any
		dt:ForEachRow(function(_, rowData)
			if clearRow(rowData) then
				cleared = cleared + 1
			end
			total = total + 1
		end)
	end)
	if not ok then
		log(string.format("Warning: failed to clear materials in %s DataTable:", label), err)
		return nil
	end
	log(string.format("Cleared material requirements in %s DataTable (%d/%d rows).", label, cleared, total))
	return total
end

---@param log ToyBoxLog
---@return integer?
local function clearFusionMaterials(log)
	local modResMgr = objectCache.get("ModificationResManager") --[[@as UModificationResManager?]]
	if not modResMgr then
		return nil
	end
	---@param rowData FFusionSetting
	return clearTable(modResMgr.FusionDataTable, "Fusions", log, function(rowData)
		return clearArray(rowData.Requirements)
	end)
end

---@param log ToyBoxLog
---@return integer?
local function clearAlchemyMaterials(log)
	local wms = objectCache.get("JHWorkmanShipSystem") --[[@as UJHWorkmanShipSystem?]]
	if not wms then
		return nil
	end
	local mgr = wms.AlchemyManager
	if not mgr or not mgr:IsValid() then
		return nil
	end
	---@param rowData FAlchemySetting
	return clearTable(mgr.LocalDataTable, "Alchemy", log, function(rowData)
		local ok1 = clearArray(rowData.Material)
		local ok2 = clearArray(rowData.MaterialConsumption)
		return ok1 or ok2
	end)
end

---@param log ToyBoxLog
---@return integer?
local function clearCookingMaterials(log)
	local wms = objectCache.get("JHWorkmanShipSystem") --[[@as UJHWorkmanShipSystem?]]
	if not wms then
		return nil
	end
	local mgr = wms.CookingManager
	if not mgr or not mgr:IsValid() then
		return nil
	end
	---@param rowData FCookingRecipeSetting
	return clearTable(mgr.LocalDataTable, "Cooking", log, function(rowData)
		local ok1 = clearArray(rowData.Material)
		local ok2 = clearArray(rowData.MaterialType)
		local ok3 = clearArray(rowData.MaterialConsumption)
		return ok1 or ok2 or ok3
	end)
end

---@param log ToyBoxLog
function M.enable(log)
	local fusionCleared = false
	local alchemyCleared = false
	local cookingCleared = false

	-- Matches MatFreeCrafting_p.pak by emptying material/requirement arrays in Alchemy, Cooking,
	-- and Fusions without shipping stale DataTable overrides.
	---@return boolean?
	local function onNewModificationResManager()
		if not fusionCleared and clearFusionMaterials(log) ~= nil then
			fusionCleared = true
		end
		if fusionCleared then
			return true
		end
	end

	---@return boolean?
	local function onNewJHWorkmanShipSystem()
		if not alchemyCleared and clearAlchemyMaterials(log) ~= nil then
			alchemyCleared = true
		end
		if not cookingCleared and clearCookingMaterials(log) ~= nil then
			cookingCleared = true
		end
		if alchemyCleared and cookingCleared then
			return true
		end
	end

	if not onNewModificationResManager() then
		NotifyOnNewObject("/Script/JH.ModificationResManager", onNewModificationResManager)
	end
	if not onNewJHWorkmanShipSystem() then
		NotifyOnNewObject("/Script/JH.JHWorkmanShipSystem", onNewJHWorkmanShipSystem)
	end

	log("Initialized no craft materials tweak.")
end

return M
