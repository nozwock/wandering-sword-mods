local ObjectCache = require("object_cache")
local utils = require("utils")
local safeRegisterHook = utils.safeRegisterHook
local toLuaString = utils.toLuaString

local M = {}

local VANILLA_MAX_LENGTH = 10

local ALERT_SAVE_CLASS_PATH = "/Script/JH.JHNeoUIAlert_Content_Save"
local ALERT_EDIT_BP_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Alert/Save/BPCMP_JHAlert_Save_Edit.BPCMP_JHAlert_Save_Edit_C"
local ALERT_EDIT_SHOW_FN = ALERT_EDIT_BP_CLASS_PATH .. ":EVT_AlertShow"
local HANDLE_UI_ACTION_FN = "/Script/NeoUI.NeoUIUniversalModuleVMBase:HandleUIAction"
local HANDLE_LIST_ITEM_CLICK_FN = "/Script/JH.JHNeoUISaveFilesVM:HandleListItemClick"

local CELL_MANUAL_CLASS_PATH =
	"/Game/JH/JHNeoUI/Modules/SaveFiles/BPVE_SaveFilesCell_Manual.BPVE_SaveFilesCell_Manual_C"
local CELL_LATEST_CLASS_PATH =
	"/Game/JH/JHNeoUI/Modules/SaveFiles/BPVE_SaveFilesCell_LatestInManual.BPVE_SaveFilesCell_LatestInManual_C"
local CELL_LATEST_AUTO_CLASS_PATH =
	"/Game/JH/JHNeoUI/Modules/SaveFiles/BPVE_SaveFilesCell_Latest.BPVE_SaveFilesCell_Latest_C"
local CELL_AUTO_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/SaveFiles/BPVE_SaveFilesCell2.BPVE_SaveFilesCell2_C"

local MODIFY_NAME_CLICK_FN = CELL_MANUAL_CLASS_PATH
	.. ":BndEvt__BPVE_SaveFilesCell_Manual_NeoUIButtonBase_90_K2Node_ComponentBoundEvent_3_OnButtonClickedEvent__DelegateSignature"

local SIMPLE_TIP_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Tips/simple/BPVE_SimpleTip.BPVE_SimpleTip_C"
local WIDGET_LIB_PATH = "/Script/UMG.Default__WidgetBlueprintLibrary"
local TEXT_LIB_PATH = "/Script/Engine.Default__KismetTextLibrary"

-- Horizontal breathing room between the end of TXT_Scene and BTN_ModifyName / IMG_Screenshot.
local TITLE_RIGHT_GAP = 12.0
local ELLIPSIS = "…"
-- Guardrail so an absurdly long pasted name cannot produce a giant tooltip widget.
local TOOLTIP_MAX_CHARS = 1024

-- EWidgetClipping::ClipToBounds
local CLIP_TO_BOUNDS = 1

---@param str string
---@return FText
local function toFText(str)
	local textLib = ObjectCache.getStatic(TEXT_LIB_PATH) --[[@as UKismetTextLibrary?]]
	if textLib then
		local ok, txt = pcall(function()
			-- UE4SS accepts Lua strings for FString parameters at runtime.
			---@diagnostic disable-next-line: param-type-mismatch
			return textLib:Conv_StringToText(str)
		end)
		if ok and txt ~= nil then
			return txt --[[@as FText]]
		end
	end
	return FText(str)
end

---@param s string
---@return integer
local function utf8Length(s)
	local len = utf8.len(s)
	if len then
		return len
	end
	return #s
end

---@param s string
---@param maxChars integer
---@return string
local function utf8Prefix(s, maxChars)
	if maxChars <= 0 then
		return ""
	end
	local bytePos = utf8.offset(s, maxChars + 1)
	if bytePos then
		return s:sub(1, bytePos - 1)
	end
	return s
end

---@param cell ToyBox_SaveFilesCell
---@param txtSlot UCanvasPanelSlot
---@return number?
local function getAvailableTitleWidth(cell, txtSlot)
	local txtLeft = (txtSlot:GetPosition() --[[@as FVector2D]]).X
	local btnModify = cell.BTN_ModifyName
	if btnModify and btnModify:IsValid() then
		local okVis, vis = pcall(function()
			return btnModify:GetVisibility()
		end)
		-- Skip if Collapsed (1) or Hidden (2).
		if not okVis or (vis ~= 1 and vis ~= 2) then
			local btnSlot = btnModify.Slot --[[@as UCanvasPanelSlot?]]
			if btnSlot and btnSlot:IsValid() then
				local edge = (btnSlot:GetPosition() --[[@as FVector2D]]).X
				if edge > txtLeft then
					return edge - txtLeft - TITLE_RIGHT_GAP
				end
			end
		end
	end
	local img = cell.IMG_Screenshot
	if img and img:IsValid() then
		local imgSlot = img.Slot --[[@as UCanvasPanelSlot?]]
		local parent = txtSlot.Parent --[[@as UCanvasPanel?]]
		local parentSlot = parent and parent:IsValid() and parent.Slot --[[@as UCanvasPanelSlot?]]
		if imgSlot and imgSlot:IsValid() and parentSlot and parentSlot:IsValid() then
			local parentWidth = (parentSlot:GetSize() --[[@as FVector2D]]).X
			local edge = parentWidth
				+ (imgSlot:GetPosition() --[[@as FVector2D]]).X
				- (imgSlot:GetSize() --[[@as FVector2D]]).X
			if edge > txtLeft then
				return edge - txtLeft - TITLE_RIGHT_GAP
			end
		end
	end
	return nil
end

---@param txt UNeoUITextBlockBase
---@param fullTitle string
---@param maxWidth number
---@return string, boolean
local function ellipsizeToWidth(txt, fullTitle, maxWidth)
	---@param s string
	---@return number
	local function measure(s)
		txt:SetText(toFText(s))
		txt:ForceLayoutPrepass()
		local desired = txt:GetDesiredSize()
		return (desired and type(desired.X) == "number") and desired.X or 0
	end

	if measure(fullTitle) <= maxWidth then
		return fullTitle, false
	end

	local lo = 0
	local hi = utf8Length(fullTitle)
	local best = ELLIPSIS
	while lo <= hi do
		local mid = math.floor((lo + hi) / 2)
		local candidate = utf8Prefix(fullTitle, mid):gsub("%s+$", "") .. ELLIPSIS
		if measure(candidate) <= maxWidth then
			best = candidate
			lo = mid + 1
		else
			hi = mid - 1
		end
	end
	return best, true
end

---@param alert UJHNeoUIAlert_Content_Save
---@param log ToyBoxLog
local function clearInputChangedDelegate(alert, log)
	local ok, err = pcall(function()
		local input = alert.TXT_Input
		if not input or not input:IsValid() then
			return
		end
		-- UE4SS multicast delegate wrapper exposes :Clear() at runtime; Types.lua omits it.
		---@diagnostic disable-next-line: undefined-field
		input.OnTextChanged:Clear()
	end)
	if not ok then
		log("Warning: failed to clear TXT_Input.OnTextChanged:", tostring(err))
	end
end

---@param log ToyBoxLog
function M.enable(log)
	---@type integer?
	local pendingSlotIndex = nil
	---@type ToyBox_SaveFilesCell?
	local pendingCell = nil
	---@type UJHNeoUIAlert_Content_Save?
	local pendingAlert = nil
	---@type table<integer, ToyBox_SimpleTip>
	local cellTooltips = {}

	local hookedUiAction = false
	local hookedListItemClick = false
	local hookedEditShowBP = false
	local hookedModifyBtn = false
	---@type table<string, boolean>
	local hookedCells = {}

	---@param cell ToyBox_SaveFilesCell
	---@return integer?
	local function getCellSaveId(cell)
		local okId, id = pcall(function()
			---@diagnostic disable-next-line: param-type-mismatch
			return cell:GetValueSafe_Int32("save_id")
		end)
		if okId and type(id) == "number" and id >= 0 then
			return id
		end
		return nil
	end

	---@param cell ToyBox_SaveFilesCell
	---@param fullTitle string
	local function setCellTooltip(cell, fullTitle)
		local btn = cell.BtnMain
		if not btn or not btn:IsValid() then
			return
		end
		local addr = cell:GetAddress()
		local tip = cellTooltips[addr]
		if not tip or not tip:IsValid() then
			local tipClass = ObjectCache.getStatic(SIMPLE_TIP_CLASS_PATH) --[[@as UClass?]]
			local widgetLib = ObjectCache.getStatic(WIDGET_LIB_PATH) --[[@as UWidgetBlueprintLibrary?]]
			if tipClass and widgetLib then
				local ok, created = pcall(function()
					local owner = cell:GetOwningPlayer() --[[@as APlayerController]]
					return widgetLib:Create(cell, tipClass, owner)
				end)
				if ok and created and created:IsValid() then
					tip = created --[[@as ToyBox_SimpleTip]]
					cellTooltips[addr] = tip
				end
			end
		end
		local tipText = fullTitle
		if utf8Length(tipText) > TOOLTIP_MAX_CHARS then
			tipText = utf8Prefix(tipText, TOOLTIP_MAX_CHARS) .. ELLIPSIS
		end
		if tip and tip:IsValid() then
			pcall(function()
				local txtMain = tip.TXT_MAIN
				if txtMain and txtMain:IsValid() then
					txtMain:SetText(toFText(tipText))
				end
				btn:SetToolTip(tip)
			end)
		else
			pcall(function()
				btn:SetToolTipText(toFText(tipText))
			end)
		end
	end

	---@param cell ToyBox_SaveFilesCell
	local function clearCellTooltip(cell)
		local btn = cell.BtnMain
		if not btn or not btn:IsValid() then
			return
		end
		pcall(function()
			-- Passing nil clears the tooltip in UE4 (SetToolTip(nullptr)); type stub omits optionality.
			---@diagnostic disable-next-line: param-type-mismatch
			btn:SetToolTip(nil)
		end)
	end

	---@param cell ToyBox_SaveFilesCell
	---@param isManual boolean
	local function applyCellOverflow(cell, isManual)
		if not cell or not cell:IsValid() then
			return
		end
		local txt = cell.TXT_Scene
		if not txt or not txt:IsValid() then
			return
		end

		-- Empty/deleted slots still report stale user_notes/scene_name via GetSaveTitle();
		-- the cell Blueprint checks is_valid > 0 and sets TXT_Scene to " " for empty slots.
		local okValid, isValid = pcall(function()
			---@diagnostic disable-next-line: param-type-mismatch
			return cell:GetValueSafe_Int32("is_valid")
		end)
		if okValid and type(isValid) == "number" and isValid <= 0 then
			clearCellTooltip(cell)
			return
		end

		local okTitle, rawTitle = pcall(function()
			return cell:GetSaveTitle()
		end)
		local fullTitle = okTitle and toLuaString(rawTitle) or ""

		-- HandleBtn1Click is bound via C++ vtable (not ProcessEvent), so intercept the cell refresh
		-- right after it writes the 10-char truncated name while TXT_Input still holds the full text.
		local slotIndex = pendingSlotIndex
		local alert = pendingAlert
		local cellId = isManual and getCellSaveId(cell) or nil
		if isManual and slotIndex ~= nil and alert and alert:IsValid() and cellId == slotIndex then
			local okText, rawText = pcall(function()
				return alert.TXT_Input:GetText()
			end)
			if okText then
				local typed = toLuaString(rawText)
				local prefix10 = utf8Prefix(typed, VANILLA_MAX_LENGTH)
				if
					utf8Length(typed) > VANILLA_MAX_LENGTH
					and (fullTitle == prefix10 or fullTitle:find(prefix10, 1, true))
				then
					pendingSlotIndex = nil
					pendingCell = nil
					pendingAlert = nil
					local saveMgr = ObjectCache.get("SaveManager") --[[@as USaveManager?]]
					if saveMgr then
						local ok, err = pcall(function()
							-- UE4SS accepts Lua strings for FString parameters at runtime.
							---@diagnostic disable-next-line: param-type-mismatch
							saveMgr:ModifySlotName(slotIndex, typed)
						end)
						if ok then
							fullTitle = typed
							log(string.format("Renamed save slot %d to '%s'.", slotIndex, typed))
							local saveFilesVM = ObjectCache.get("JHNeoUISaveFilesVM") --[[@as UJHNeoUISaveFilesVM?]]
							if saveFilesVM then
								-- Refresh the SaveFiles module after returning from EVT_RenderView so both
								-- the manual row and the Latest manual row pick up the full name immediately.
								ExecuteInGameThread(function()
									if saveFilesVM:IsValid() then
										pcall(function()
											saveFilesVM:NotifyUpdateModule()
										end)
									end
								end)
							end
						else
							log("Warning: ModifySlotName failed:", tostring(err))
						end
					else
						log("Warning: SaveManager not found; could not apply full save name.")
					end
				end
			end
		end

		if fullTitle == "" then
			clearCellTooltip(cell)
			return
		end

		local overflows = false
		pcall(function()
			local slot = txt.Slot
			if not slot or not slot:IsValid() then
				txt:SetText(toFText(fullTitle))
				return
			end
			---@cast slot UCanvasPanelSlot
			local maxWidth = getAvailableTitleWidth(cell, slot)
			if not maxWidth or maxWidth <= 0 then
				txt:SetText(toFText(fullTitle))
				return
			end
			local slotHeight = (slot:GetSize() --[[@as FVector2D]]).Y
			slot:SetAutoSize(true)
			local display, truncated = ellipsizeToWidth(txt, fullTitle, maxWidth)
			overflows = truncated
			txt:SetText(toFText(display))
			slot:SetAutoSize(false)
			slot:SetSize({ X = maxWidth, Y = slotHeight })
			txt:SetClipping(CLIP_TO_BOUNDS)
		end)
		if overflows then
			setCellTooltip(cell, fullTitle)
		else
			clearCellTooltip(cell)
		end
	end

	---@param alert UJHNeoUIAlert_Content_Save
	local function onAlertShown(alert)
		if not alert or not alert:IsValid() then
			return
		end
		ObjectCache.set("BPCMP_JHAlert_Save_Edit_C", alert)
		pendingAlert = alert
		-- Clear both immediately and on next game-thread tick (in case NativeConstruct binds after).
		clearInputChangedDelegate(alert, log)
		local cell = pendingCell
		ExecuteInGameThread(function()
			if not alert:IsValid() then
				return
			end
			clearInputChangedDelegate(alert, log)
			-- Restore the full title in case native setup clamped it before OnTextChanged was cleared.
			if cell and cell:IsValid() then
				pcall(function()
					local fullTitle = cell:GetSaveTitle()
					if fullTitle and alert.TXT_Input and alert.TXT_Input:IsValid() then
						alert.TXT_Input:SetText(fullTitle)
					end
				end)
			end
		end)
	end

	local function tryHookEditShowBP()
		if hookedEditShowBP then
			return true
		end
		local fn = StaticFindObject(ALERT_EDIT_SHOW_FN)
		if not fn or not fn:IsValid() then
			return false
		end
		local ok = safeRegisterHook(ALERT_EDIT_SHOW_FN, function(Context)
			onAlertShown(Context:get() --[[@as UJHNeoUIAlert_Content_Save]])
		end, nil, log)
		if ok then
			hookedEditShowBP = true
		end
		return ok
	end

	local function tryHookAlert()
		tryHookEditShowBP()
		if not hookedListItemClick then
			local fn = StaticFindObject(HANDLE_LIST_ITEM_CLICK_FN)
			if fn and fn:IsValid() then
				-- CreateNewSave / OverwriteSave open BPCMP_JHAlert_Save_Edit directly from
				-- HandleListItemClick (v1.24.32: 0x1410eb6c0) without triggering ModifyName.
				local ok = safeRegisterHook(HANDLE_LIST_ITEM_CLICK_FN, function(Context, DataParam)
					local vm = Context:get() --[[@as UJHNeoUISaveFilesVM?]]
					if not vm or not vm:IsValid() then
						return
					end
					local okLoad, isLoad = pcall(function()
						return vm:IsLoadMode()
					end)
					if okLoad and isLoad then
						return
					end
					local data = DataParam:get() --[[@as UAnyTypeUniversalPointerBase?]]
					if not data or not data:IsValid() then
						return
					end
					local okManual, isManual = pcall(function()
						---@diagnostic disable-next-line: undefined-field, param-type-mismatch
						return data:GetValueSafe_Bool("is_manual")
					end)
					if not okManual or not isManual then
						return
					end
					ObjectCache.set("JHNeoUISaveFilesVM", vm)
					local okId, id = pcall(function()
						---@diagnostic disable-next-line: undefined-field, param-type-mismatch
						return data:GetValueSafe_Int32("save_id")
					end)
					if okId and type(id) == "number" and id >= 0 then
						pendingSlotIndex = id
					else
						-- Empty slots have save_id < 0; v1.24.32: 0x1410eb6c0 uses "index" as slot index.
						local okIdx, idx = pcall(function()
							---@diagnostic disable-next-line: undefined-field, param-type-mismatch
							return data:GetValueSafe_Int32("index")
						end)
						pendingSlotIndex = (okIdx and type(idx) == "number" and idx >= 0) and idx or nil
					end
					pendingCell = nil
					pendingAlert = ObjectCache.get("BPCMP_JHAlert_Save_Edit_C") --[[@as UJHNeoUIAlert_Content_Save?]]
				end, nil, log)
				if ok then
					hookedListItemClick = true
				end
			end
		end
		if hookedUiAction then
			return hookedListItemClick
		end
		local fn = StaticFindObject(HANDLE_UI_ACTION_FN)
		if not fn or not fn:IsValid() then
			return false
		end
		local ok = safeRegisterHook(HANDLE_UI_ACTION_FN, function(Context, ActionNameParam, DataParam)
			local actionName = toLuaString(ActionNameParam:get())
			if actionName == "Delete" then
				pendingSlotIndex = nil
				pendingCell = nil
				return
			end
			if actionName ~= "ModifyName" then
				return
			end
			local vm = Context:get() --[[@as UNeoUIUniversalModuleVMBase?]]
			if vm and vm:IsValid() then
				ObjectCache.set("JHNeoUISaveFilesVM", vm)
			end
			local data = DataParam:get() --[[@as UAnyTypeUniversalPointerBase?]]
			if not data or not data:IsValid() then
				return
			end
			local okId, id = pcall(function()
				---@diagnostic disable-next-line: undefined-field, param-type-mismatch
				return data:GetValueSafe_Int32("save_id")
			end)
			if okId and type(id) == "number" and id >= 0 then
				pendingSlotIndex = id
				pendingAlert = ObjectCache.get("BPCMP_JHAlert_Save_Edit_C") --[[@as UJHNeoUIAlert_Content_Save?]]
			end
		end, nil, log)
		if ok then
			hookedUiAction = true
		end
		return hookedUiAction and hookedListItemClick
	end

	---@param classPath string
	---@param isManual boolean
	---@return boolean
	local function tryHookCell(classPath, isManual)
		if hookedCells[classPath] then
			return true
		end
		local fnPath = classPath .. ":EVT_RenderView"
		local fn = StaticFindObject(fnPath)
		if not fn or not fn:IsValid() then
			return false
		end
		-- UE4SS ignores postFn (3rd arg) on /Game/ Blueprint script hooks and runs preFn after execution.
		local ok = safeRegisterHook(fnPath, function(Context)
			local cell = Context:get() --[[@as ToyBox_SaveFilesCell]]
			if cell and cell:IsValid() then
				applyCellOverflow(cell, isManual)
			end
		end, nil, log)
		if ok then
			hookedCells[classPath] = true
		end
		return ok
	end

	local function tryHookModifyBtn()
		if hookedModifyBtn then
			return true
		end
		local fn = StaticFindObject(MODIFY_NAME_CLICK_FN)
		if not fn or not fn:IsValid() then
			return false
		end
		local ok = safeRegisterHook(MODIFY_NAME_CLICK_FN, function(Context)
			local cell = Context:get() --[[@as ToyBox_SaveFilesCell]]
			if not cell or not cell:IsValid() then
				pendingSlotIndex = nil
				pendingCell = nil
				return
			end
			local okId, id = pcall(function()
				---@diagnostic disable-next-line: param-type-mismatch
				return cell:GetValueSafe_Int32("save_id")
			end)
			if okId and type(id) == "number" and id >= 0 then
				pendingSlotIndex = id
				pendingCell = cell
			else
				pendingSlotIndex = nil
				pendingCell = nil
			end
		end, nil, log)
		if ok then
			hookedModifyBtn = true
		end
		return ok
	end

	local function tryHookAllSaveCells()
		local a = tryHookCell(CELL_MANUAL_CLASS_PATH, true)
		local b = tryHookCell(CELL_LATEST_CLASS_PATH, false)
		local c = tryHookCell(CELL_LATEST_AUTO_CLASS_PATH, false)
		local d = tryHookCell(CELL_AUTO_CLASS_PATH, false)
		local e = tryHookModifyBtn()
		return a and b and c and d and e
	end

	tryHookAlert()

	-- Always listen for new alert instances because NativeConstruct binds OnTextChanged on each one.
	-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
	---@param obj UJHNeoUIAlert_Content_Save
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject(ALERT_SAVE_CLASS_PATH, function(obj)
		tryHookAlert()
		-- Defer until NativeConstruct finishes binding TXT_Input.OnTextChanged.
		ExecuteInGameThread(function()
			if obj and obj:IsValid() then
				onAlertShown(obj)
			end
		end)
	end)

	if not tryHookAllSaveCells() then
		NotifyOnNewObject("/Script/JH.JHNeoUISaveFilesCell", function()
			if tryHookAllSaveCells() then
				---@diagnostic disable-next-line: redundant-return-value
				return true
			end
		end)
	end

	log("Initialized no save name limit tweak.")
end

return M
