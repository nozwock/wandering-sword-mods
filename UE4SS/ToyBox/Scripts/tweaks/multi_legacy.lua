local M = {}

-- EJHNeoUINGP_GroupType::Inheritance
local INHERITANCE_GROUP_TYPE = 7
-- Number of legacy entries ("iht0" .. "iht7") in the departure VM model.
local INHERITANCE_CELL_COUNT = 8
-- EItemRandPoolType::Fusion (matches native ApplyDepartureResult).
local ITEM_RAND_POOL_FUSION = 2

---@param classPath string
---@param propName string
---@param offset integer
---@return boolean, string?
local function registerCustomIntProp(classPath, propName, offset)
	local ok, err = pcall(function()
		RegisterCustomProperty({
			["Name"] = propName,
			["Type"] = PropertyTypes.IntProperty,
			["BelongsToClass"] = classPath,
			["OffsetInternal"] = offset,
		})
	end)
	return ok, err
end

---@param funcPath string
---@param preFn fun(...: RemoteUnrealParam): any
---@param postFn (fun(...: RemoteUnrealParam): any)?
---@param log ToyBoxLog
---@return boolean
local function safeRegisterHook(funcPath, preFn, postFn, log)
	local ok, err = pcall(function()
		if postFn then
			-- ue4ss/Mods/shared/Types.lua omits RegisterHook's optional 3rd post-hook parameter.
			---@diagnostic disable-next-line: redundant-parameter
			RegisterHook(funcPath, preFn, postFn)
		else
			RegisterHook(funcPath, preFn)
		end
	end)
	if not ok then
		log("Warning: failed to register hook for", funcPath, "-", err)
	end
	return ok
end

---@param selectedIds table<int32, boolean>
---@return int32
local function getFirstSelectedId(selectedIds)
	for id, selected in pairs(selectedIds) do
		if selected then
			return id
		end
	end
	return -1
end

---@param vm UJHNeoUINGP_DepartureVM?
---@param selectedIds table<int32, boolean>
---@param log ToyBoxLog
local function syncInheritanceCells(vm, selectedIds, log)
	if not vm or not vm:IsValid() then
		return
	end
	local ok, err = pcall(function()
		local rootData = vm.RootData
		if not rootData or not rootData:IsValid() then
			return
		end
		for i = 0, INHERITANCE_CELL_COUNT - 1 do
			local key = "iht" .. i --[[@as FString]]
			local cell = rootData:NewObjectByKey(key) --[[@as UAnyTypeStaticPointer?]]
			if cell and cell:IsValid() then
				local id = cell:GetValueSafe_Int32("item_id" --[[@as FString]]) --[[@as int32]]
				cell:SetValueSafe_Bool("is_selected" --[[@as FString]], selectedIds[id] == true)
			end
		end
		vm:CommitDataModification()
	end)
	if not ok then
		log("Warning: failed to sync inheritance selection cells:", err)
	end
end

---@param legacyId int32
---@return FInheritInfoSetting?
local function getInheritRow(legacyId)
	local inheritMgr = FindFirstOf("InheritResManager") --[[@as UInheritResManager]]
	if not inheritMgr or not inheritMgr:IsValid() then
		return nil
	end
	local dt = inheritMgr.InheritResourceTable
	if not dt or not dt:IsValid() then
		return nil
	end
	local ok, row = pcall(function()
		---@type FInheritInfoSetting?
		return dt:FindRow(tostring(legacyId))
	end)
	if ok then
		return row
	end
	return nil
end

---@param legacyId int32
---@param log ToyBoxLog
local function grantLegacyRewards(legacyId, log)
	local row = getInheritRow(legacyId)
	if not row then
		log("Warning: could not find Inherit row for legacy ID", legacyId)
		return
	end

	local itemMgr = FindFirstOf("ItemManager") --[[@as UItemManager]]
	if itemMgr and itemMgr:IsValid() then
		local ok, err = pcall(function()
			row.ItemList:ForEach(function(_, entryParam)
				---@type FTableTwoParamentSettingDefine
				local entry = entryParam:get()
				local count = math.max(1, math.floor(entry.Value))
				itemMgr:AddItem(entry.ID, count, ITEM_RAND_POOL_FUSION, false)
			end)
		end)
		if not ok then
			log("Warning: failed to grant items for legacy ID", legacyId, "-", err)
		end
	else
		log("Warning: ItemManager unavailable when granting legacy ID", legacyId)
	end

	local skillFuncLib = StaticFindObject("/Script/JH.Default__SkillFuncLib") --[[@as USkillFuncLib]]
	if skillFuncLib and skillFuncLib:IsValid() then
		local ok, err = pcall(function()
			row.SkillList:ForEach(function(_, entryParam)
				---@type FTableTwoParamentSettingDefine
				local entry = entryParam:get()
				skillFuncLib:AddSkillToTeam(0, entry.ID, 1, false)
			end)
		end)
		if not ok then
			log("Warning: failed to grant skills for legacy ID", legacyId, "-", err)
		end
	else
		log("Warning: SkillFuncLib unavailable when granting legacy ID", legacyId)
	end
end

---@param selectedIds table<int32, boolean>
---@param excludeId int32
---@return int32[]
local function getSelectedIdsList(selectedIds, excludeId)
	local ids = {}
	for id, selected in pairs(selectedIds) do
		if selected and id ~= excludeId then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

---@param log ToyBoxLog
function M.enable(log)
	-- Expose unreflected C++ fields as custom properties for Lua access:
	-- - UDomainUtil_NGP::IData.SelectedInheritId (0x68)
	-- - UDomainUtil_NGP::IData.RemainingPoints (0x88, shared with no_inherit_costs)
	-- - UJHNeoUINGP_DepartureView active group index (0x3b0)
	local hasSelectedProp, errSelected =
		registerCustomIntProp("/Script/JH.DomainUtil_NGP", "ToyBox_SelectedInheritId", 0x68)
	if not hasSelectedProp then
		log("Warning: failed to register ToyBox_SelectedInheritId property:", errSelected)
		return
	end

	registerCustomIntProp("/Script/JH.DomainUtil_NGP", "ToyBox_RemainingPoints", 0x88)

	local hasGroupProp, errGroup =
		registerCustomIntProp("/Script/JH.JHNeoUINGP_DepartureView", "ToyBox_CurrentGroup", 0x3b0)
	if not hasGroupProp then
		log("Warning: failed to register ToyBox_CurrentGroup property:", errGroup)
	end

	---@type table<int32, boolean>
	local selectedLegacyIds = {}
	---@type { itemId: int32, wasSelected: boolean, prevNativeId: int32 }?
	local clickState = nil
	local revertLegacy = false
	---@type int32[]?
	local pendingDepartureIds = nil

	safeRegisterHook("/Script/JH.DomainUtil_NGP:OpenNGPModule", function()
		selectedLegacyIds = {}
		clickState = nil
		pendingDepartureIds = nil
	end, nil, log)

	---@type ToyBox_DomainUtil_NGP?
	local cachedNgpUtil = nil
	---@type ToyBox_DepartureView?
	local cachedView = nil

	---@return ToyBox_DomainUtil_NGP?
	local function getNgpUtil()
		if cachedNgpUtil and cachedNgpUtil:IsValid() then
			return cachedNgpUtil
		end
		local obj = FindFirstOf("DomainUtil_NGP") --[[@as ToyBox_DomainUtil_NGP]]
		if obj and obj:IsValid() then
			cachedNgpUtil = obj
			return obj
		end
		cachedNgpUtil = nil
		return nil
	end

	---@return ToyBox_DepartureView?
	local function getDepartureView()
		if cachedView and cachedView:IsValid() then
			return cachedView
		end
		local obj = FindFirstOf("JHNeoUINGP_DepartureView") --[[@as ToyBox_DepartureView]]
		if obj and obj:IsValid() then
			cachedView = obj
			return obj
		end
		cachedView = nil
		return nil
	end

	-- Turn the Legacy radio selection into independent toggles.
	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureVM:HandleInheritanceItemClick", function(_, cellDataParam)
		clickState = nil

		local ngpUtil = getNgpUtil()
		---@type UAnyTypeStaticPointer?
		local cellData = cellDataParam and cellDataParam:get()
		if not ngpUtil or not cellData or not cellData:IsValid() then
			return
		end

		local ok, itemId, isLocked = pcall(function()
			local id = cellData:GetValueSafe_Int32("item_id" --[[@as FString]]) --[[@as int32]]
			local locked = cellData:GetValueSafe_Bool("is_locked" --[[@as FString]]) --[[@as boolean]]
			return id, locked
		end)
		if not ok or isLocked then
			return
		end

		local wasSelected = selectedLegacyIds[itemId] == true
		local prevNativeId = ngpUtil.ToyBox_SelectedInheritId

		clickState = {
			itemId = itemId,
			wasSelected = wasSelected,
			prevNativeId = prevNativeId,
		}

		pcall(function()
			if wasSelected then
				-- Force native unselect branch for this exact legacy so its cost refunds cleanly.
				cellData:SetValueSafe_Bool("is_selected" --[[@as FString]], true)
				ngpUtil.ToyBox_SelectedInheritId = itemId
			else
				-- Force native select branch with no previous legacy so it doesn't refund others.
				cellData:SetValueSafe_Bool("is_selected" --[[@as FString]], false)
				ngpUtil.ToyBox_SelectedInheritId = -1
			end
		end)
	end, function(context)
		if not clickState then
			return
		end
		local state = clickState
		clickState = nil

		local ngpUtil = getNgpUtil()
		if ngpUtil then
			local afterNativeId = ngpUtil.ToyBox_SelectedInheritId

			if state.wasSelected then
				if afterNativeId == -1 then
					selectedLegacyIds[state.itemId] = nil
				end
			else
				-- Only add if native selection succeeded (passed DLC / lock / point checks).
				if afterNativeId == state.itemId then
					selectedLegacyIds[state.itemId] = true
				end
			end

			if selectedLegacyIds[state.itemId] then
				ngpUtil.ToyBox_SelectedInheritId = state.itemId
			elseif state.prevNativeId > 0 and selectedLegacyIds[state.prevNativeId] then
				ngpUtil.ToyBox_SelectedInheritId = state.prevNativeId
			else
				ngpUtil.ToyBox_SelectedInheritId = getFirstSelectedId(selectedLegacyIds)
			end
		end

		---@type UJHNeoUINGP_DepartureVM?
		local vm = context and context:get()
		syncInheritanceCells(vm, selectedLegacyIds, log)
	end, log)

	-- Clear all selected legacies when reverting the Legacy tab (and refund extra costs if non-zero).
	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureVM:RevertCurrentGroup", function()
		revertLegacy = false
		if not hasGroupProp then
			return
		end

		local view = getDepartureView()
		if not view then
			return
		end
		local ok, groupType = pcall(function()
			return view.ToyBox_CurrentGroup
		end)
		if not ok or groupType ~= INHERITANCE_GROUP_TYPE then
			return
		end

		revertLegacy = true
		local ngpUtil = getNgpUtil()
		if not ngpUtil then
			return
		end

		local nativeId = ngpUtil.ToyBox_SelectedInheritId
		local extraRefund = 0
		for id, selected in pairs(selectedLegacyIds) do
			if selected and id ~= nativeId then
				local row = getInheritRow(id)
				if row then
					extraRefund = extraRefund + row.NeedPoint
				end
			end
		end
		if extraRefund > 0 then
			pcall(function()
				ngpUtil.ToyBox_RemainingPoints = ngpUtil.ToyBox_RemainingPoints + extraRefund
			end)
		end
	end, function(context)
		---@type UJHNeoUINGP_DepartureVM?
		local vm = context and context:get()
		if revertLegacy then
			revertLegacy = false
			selectedLegacyIds = {}
			syncInheritanceCells(vm, selectedLegacyIds, log)
		elseif next(selectedLegacyIds) ~= nil then
			-- Reverting another tab calls Refresh(), rebuilding iht0..iht7 from the single
			-- native SelectedInheritId; re-apply our multi-legacy visual state.
			syncInheritanceCells(vm, selectedLegacyIds, log)
		end
	end, log)

	-- These filter actions also call Refresh(), rebuilding iht0..iht7 from SelectedInheritId.
	local filterRefreshHooks = {
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleFilterBtnClick",
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleFilterBtnPlus_Skill",
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleFilterBtnMinus_Skill",
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleFilterBtnPlus_SkillBook",
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleFilterBtnMinus_SkillBook",
	}

	---@param context RemoteUnrealParam<UJHNeoUINGP_DepartureVM>
	local function resyncIfSelected(context)
		if next(selectedLegacyIds) == nil then
			return
		end
		local vm = context and context:get()
		syncInheritanceCells(vm, selectedLegacyIds, log)
	end

	for _, funcPath in ipairs(filterRefreshHooks) do
		safeRegisterHook(funcPath, function() end, resyncIfSelected, log)
	end

	-- Native ApplyDepartureResult only grants the single legacy in Result.SelectedInheritId;
	-- grant items & skills from all remaining selected legacies right after it runs.
	safeRegisterHook("/Script/JH.SaveManager:OnNGPDeparture", function()
		local ngpUtil = getNgpUtil()
		local appliedId = ngpUtil and ngpUtil.ToyBox_SelectedInheritId or -1
		local extras = getSelectedIdsList(selectedLegacyIds, appliedId)
		if #extras > 0 then
			pendingDepartureIds = extras
		else
			pendingDepartureIds = nil
		end
	end, function()
		if not pendingDepartureIds then
			return
		end
		local extras = pendingDepartureIds
		pendingDepartureIds = nil
		selectedLegacyIds = {}

		for _, legacyId in ipairs(extras) do
			log("Granting additional legacy ID", legacyId)
			grantLegacyRewards(legacyId, log)
		end
	end, log)

	log("Registered multi-legacy selection hooks.")
end

return M
