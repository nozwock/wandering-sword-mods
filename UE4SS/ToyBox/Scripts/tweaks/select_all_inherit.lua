local M = {}

local UEHelpers = require("UEHelpers")

-- BtnIndex / group mapping on BPMV_NGP_Departure:
--   0 = Difficulty (visible, no-op when pressed)
--   1 = Property (Attributes)
--   2 = Workmanship (Life Skill Mastery)
--   3 = Item
--   4 = Blueprint
--   5 = Skill (Martial Arts)
--   6 = SkillBook (Manuals)
--   7 = Inheritance (Legacies - only when multiLegacy is enabled)
--   8 = Skin (Cloths / Skins)
local GROUP_DIFFICULTY = 0
local GROUP_PROPERTY = 1
local GROUP_WORKMANSHIP = 2
local GROUP_ITEM = 3
local GROUP_BLUEPRINT = 4
local GROUP_SKILL = 5
local GROUP_SKILLBOOK = 6
local GROUP_INHERITANCE = 7
local GROUP_SKIN = 8

local VISIBILITY_VISIBLE = 0
local VISIBILITY_COLLAPSED = 1
local VISIBILITY_SELF_HIT_TEST_INVISIBLE = 4

local BTN_GAP_PX = 16
local MAX_UPGRADES_PER_ITEM = 50
local MAX_SKILL_SCAN = 2000
local MAX_SKIN_SCAN = 100
local SKILL_FILTER_COUNT = 7
local INHERITANCE_CELL_COUNT = 8

local DEPARTURE_MAIN_BTN_CLASS_PATH =
	"/Game/JH/JHNeoUI/Modules/NGP_Departure/Btn/BTN_NGP_DepartureMain.BTN_NGP_DepartureMain_C"
local DEPARTURE_BTN_CLICK_FUNC =
	"/Game/JH/JHNeoUI/Modules/NGP_Departure/Btn/BTN_NGP_DepartureMain.BTN_NGP_DepartureMain_C:BndEvt__JHCommon_Btn_BTN_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
local DEPARTURE_BTN_GAMEPAD_FUNC =
	"/Game/JH/JHNeoUI/Modules/NGP_Departure/Btn/BTN_NGP_DepartureMain.BTN_NGP_DepartureMain_C:BndEvt__JHCommon_Btn_JHGPCBtn_K2Node_ComponentBoundEvent_2_JHNeoUIGamepadConfirmButtonClicked__DelegateSignature"
local DEPARTURE_VISUAL_SHOW_FUNC =
	"/Game/JH/JHNeoUI/Modules/NGP_Departure/BPMV_NGP_Departure.BPMV_NGP_Departure_C:EVT_VisualShow"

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

---@param group integer
---@param config ToyBoxConfig
---@return boolean
local function isButtonVisibleForGroup(group, config)
	if group == GROUP_INHERITANCE then
		return config.multiLegacy == true
	end
	return group >= GROUP_DIFFICULTY and group <= GROUP_SKIN
end

---@param group integer
---@param config ToyBoxConfig
---@return boolean
local function isButtonAllowedForGroup(group, config)
	if group == GROUP_DIFFICULTY then
		return false
	end
	if group == GROUP_INHERITANCE then
		return config.multiLegacy == true
	end
	return group >= GROUP_PROPERTY and group <= GROUP_SKIN
end

---@param vm ToyBox_DepartureVM
---@param group integer
---@param config ToyBoxConfig
---@return integer
local function selectAllQuantityItems(vm, group, config)
	---@type UJHNeoUINGP_DepartureItem[]?
	local items = FindAllOf("JHNeoUINGP_DepartureItem")
	if not items then
		return 0
	end

	local seenKeys = {}
	local upgrades = 0
	local stopForPoints = false

	for _, item in ipairs(items) do
		if stopForPoints then
			break
		end
		if item and item:IsValid() then
			local data = item.InternalDataObj
			if data and data:IsValid() then
				local okType, itemType, itemKey = pcall(function()
					local t = data:GetValueSafe_Int32("item_type" --[[@as FString]]) --[[@as int32]]
					local k = data:GetValueSafe_String("item_key" --[[@as FString]]) --[[@as FString]]
					return t, k:ToString()
				end)
				if okType and itemType == group and itemKey and not seenKeys[itemKey] then
					seenKeys[itemKey] = true
					for _ = 1, MAX_UPGRADES_PER_ITEM do
						local okState, isMax, prevVal = pcall(function()
							local m = data:GetValueSafe_Bool("is_max" --[[@as FString]]) --[[@as boolean]]
							local v = data:GetValueSafe_Text("item_value" --[[@as FString]]) --[[@as FText]]
							return m, v:ToString()
						end)
						if not okState or isMax then
							break
						end

						vm:HandleItemPlus(data)

						local okAfter, newVal = pcall(function()
							local v = data:GetValueSafe_Text("item_value" --[[@as FString]]) --[[@as FText]]
							return v:ToString()
						end)
						if not okAfter or newVal == prevVal then
							if not config.zeroInheritanceCosts then
								stopForPoints = true
							end
							break
						end
						upgrades = upgrades + 1
					end
				end
			end
		end
	end

	return upgrades
end

---@param vm ToyBox_DepartureVM
---@param group integer
---@param config ToyBoxConfig
---@param seenUuids table<int32, boolean>
---@return integer, boolean
local function selectVisibleSkillsOrBooks(vm, group, config, seenUuids)
	local rootData = vm.RootData
	if not rootData or not rootData:IsValid() then
		return 0, false
	end

	local prefix = (group == GROUP_SKILL) and "skill" or "book"
	local selected = 0
	local stopForPoints = false

	for i = 0, MAX_SKILL_SCAN - 1 do
		local cell = rootData:NewObjectByKey((prefix .. i) --[[@as FString]]) --[[@as UAnyTypeStaticPointer?]]
		if not cell or not cell:IsValid() then
			break
		end
		local okExists, hasUuid = pcall(function()
			return cell:ContainsKey("uuid" --[[@as FString]]) --[[@as boolean]]
		end)
		if not okExists or not hasUuid then
			break
		end

		local okUuid, uuid = pcall(function()
			return cell:GetValueSafe_Int32("uuid" --[[@as FString]]) --[[@as int32]]
		end)
		if okUuid and seenUuids[uuid] then
			goto continue
		end

		local okFlags, isLocked, isSelected, isHidden = pcall(function()
			return cell:GetValueSafe_Bool("is_locked" --[[@as FString]]), --[[@as boolean]]
				cell:GetValueSafe_Bool("is_selected" --[[@as FString]]), --[[@as boolean]]
				cell:GetValueSafe_Bool("is_hidden" --[[@as FString]]) --[[@as boolean]]
		end)

		if okFlags and not isLocked and not isSelected and not isHidden then
			if okUuid then
				seenUuids[uuid] = true
			end

			vm:HandleSkillItemClick(cell)

			local okNow, nowSelected = pcall(function()
				return cell:GetValueSafe_Bool("is_selected" --[[@as FString]]) --[[@as boolean]]
			end)
			if okNow and nowSelected then
				selected = selected + 1
			elseif not config.zeroInheritanceCosts then
				-- Native handler rejected selecting an unlocked, visible, unselected item
				-- and emitted its own insufficient-points popup. Stop immediately.
				stopForPoints = true
				break
			end
		end
		::continue::
	end

	return selected, stopForPoints
end

---@param vm ToyBox_DepartureVM
---@param group integer
---@param config ToyBoxConfig
---@return integer
local function selectAllSkillsOrBooks(vm, group, config)
	local filterProp = (group == GROUP_SKILL) and "ToyBox_SkillFilter" or "ToyBox_SkillBookFilter"
	local function advanceFilter()
		if group == GROUP_SKILL then
			vm:HandleFilterBtnPlus_Skill()
		else
			vm:HandleFilterBtnPlus_SkillBook()
		end
	end

	local origFilter = nil
	local okOrig, valOrig = pcall(function()
		return vm[filterProp]
	end)
	if okOrig and type(valOrig) == "number" and valOrig >= 0 and valOrig < SKILL_FILTER_COUNT then
		origFilter = valOrig
	end

	local curFilter = origFilter
	-- Jump to subcategory 0 first when we know the starting filter so selection runs in UI order.
	if curFilter ~= nil then
		local toStart = (SKILL_FILTER_COUNT - curFilter) % SKILL_FILTER_COUNT
		for _ = 1, toStart do
			advanceFilter()
		end
		curFilter = 0
	end

	local seenUuids = {}
	local totalSelected = 0
	for step = 0, SKILL_FILTER_COUNT - 1 do
		local count, stopForPoints = selectVisibleSkillsOrBooks(vm, group, config, seenUuids)
		totalSelected = totalSelected + count
		if stopForPoints then
			break
		end
		if step < SKILL_FILTER_COUNT - 1 then
			advanceFilter()
			if curFilter ~= nil then
				curFilter = (curFilter + 1) % SKILL_FILTER_COUNT
			end
		end
	end

	-- Restore the user's original subcategory filter.
	if origFilter ~= nil and curFilter ~= nil then
		local toRestore = (origFilter - curFilter) % SKILL_FILTER_COUNT
		for _ = 1, toRestore do
			advanceFilter()
		end
	end

	return totalSelected
end

---@param vm ToyBox_DepartureVM
---@param config ToyBoxConfig
---@return integer
local function selectAllLegacies(vm, config)
	if not config.multiLegacy then
		return 0
	end
	local rootData = vm.RootData
	if not rootData or not rootData:IsValid() then
		return 0
	end

	local selected = 0
	for i = 0, INHERITANCE_CELL_COUNT - 1 do
		local cell = rootData:NewObjectByKey(("iht" .. i) --[[@as FString]]) --[[@as UAnyTypeStaticPointer?]]
		if cell and cell:IsValid() then
			local okFlags, isLocked, isSelected = pcall(function()
				return cell:GetValueSafe_Bool("is_locked" --[[@as FString]]), --[[@as boolean]]
					cell:GetValueSafe_Bool("is_selected" --[[@as FString]]) --[[@as boolean]]
			end)
			if okFlags and not isLocked and not isSelected then
				vm:HandleInheritanceItemClick(cell)
				local okNow, nowSelected = pcall(function()
					return cell:GetValueSafe_Bool("is_selected" --[[@as FString]]) --[[@as boolean]]
				end)
				if okNow and nowSelected then
					selected = selected + 1
				elseif not config.zeroInheritanceCosts then
					break
				end
			end
		end
	end

	return selected
end

---@param vm ToyBox_DepartureVM
---@param config ToyBoxConfig
---@return integer
local function selectAllSkins(vm, config)
	local rootData = vm.RootData
	if not rootData or not rootData:IsValid() then
		return 0
	end

	local selected = 0
	for i = 0, MAX_SKIN_SCAN - 1 do
		local cell = rootData:NewObjectByKey(("skin" .. i) --[[@as FString]]) --[[@as UAnyTypeStaticPointer?]]
		if not cell or not cell:IsValid() then
			break
		end
		local okExists, hasSkinId = pcall(function()
			return cell:ContainsKey("skin_id" --[[@as FString]]) --[[@as boolean]]
		end)
		if not okExists or not hasSkinId then
			break
		end

		local okFlags, isLocked, isVisible, isSelected = pcall(function()
			return cell:GetValueSafe_Bool("is_locked" --[[@as FString]]), --[[@as boolean]]
				cell:GetValueSafe_Bool("is_visible" --[[@as FString]]), --[[@as boolean]]
				cell:GetValueSafe_Bool("is_selected" --[[@as FString]]) --[[@as boolean]]
		end)

		if okFlags and isVisible and not isLocked and not isSelected then
			vm:HandleSkinItemClick(cell)
			local okNow, nowSelected = pcall(function()
				return cell:GetValueSafe_Bool("is_selected" --[[@as FString]]) --[[@as boolean]]
			end)
			if okNow and nowSelected then
				selected = selected + 1
			elseif not config.zeroInheritanceCosts then
				break
			end
		end
	end

	return selected
end

---@param group integer
---@param config ToyBoxConfig
---@param log ToyBoxLog
local function selectAllForGroup(group, config, log)
	local vm = FindFirstOf("JHNeoUINGP_DepartureVM") --[[@as ToyBox_DepartureVM]]
	if not vm or not vm:IsValid() then
		log("Warning: JHNeoUINGP_DepartureVM unavailable for Select All.")
		return
	end

	local count = 0
	if group >= GROUP_PROPERTY and group <= GROUP_BLUEPRINT then
		count = selectAllQuantityItems(vm, group, config)
	elseif group == GROUP_SKILL or group == GROUP_SKILLBOOK then
		count = selectAllSkillsOrBooks(vm, group, config)
	elseif group == GROUP_INHERITANCE then
		count = selectAllLegacies(vm, config)
	elseif group == GROUP_SKIN then
		count = selectAllSkins(vm, config)
	end

	log("Select All applied to group", group, "- actions:", count)
end

---@param btn UBTN_NGP_DepartureMain_C?
---@param group integer
---@param config ToyBoxConfig
---@param log ToyBoxLog
---@return boolean
local function updateSelectAllVisibility(btn, group, config, log)
	if not btn or not btn:IsValid() then
		return false
	end
	local visible = isButtonVisibleForGroup(group, config)
	local targetVis = visible and VISIBILITY_VISIBLE or VISIBILITY_COLLAPSED
	local ok, err = pcall(function()
		btn:SetVisibility(targetVis)
	end)
	if not ok and log then
		log("Warning: SetVisibility failed:", err)
	end
	return visible
end

---@param view ToyBox_DepartureView?
---@return integer
local function getActiveGroup(view)
	if not view or not view:IsValid() then
		return GROUP_DIFFICULTY
	end
	local okSw, swIdx = pcall(function()
		local ct = view.CT_Contents
		if ct and ct:IsValid() then
			return ct:GetActiveWidgetIndex()
		end
		return nil
	end)
	if okSw and type(swIdx) == "number" then
		return swIdx
	end
	local ok, val = pcall(function()
		return view.ToyBox_CurrentGroup
	end)
	if ok and type(val) == "number" then
		return val
	end
	return GROUP_DIFFICULTY
end

---@param log ToyBoxLog
---@param config ToyBoxConfig
function M.enable(log, config)
	-- Expose unreflected C++ fields as custom properties for Lua access.
	registerCustomIntProp("/Script/JH.JHNeoUINGP_DepartureView", "ToyBox_CurrentGroup", 0x3b0)
	registerCustomIntProp("/Script/JH.JHNeoUINGP_DepartureVM", "ToyBox_SkillFilter", 0x180)
	registerCustomIntProp("/Script/JH.JHNeoUINGP_DepartureVM", "ToyBox_SkillBookFilter", 0x184)

	---@type UBTN_NGP_DepartureMain_C?
	local selectAllBtn = nil
	local hookedViewFuncs = false
	local hookedBtnFuncs = false
	local isSelecting = false
	---@type integer?
	local watcherHandle = nil
	---@type integer?
	local lastGroup = nil

	local function stopTabWatcher()
		if watcherHandle ~= nil then
			pcall(function()
				CancelDelayedAction(watcherHandle)
			end)
			watcherHandle = nil
		end
	end

	---@param view ToyBox_DepartureView?
	---@param group integer?
	local function applyGroupVisibility(view, group)
		if not selectAllBtn or not selectAllBtn:IsValid() then
			return
		end
		if group == nil then
			group = getActiveGroup(view)
		end
		if group ~= lastGroup then
			lastGroup = group
			updateSelectAllVisibility(selectAllBtn, group, config, log)
		end
	end

	---@type ToyBox_DepartureView?
	local cachedView = nil

	---@return ToyBox_DepartureView?
	local function getDepartureView()
		if cachedView and cachedView:IsValid() then
			return cachedView
		end
		local view = FindFirstOf("BPMV_NGP_Departure_C") --[[@as ToyBox_DepartureView]]
		if view and view:IsValid() then
			cachedView = view
			return view
		end
		cachedView = nil
		return nil
	end

	local function startTabWatcher()
		if watcherHandle ~= nil and IsValidDelayedActionHandle(watcherHandle) then
			return
		end
		watcherHandle = LoopInGameThreadWithDelay(100, function()
			local view = cachedView
			if not view or not view:IsValid() or not selectAllBtn or not selectAllBtn:IsValid() then
				cachedView = nil
				stopTabWatcher()
				return
			end
			applyGroupVisibility(view, getActiveGroup(view))
		end)
	end

	---@param context RemoteUnrealParam<UBTN_NGP_DepartureMain_C>
	local function onSelectAllClicked(context)
		if isSelecting or not selectAllBtn or not selectAllBtn:IsValid() then
			return
		end
		local clicked = context and context:get()
		if not clicked or not clicked:IsValid() or clicked:GetAddress() ~= selectAllBtn:GetAddress() then
			return
		end

		local view = getDepartureView()
		local group = getActiveGroup(view)
		if not isButtonAllowedForGroup(group, config) then
			return
		end

		isSelecting = true
		local ok, err = pcall(function()
			selectAllForGroup(group, config, log)
		end)
		isSelecting = false
		if not ok then
			log("Warning: Select All failed:", err)
		end
	end

	local function ensureButtonHooks()
		if hookedBtnFuncs then
			return
		end
		local ok1 = safeRegisterHook(DEPARTURE_BTN_CLICK_FUNC, onSelectAllClicked, nil, log)
		local ok2 = safeRegisterHook(DEPARTURE_BTN_GAMEPAD_FUNC, onSelectAllClicked, nil, log)
		if ok1 or ok2 then
			hookedBtnFuncs = true
		end
	end

	local function ensureSelectAllButton()
		local view = getDepartureView()
		if not view then
			return
		end

		if selectAllBtn and selectAllBtn:IsValid() then
			local outerOk, isSameView = pcall(function()
				return selectAllBtn:GetOuter():GetAddress() == view:GetAddress()
			end)
			if outerOk and isSameView then
				applyGroupVisibility(view, getActiveGroup(view))
				startTabWatcher()
				return
			end
			selectAllBtn = nil
			lastGroup = nil
		end

		local btnRevert = view.BTN_Revert
		if not btnRevert or not btnRevert:IsValid() then
			return
		end

		local parentCanvas = btnRevert:GetParent() --[[@as UCanvasPanel?]]
		if not parentCanvas or not parentCanvas:IsValid() then
			return
		end

		local btnClass = StaticFindObject(DEPARTURE_MAIN_BTN_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
		if not btnClass or not btnClass:IsValid() then
			log("Warning: could not find BTN_NGP_DepartureMain_C class.")
			return
		end

		local ok, err = pcall(function()
			local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") --[[@as UWidgetBlueprintLibrary]]
			if not wbl or not wbl:IsValid() then
				error("WidgetBlueprintLibrary CDO not found")
			end
			local pc = view:GetOwningPlayer() --[[@as APlayerController?]]
			if not pc or not pc:IsValid() then
				pc = UEHelpers.GetPlayerController()
			end
			local btn = wbl:Create(view, btnClass, pc) --[[@as UBTN_NGP_DepartureMain_C]]
			if not btn or not btn:IsValid() then
				error("WidgetBlueprintLibrary:Create returned invalid button")
			end

			local label = FText("Select All")
			btn.TXT_Title = label
			btn:UpdateTitle(label)

			local slot = parentCanvas:AddChildToCanvas(btn) --[[@as UCanvasPanelSlot?]]
			local revertSlot = btnRevert.Slot --[[@as UCanvasPanelSlot?]]
			local group = getActiveGroup(view)
			if slot and slot:IsValid() and revertSlot and revertSlot:IsValid() then
				slot:SetAutoSize(false)
				slot:SetAnchors(revertSlot:GetAnchors() --[[@as FAnchors]])
				slot:SetAlignment(revertSlot:GetAlignment() --[[@as FVector2D]])
				local pos = revertSlot:GetPosition() --[[@as FVector2D]]
				local size = revertSlot:GetSize() --[[@as FVector2D]]
				slot:SetSize({ X = size.X, Y = size.Y })
				slot:SetPosition({ X = pos.X - size.X - BTN_GAP_PX, Y = pos.Y })
				slot:SetZOrder(
					(
						revertSlot:GetZOrder() --[[@as int32]]
					) + 1
				)
				log(
					string.format(
						"Added Select All button at (%.0f, %.0f) size (%.0f, %.0f), revert at (%.0f, %.0f), group=%d.",
						pos.X - size.X - BTN_GAP_PX,
						pos.Y,
						size.X,
						size.Y,
						pos.X,
						pos.Y,
						group
					)
				)
			else
				log("Added Select All button (group=" .. tostring(group) .. "), but canvas slot was unavailable.")
			end

			-- Re-apply title after AddChildToCanvas in case Construct reset TXT_Title.
			btn.TXT_Title = label
			btn:UpdateTitle(label)
			if btn.txt and btn.txt:IsValid() then
				btn.txt:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
			end

			selectAllBtn = btn
			lastGroup = nil
			ensureButtonHooks()
			applyGroupVisibility(view, group)
			startTabWatcher()
		end)
		if not ok then
			log("Warning: failed to create Select All button:", err)
		end
	end

	local function ensureViewHooks()
		if hookedViewFuncs then
			return
		end
		local funcObj = StaticFindObject(DEPARTURE_VISUAL_SHOW_FUNC)
		if not funcObj or not funcObj:IsValid() then
			return
		end
		if
			safeRegisterHook(DEPARTURE_VISUAL_SHOW_FUNC, function() end, function()
				ExecuteInGameThread(function()
					ensureSelectAllButton()
				end)
			end, log)
		then
			hookedViewFuncs = true
		end
	end

	NotifyOnNewObject(
		"/Script/JH.JHNeoUINGP_DepartureView",
		---@param Obj ToyBox_DepartureView
		function(Obj)
			cachedView = Obj
			ensureViewHooks()
			-- ExecuteWithDelay will be deprecated in v5.x.x
			ExecuteWithDelay(50, function()
				ExecuteInGameThread(function()
					ensureSelectAllButton()
				end)
			end)
		end
	)

	safeRegisterHook("/Script/JH.DomainUtil_NGP:OpenNGPModule", function() end, function()
		ExecuteWithDelay(50, function()
			ExecuteInGameThread(function()
				ensureSelectAllButton()
			end)
		end)
	end, log)

	---@param group integer?
	local function onGroupSwitched(group)
		ExecuteInGameThread(function()
			if selectAllBtn and selectAllBtn:IsValid() then
				applyGroupVisibility(getDepartureView(), group)
			else
				ensureSelectAllButton()
			end
		end)
	end

	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureBtn:HandleMainBtn", function() end, function(contextParam)
		---@type integer?
		local group = nil
		if contextParam then
			local ok, val = pcall(function()
				local btn = contextParam:get() --[[@as UJHNeoUINGP_DepartureBtn?]]
				if btn and btn:IsValid() then
					return btn.BtnIndex
				end
				return nil
			end)
			if ok and type(val) == "number" then
				group = val
			end
		end
		onGroupSwitched(group)
	end, log)

	safeRegisterHook(
		"/Script/JH.JHNeoUINGP_DepartureView:HandleNaviBtnClick",
		function() end,
		---@param btnIndexParam RemoteUnrealParam<int32>
		function(_, btnIndexParam)
			---@type integer?
			local group = nil
			if btnIndexParam then
				local ok, val = pcall(function()
					return btnIndexParam:get()
				end)
				if ok and type(val) == "number" then
					group = val
				end
			end
			onGroupSwitched(group)
		end,
		log
	)

	ensureViewHooks()
	log("Registered Select All inheritance hooks.")
end

return M
