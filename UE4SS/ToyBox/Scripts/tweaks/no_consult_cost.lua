local M = {}

---@param log ToyBoxLog
---@return integer? rows, integer? updated
local function zeroConsultSExpCost(log)
	local skillMgr = FindFirstOf("SkillResManager") --[[@as USkillResManager]]
	if not skillMgr or not skillMgr:IsValid() then
		return
	end
	local dt = skillMgr.SkillSettingTable
	if not dt or not dt:IsValid() then
		return
	end
	local rows = 0
	local updated = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FSkillSetting
		dt:ForEachRow(function(_, rowData)
			rows = rows + 1
			if rowData.ConsultSExpCost > 0.0 then
				rowData.ConsultSExpCost = 0.0
				updated = updated + 1
			end
		end)
	end)
	if not ok then
		log("Warning: failed to zero SkillSettingTable.ConsultSExpCost:", err)
		return
	end
	return rows, updated
end

---@param log ToyBoxLog
function M.enable(log)
	local applied = false

	-- Positive effect of Effortless Mastery (ExtraDifficultyBuff ID 2, ActingBuffId 105026) without
	-- applying the boss buff. All three native sites (check 0x140fe6dea, deduct 0x140fe7fb1, UI
	-- display 0x141068f69) read FSkillSetting.ConsultSExpCost via 0x141255730.
	---@return boolean?
	local function onNewSkillResManager()
		if applied then
			return true
		end

		local rows, updated = zeroConsultSExpCost(log)
		if rows == nil then
			return
		end

		applied = true
		log(string.format("Applied zero consult martial point costs (%d skill rows, %d zeroed).", rows, updated))

		return true
	end

	if not onNewSkillResManager() then
		NotifyOnNewObject("/Script/JH.SkillResManager", onNewSkillResManager)
	end

	log("Initialized no consult cost tweak.")
end

return M
