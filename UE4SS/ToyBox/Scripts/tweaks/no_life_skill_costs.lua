local M = {}

---@param log ToyBoxLog
---@return integer?
local function minimizeRecycleTable(log)
	local modResMgr = FindFirstOf("ModificationResManager") --[[@as UModificationResManager]]
	if not modResMgr or not modResMgr:IsValid() then
		return
	end
	local dt = modResMgr.RecycleDataTable
	if not dt or not dt:IsValid() then
		return
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FRecycleSetting
		dt:ForEachRow(function(_, rowData)
			-- Set to 0 (AddMoney(0) still queues a micro-popup with MsgNum == 0 that shows the
			-- widget's "Coin Text Block" placeholder; accepted to keep the tweak simple).
			if rowData.Money > 0 then
				rowData.Money = 0
			end
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to update RecycleDataTable:", err)
		return
	end
	log(string.format("Applied life skill costs in Recycle DataTable for %d rows.", count))
	return count
end

---@param log ToyBoxLog
---@return integer?
local function minimizeFusionTable(log)
	local modResMgr = FindFirstOf("ModificationResManager") --[[@as UModificationResManager]]
	if not modResMgr or not modResMgr:IsValid() then
		return
	end
	local dt = modResMgr.FusionDataTable
	if not dt or not dt:IsValid() then
		return
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FFusionSetting
		dt:ForEachRow(function(_, rowData)
			-- Keep at 1 instead of 0: native max-craft calculation at 0x14113ee43 runs `idiv ecx`
			-- on FFusionSetting.Money when ActingBuffId 105013 is not active, which crashes on 0.
			if rowData.Money > 1 then
				rowData.Money = 1
			end
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to update FusionDataTable:", err)
		return
	end
	log(string.format("Applied life skill costs in Fusion DataTable for %d rows.", count))
	return count
end

---@param log ToyBoxLog
---@return integer?
local function minimizeAlchemyTable(log)
	local wms = FindFirstOf("JHWorkmanShipSystem") --[[@as UJHWorkmanShipSystem]]
	if not wms or not wms:IsValid() then
		return
	end
	local mgr = wms.AlchemyManager
	if not mgr or not mgr:IsValid() then
		return
	end
	local dt = mgr.LocalDataTable
	if not dt or not dt:IsValid() then
		return
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FAlchemySetting
		dt:ForEachRow(function(_, rowData)
			-- Keep at 1 instead of 0: native max-craft calculation at 0x14113e941 runs `idiv ecx`
			-- on FAlchemySetting.MoneyConsumption when ActingBuffId 105013 is not active.
			if rowData.MoneyConsumption > 1 then
				rowData.MoneyConsumption = 1
			end
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to update Alchemy DataTable:", err)
		return
	end
	log(string.format("Applied life skill costs in Alchemy DataTable for %d rows.", count))
	return count
end

---@param log ToyBoxLog
---@return integer?
local function minimizeCookingTable(log)
	local wms = FindFirstOf("JHWorkmanShipSystem") --[[@as UJHWorkmanShipSystem]]
	if not wms or not wms:IsValid() then
		return
	end
	local mgr = wms.CookingManager
	if not mgr or not mgr:IsValid() then
		return
	end
	local dt = mgr.LocalDataTable
	if not dt or not dt:IsValid() then
		return
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FCookingRecipeSetting
		dt:ForEachRow(function(_, rowData)
			-- Keep at 1 instead of 0: native max-craft calculation at 0x14113ed09 runs `idiv ecx`
			-- on FCookingRecipeSetting.MoneyConsumption when ActingBuffId 105013 is not active.
			if rowData.MoneyConsumption > 1 then
				rowData.MoneyConsumption = 1
			end
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to update Cooking DataTable:", err)
		return
	end
	log(string.format("Applied life skill costs in Cooking DataTable for %d rows.", count))
	return count
end

-- Note on revisiting true 0-coin Disassemble (suppressing the "Coin Text Block" popup):
--   AddMoney (0x1412203a0) calls ShowMoneyMsg (0x141267c30) even when delta == 0, appending a
--   FJHNeoUIMicroPopupMsgItem (MsgNum = 0) to UJHNeoUIMicroPopupMsgVM.MsgQueue (0x1b0).
--   BPVE_MicroPopupMsg's EVT_StartShow skips formatting TXT_Num when MsgNum == 0 but still plays
--   MoveAnim and shows the default "Text Block" placeholder.
--   - Avoid SetRenderOpacity(0.0) in EVT_StartShow: leaves blank gaps/delays in notification bursts.
--   - To prune MsgNum == 0 from MsgQueue (rebuild FText via FText(item.MsgContent:ToString()) and
--     keep MsgIconTexture before queue:Empty()): either PreHook JHNeoUIMicroPopupMsgVM:UpdateTick
--     (verified working, runs every frame) or PostHook ConfirmDecompo, HandleDecompoBtn, and alert
--     confirm handlers (quality 5/6 items open an alert whose lambda 0x141045c40 calls DoDecompo
--     0x14104d8c0 directly in C++).

---@param log ToyBoxLog
function M.enable(log)
	local recycleUpdated = false
	local fusionUpdated = false
	local alchemyUpdated = false
	local cookingUpdated = false

	-- Positive effect of Boundless Abundance (ExtraDifficultyBuff ID 8, ActingBuffId 105013)
	-- without applying the enemy death AoE true-damage buff (GE_Event_PostDie_RangeInjury), plus
	-- Disassemble UI coin cost minimized (vanilla quirk does not affect Recycles).
	---@return boolean?
	local function onNewModificationResManager()
		if not recycleUpdated and minimizeRecycleTable(log) ~= nil then
			recycleUpdated = true
		end
		if not fusionUpdated and minimizeFusionTable(log) ~= nil then
			fusionUpdated = true
		end
		if recycleUpdated and fusionUpdated then
			return true
		end
	end

	---@return boolean?
	local function onNewJHWorkmanShipSystem()
		if not alchemyUpdated and minimizeAlchemyTable(log) ~= nil then
			alchemyUpdated = true
		end
		if not cookingUpdated and minimizeCookingTable(log) ~= nil then
			cookingUpdated = true
		end
		if alchemyUpdated and cookingUpdated then
			return true
		end
	end

	if not onNewModificationResManager() then
		NotifyOnNewObject("/Script/JH.ModificationResManager", onNewModificationResManager)
	end
	if not onNewJHWorkmanShipSystem() then
		NotifyOnNewObject("/Script/JH.JHWorkmanShipSystem", onNewJHWorkmanShipSystem)
	end

	log("Initialized no life skill costs tweak.")
end

return M
