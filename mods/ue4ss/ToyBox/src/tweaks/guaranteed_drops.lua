local M = {}

---@param log ToyBoxLog
---@return integer? updatedRows, integer? updatedEntries
local function maximizeNPCDropRates(log)
	local npcResMgr = FindFirstOf("NPCResManager") --[[@as UNPCResManager]]
	if not npcResMgr or not npcResMgr:IsValid() then
		return
	end
	local dt = npcResMgr.NPCTable
	if not dt or not dt:IsValid() then
		return
	end
	local rows = 0
	local entries = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FNPCSetting
		dt:ForEachRow(function(_, rowData)
			rows = rows + 1
			rowData.DropItems:ForEach(function(_, entryParam)
				local entry = entryParam:get() --[[@as FTableTwoParamentSettingDefine]]
				if entry and entry.Value < 100.0 then
					entry.Value = 100.0
					entries = entries + 1
				end
			end)
		end)
	end)
	if not ok then
		log("Warning: failed to update NPCResManager.NPCTable DropItems:", err)
		return
	end
	return rows, entries
end

---@param log ToyBoxLog
function M.enable(log)
	local updated = false

	-- Positive effect of Fated Spoils (ExtraDifficultyBuff ID 6, ActingBuffId 105017) without
	-- applying the enemy +5% ATK/DEF death buff (GE_Event_PostDie_AttributeUp).
	-- Native drop check at 0x140fa59a0 checks min(100, int(rand)) <= int(entry.Value), so 100.0
	-- guarantees every DropItems entry drops (matching 0x141256a30). DropPools is unchanged.
	---@return boolean?
	local function onNewNPCResManager()
		if updated then
			return true
		end

		local rows, entries = maximizeNPCDropRates(log)
		if rows == nil then
			return
		end

		updated = true
		log(string.format("Applied guaranteed drop rates (%d NPC rows, %d entries raised to 100%%).", rows, entries))

		return true
	end

	if not onNewNPCResManager() then
		NotifyOnNewObject("/Script/JH.NPCResManager", onNewNPCResManager)
	end

	log("Initialized guaranteed drops tweak.")
end

return M
