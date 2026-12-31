local UEHelpers = require("UEHelpers.UEHelpers")
local ObjectCache = require("object_cache")
local Utils = require("utils")
local Locale = require("locale")

local safeRegisterHook = Utils.safeRegisterHook
local getTeamInfoById = Utils.getTeamInfoById
local toLuaString = Utils.toLuaString

local VISIBILITY_VISIBLE = 0
local VISIBILITY_COLLAPSED = 1
local VISIBILITY_HIT_TEST_INVISIBLE = 3
local VISIBILITY_SELF_HIT_TEST_INVISIBLE = 4

-- region: CountDialog

local SPNOTE_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Alert/SPNote/BPVE_AlertContent_SPNote.BPVE_AlertContent_SPNote_C"
local ALERT_USING_CLASS_PATH = "/Script/JH.JHNeoUIAlertItemUsingContent"
local ALERT_BASE_CLASS_PATH = "/Script/JH.JHNeoUIAlertContentBase"
local ALERT_BTN1_CLICK_FUNC = ALERT_USING_CLASS_PATH .. ":HandleBtn1Click"
local ALERT_BTN2_CLICK_FUNC = ALERT_USING_CLASS_PATH .. ":HandleBtn2Click"
local ALERT_BTN_CONFIRM_FUNC = ALERT_BASE_CLASS_PATH .. ":HandleBtnConfirm"
local ALERT_BTN_CANCEL_FUNC = ALERT_BASE_CLASS_PATH .. ":HandleBtnCancel"
local ALERT_COUNT_MINUS_FUNC = ALERT_USING_CLASS_PATH .. ":HandleBTN_Count_Minus"
local ALERT_COUNT_PLUS_FUNC = ALERT_USING_CLASS_PATH .. ":HandleBTN_Count_Plus"
local ALERT_COUNT_MIN_FUNC = ALERT_USING_CLASS_PATH .. ":HandleBTN_Count_Min"
local ALERT_COUNT_MAX_FUNC = ALERT_USING_CLASS_PATH .. ":HandleBTN_Count_Max"
local ALERT_TEXT_COMMITTED_FUNC = ALERT_USING_CLASS_PATH .. ":HandleTextCommited"
local ALERT_MODULE_HIDE_FUNC = ALERT_BASE_CLASS_PATH .. ":EVT_AlertModuleHide"
local HIDE_MODULE_SINGULAR_FUNC = "/Script/NeoUI.NeoUISubsystem:HideModuleSingular"
local ALERT_MODULE_ID = "Alert"

-- Unreflected UJHNeoUIAlertBaseContent FWeakObjectPtr<UJHNeoUIAlertModuleView> (v1.24.32: 0x1410df522).
local ALERT_BASE_CUSTOM_PROPS = {
	{ name = "ToyBox_AlertViewWeakIdx", offset = 0x274 },
	{ name = "ToyBox_AlertViewWeakSerial", offset = 0x278 },
}

-- Unreflected UJHNeoUIAlertItemUsingContent / UJHNeoUIAlertContent_SPNote offsets (v1.24.32: 0x141108980, 0x141103010).
-- Native HandleBTN_Count_Min (0x1410ea400) and HandleBTN_Count_Minus (0x1410ea420) hardcode lower bound 1.
local SPNOTE_CUSTOM_PROPS = {
	{ name = "ToyBox_SPNoteCurrentCount", offset = 0x300 },
	{ name = "ToyBox_SPNoteMaxCount", offset = 0x304 },
	{ name = "ToyBox_SPNoteMaxStacks", offset = 0x320 },
	{ name = "ToyBox_SPNoteTotalPoints", offset = 0x324 },
	{ name = "ToyBox_SPNoteUnitCost", offset = 0x328 },
	{ name = "ToyBox_SPNoteCurrentStacks", offset = 0x32c },
}

local function noopLog() end

---@class ToyBoxCountDialogOptions
---@field max integer Maximum selectable integer (must be >= 1).
---@field initial integer? Initial value (default 1, clamped to [1, max]).
---@field countLabel string? Label left of the spinbox (default "Count:").
---@field confirmText string? Confirm button label (default "Confirm").
---@field cancelText string? Cancel button label (default "Cancel").
---@field getTitle fun(count: integer): string Returns the dialog title text for a committed count.
---@field onConfirm (fun(count: integer))? Called next tick after CloseAlert finishes on Confirm.
---@field onCancel (fun(reason: string))? Called next tick after CloseAlert finishes on Cancel/dismiss.
---@field totalPoints integer? Optional native backing field (+0x324) (default max).
---@field unitCost integer? Optional native backing field (+0x328) (default 1).
---@field wrapTitle boolean? Wrap TXT_Title1 inside a centered 650x64 slot (default true).

---@class ToyBoxCountDialogSession
---@field max integer
---@field currentCount integer
---@field getTitle fun(count: integer): string
---@field onConfirm (fun(count: integer))?
---@field onCancel (fun(reason: string))?
---@field log ToyBoxLog

---@class ToyBoxCountDialogState
---@field propsRegistered boolean
---@field hooked boolean
---@field spNoteWidget ToyBox_AlertContent_SPNote?
---@field prevAlertContent UWidget?
---@field activeSession ToyBoxCountDialogSession?
---@field activeLog ToyBoxLog
---@field lastDisplayedCount integer
---@field lastDisplayedTitle string
---@field pollHandle integer?

---@class ToyBoxCountDialog
---@field _log ToyBoxLog
local CountDialog = {}
CountDialog.__index = CountDialog

---@type ToyBoxCountDialogState?
CountDialog._state = nil

---@return UNeoUISubsystem?
local function getNeoUISubsystem()
	local sub = ObjectCache.get("NeoUISubsystem") --[[@as UNeoUISubsystem?]]
	if sub and sub:IsValid() then
		return sub
	end
	return nil
end

---@return UJHNeoUIAlertModuleView?
local function getAlertView()
	local uiSub = getNeoUISubsystem()
	if uiSub then
		local ok, mod = pcall(function()
			return uiSub:GetModuleInstance(FName(ALERT_MODULE_ID))
		end)
		if ok and mod and mod:IsValid() then
			-- GetModuleInstance returns the module VM (UJHNeoUIAlertModuleVM); fetch its View.
			local okView, view = pcall(function()
				return (mod --[[@as UJHNeoUIAlertModuleVM]]):GetAlertView()
			end)
			if okView and view and view:IsValid() then
				return view --[[@as UJHNeoUIAlertModuleView]]
			end
			local okSlot, slot = pcall(function()
				return (mod --[[@as UJHNeoUIAlertModuleView]]).SLOT_Content
			end)
			if okSlot and slot and slot:IsValid() then
				return mod --[[@as UJHNeoUIAlertModuleView]]
			end
		end
	end
	local cached = ObjectCache.get("BPMV_JHNeoUIAlert_C") --[[@as UJHNeoUIAlertModuleView?]]
	if cached and cached:IsValid() then
		local okSlot, slot = pcall(function()
			return cached.SLOT_Content
		end)
		if okSlot and slot and slot:IsValid() then
			return cached
		end
	end
	return nil
end

---@param widget UWidget?
---@param zOrder integer
local function setSlotZOrder(widget, zOrder)
	if not widget or not widget:IsValid() then
		return
	end
	pcall(function()
		local slot = widget.Slot --[[@as UCanvasPanelSlot?]]
		if slot and slot:IsValid() then
			slot:SetZOrder(zOrder)
		end
	end)
end

---@param spNote ToyBox_AlertContent_SPNote
---@param wrapTitle boolean
local function configureTitleWrap(spNote, wrapTitle)
	if not wrapTitle or not spNote.TXT_Title1 or not spNote.TXT_Title1:IsValid() then
		return
	end
	pcall(function()
		local titleSlot = spNote.TXT_Title1.Slot --[[@as UCanvasPanelSlot?]]
		if titleSlot and titleSlot:IsValid() then
			titleSlot:SetAutoSize(false)
			titleSlot:SetPosition({ X = 0.0, Y = 42.0 })
			titleSlot:SetSize({ X = 650.0, Y = 64.0 })
		end
		spNote.TXT_Title1:SetAutoWrapText(true)
		-- Use SetJustification() instead of direct property assignment so Slate updates immediately on first open.
		spNote.TXT_Title1:SetJustification(1) -- ETextJustify::Center
	end)
end

---@param spNote ToyBox_AlertContent_SPNote
---@param wrapTitle boolean
local function syncSPNoteInputModeAndLayers(spNote, wrapTitle)
	pcall(function()
		spNote:EVT_SyncWithGlobalInputMode()
	end)

	local isGamepad = false
	local okGp, gp = pcall(function()
		return spNote:BP_IsGamepadMode()
	end)
	if okGp and gp == true then
		isGamepad = true
	end

	pcall(function()
		spNote:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
	end)

	-- Ensure container canvases never swallow clicks and Confirm/Cancel stay on top.
	local btnContainer = nil
	local gamepadBtns = nil
	local ctMain = nil
	pcall(function()
		if spNote.Btn_1 and spNote.Btn_1:IsValid() then
			btnContainer = spNote.Btn_1:GetParent()
		end
	end)
	pcall(function()
		if spNote.GP_Btn1 and spNote.GP_Btn1:IsValid() then
			gamepadBtns = spNote.GP_Btn1:GetParent()
		end
	end)
	pcall(function()
		if spNote.INPUT_Count and spNote.INPUT_Count:IsValid() then
			ctMain = spNote.INPUT_Count:GetParent()
		end
	end)

	if spNote.CT_CountOperator and spNote.CT_CountOperator:IsValid() then
		pcall(function()
			spNote.CT_CountOperator:SetVisibility(
				isGamepad and VISIBILITY_COLLAPSED or VISIBILITY_SELF_HIT_TEST_INVISIBLE
			)
		end)
		setSlotZOrder(spNote.CT_CountOperator, 2)
	end
	if ctMain and ctMain:IsValid() then
		pcall(function()
			ctMain:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
		end)
		setSlotZOrder(ctMain, 3)
	end
	if spNote.INPUT_Count and spNote.INPUT_Count:IsValid() then
		pcall(function()
			spNote.INPUT_Count:SetVisibility(isGamepad and VISIBILITY_HIT_TEST_INVISIBLE or VISIBILITY_VISIBLE)
			spNote.INPUT_Count:SetIsEnabled(true)
		end)
	end
	-- BTN_Container renders Confirm/Cancel; invisible GP_Btn1/GP_Btn2 sit directly over them to handle clicks.
	if btnContainer and btnContainer:IsValid() then
		pcall(function()
			btnContainer:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
		end)
		setSlotZOrder(btnContainer, 4)
	end
	if gamepadBtns and gamepadBtns:IsValid() then
		pcall(function()
			gamepadBtns:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
		end)
		setSlotZOrder(gamepadBtns, 5)
	end
	if spNote.IMG_GamepadTip_Trading and spNote.IMG_GamepadTip_Trading:IsValid() then
		pcall(function()
			spNote.IMG_GamepadTip_Trading:SetVisibility(
				isGamepad and VISIBILITY_HIT_TEST_INVISIBLE or VISIBILITY_COLLAPSED
			)
		end)
	end
	if spNote.AlertBTN_GamepadTip and spNote.AlertBTN_GamepadTip:IsValid() then
		pcall(function()
			spNote.AlertBTN_GamepadTip:SetVisibility(
				isGamepad and VISIBILITY_HIT_TEST_INVISIBLE or VISIBILITY_COLLAPSED
			)
		end)
	end
	if spNote.CT_GAA and spNote.CT_GAA:IsValid() then
		pcall(function()
			spNote.CT_GAA:SetVisibility(isGamepad and VISIBILITY_HIT_TEST_INVISIBLE or VISIBILITY_COLLAPSED)
		end)
	end

	configureTitleWrap(spNote, wrapTitle)
end

---@param state ToyBoxCountDialogState
local function stopDialogPoll(state)
	if state.pollHandle ~= nil then
		pcall(function()
			CancelDelayedAction(state.pollHandle)
		end)
		state.pollHandle = nil
	end
end

---@param state ToyBoxCountDialogState
local function restorePrevAlertContent(state)
	local spNote = state.spNoteWidget
	local prev = state.prevAlertContent
	state.prevAlertContent = nil
	if not spNote or not spNote:IsValid() or not prev or not prev:IsValid() then
		return
	end
	local alertView = getAlertView()
	if alertView and alertView.SLOT_Content and alertView.SLOT_Content:IsValid() then
		local cur = nil
		pcall(function()
			cur = alertView.SLOT_Content:GetContent()
		end)
		if cur and cur:IsValid() and cur:GetAddress() == spNote:GetAddress() then
			pcall(function()
				alertView.SLOT_Content:SetContent(prev)
			end)
		end
	end
end

---@param state ToyBoxCountDialogState
---@param reason string
---@param hideModule boolean
---@param deferRestore boolean
local function cancelActiveSession(state, reason, hideModule, deferRestore)
	local session = state.activeSession
	if not session then
		return
	end
	state.activeSession = nil
	state.lastDisplayedCount = -1
	state.lastDisplayedTitle = ""
	stopDialogPoll(state)

	local function finish()
		if hideModule then
			local uiSub = getNeoUISubsystem()
			if uiSub then
				pcall(function()
					uiSub:HideModuleSingular(FName(ALERT_MODULE_ID))
				end)
			end
		end
		restorePrevAlertContent(state)
		if session.onCancel then
			local ok, err = pcall(session.onCancel, reason)
			if not ok then
				session.log("Warning: CountDialog onCancel failed:", err)
			end
		end
	end

	if deferRestore then
		ExecuteInGameThreadWithDelay(0, finish)
	else
		finish()
	end
end

---@param state ToyBoxCountDialogState
---@param hideModule boolean
---@param deferAction boolean
local function confirmActiveSession(state, hideModule, deferAction)
	local session = state.activeSession
	if not session then
		return
	end
	local count = session.currentCount
	local spNote = state.spNoteWidget
	if spNote and spNote:IsValid() then
		pcall(function()
			if spNote.INPUT_Count and spNote.INPUT_Count:IsValid() then
				local val = spNote.INPUT_Count:GetValue()
				if type(val) == "number" then
					count = math.max(1, math.min(session.max, math.floor(val + 0.5)))
				end
			end
		end)
	end

	state.activeSession = nil
	state.lastDisplayedCount = -1
	state.lastDisplayedTitle = ""
	stopDialogPoll(state)

	local function finish()
		if hideModule then
			local uiSub = getNeoUISubsystem()
			if uiSub then
				pcall(function()
					uiSub:HideModuleSingular(FName(ALERT_MODULE_ID))
				end)
			end
		end
		restorePrevAlertContent(state)
		if session.onConfirm then
			local ok, err = pcall(session.onConfirm, count)
			if not ok then
				session.log("Warning: CountDialog onConfirm failed:", err)
			end
		end
	end

	if deferAction then
		ExecuteInGameThreadWithDelay(0, finish)
	else
		finish()
	end
end

---@param state ToyBoxCountDialogState
---@param count integer
local function updateDialogPreview(state, count)
	local session = state.activeSession
	local spNote = state.spNoteWidget
	if not session or not spNote or not spNote:IsValid() then
		return
	end
	local clamped = math.max(1, math.min(session.max, math.floor(count + 0.5)))
	session.currentCount = clamped
	state.lastDisplayedCount = clamped
	pcall(function()
		spNote.ToyBox_SPNoteCurrentCount = clamped
		spNote.ToyBox_SPNoteCurrentStacks = clamped
	end)
	pcall(function()
		if spNote.TXT_Title1 and spNote.TXT_Title1:IsValid() then
			local okTitle, title = pcall(session.getTitle, clamped)
			if okTitle and type(title) == "string" then
				state.lastDisplayedTitle = title
				spNote.TXT_Title1:SetText(FText(title))
			elseif not okTitle then
				session.log("Warning: CountDialog getTitle failed:", title)
			end
		end
	end)
end

---@param state ToyBoxCountDialogState
local function startDialogPoll(state)
	if state.pollHandle ~= nil and IsValidDelayedActionHandle(state.pollHandle) then
		return
	end
	state.pollHandle = LoopInGameThreadWithDelay(100, function()
		local session = state.activeSession
		local spNote = state.spNoteWidget
		if not session or not spNote or not spNote:IsValid() then
			cancelActiveSession(state, "widget invalid", false, false)
			return
		end
		local alertView = getAlertView()
		local alertVisible = false
		if alertView and alertView:IsValid() then
			local okVis, vis = pcall(function()
				return alertView:IsVisible()
			end)
			alertVisible = okVis and vis == true
		end
		if not alertVisible then
			cancelActiveSession(state, "alert hidden", false, false)
			return
		end
		local titleStale = false
		if state.lastDisplayedTitle ~= "" and spNote.TXT_Title1 and spNote.TXT_Title1:IsValid() then
			local okTxt, curTxt = pcall(function()
				return toLuaString(spNote.TXT_Title1:GetText())
			end)
			titleStale = okTxt and curTxt ~= state.lastDisplayedTitle
		end
		-- Restore our title only when C++ overwrote it (which happens on commit/release, not while dragging).
		if titleStale then
			local okVal, val = pcall(function()
				if spNote.INPUT_Count and spNote.INPUT_Count:IsValid() then
					return spNote.INPUT_Count:GetValue()
				end
				return nil
			end)
			local committed = (okVal and type(val) == "number")
					and math.max(1, math.min(session.max, math.floor(val + 0.5)))
				or state.lastDisplayedCount
			if committed >= 1 then
				updateDialogPreview(state, committed)
			end
		end
	end)
end

---@param state ToyBoxCountDialogState
---@param context RemoteUnrealParam<UObject>
---@return boolean
local function isActiveSPNote(state, context)
	local spNote = state.spNoteWidget
	if not state.activeSession or not spNote or not spNote:IsValid() then
		return false
	end
	local target = context and context:get()
	return target ~= nil and target:IsValid() and target:GetAddress() == spNote:GetAddress()
end

---@param state ToyBoxCountDialogState
---@param alertView UJHNeoUIAlertModuleView
---@param spNote ToyBox_AlertContent_SPNote
---@return boolean
local function bindAlertViewWeakPtr(state, alertView, spNote)
	local curSerial = 0
	pcall(function()
		curSerial = spNote.ToyBox_AlertViewWeakSerial or 0
	end)
	if curSerial ~= 0 then
		return true
	end
	-- Copy the FWeakObjectPtr<UJHNeoUIAlertModuleView> (+0x274/+0x278) from any native ContInstances entry
	-- so CloseAlert() (v1.24.32: 0x1410df510) never dereferences a null AlertView pointer.
	local copied = false
	local function tryCopyFrom(entry)
		if copied or not entry or not entry:IsValid() or entry:GetAddress() == spNote:GetAddress() then
			return
		end
		local idx = entry.ToyBox_AlertViewWeakIdx
		local serial = entry.ToyBox_AlertViewWeakSerial
		if type(serial) == "number" and serial ~= 0 then
			spNote.ToyBox_AlertViewWeakIdx = idx
			spNote.ToyBox_AlertViewWeakSerial = serial
			copied = true
		end
	end
	pcall(function()
		alertView.ContInstances:ForEach(function(_, valParam)
			tryCopyFrom(valParam and valParam:get() --[[@as ToyBox_AlertBaseContent?]])
		end)
	end)
	if not copied then
		-- alertView:Simple() lazily creates and caches the "simple" entry without showing the Alert module.
		pcall(function()
			local simple = alertView:Simple() --[[@as ToyBox_AlertBaseContent?]]
			tryCopyFrom(simple)
		end)
	end
	if not copied then
		state.activeLog("Warning: CountDialog could not bind AlertView weak ptr.")
	end
	return copied
end

---@param state ToyBoxCountDialogState
---@param alertView UJHNeoUIAlertModuleView
---@return ToyBox_AlertContent_SPNote?
local function ensureSPNoteWidget(state, alertView)
	if state.spNoteWidget and state.spNoteWidget:IsValid() then
		return state.spNoteWidget
	end
	local spNoteClass = StaticFindObject(SPNOTE_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
	if not spNoteClass or not spNoteClass:IsValid() then
		pcall(function()
			spNoteClass = LoadAsset(SPNOTE_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
		end)
	end
	if not spNoteClass or not spNoteClass:IsValid() then
		state.activeLog("Warning: CountDialog could not load BPVE_AlertContent_SPNote_C class.")
		return nil
	end

	local ok, widgetOrErr = pcall(function()
		local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") --[[@as UWidgetBlueprintLibrary]]
		if not wbl or not wbl:IsValid() then
			error("WidgetBlueprintLibrary CDO not found")
		end
		local pc = alertView:GetOwningPlayer() --[[@as APlayerController?]]
		if not pc or not pc:IsValid() then
			pc = UEHelpers.GetPlayerController()
		end
		-- Dedicated instance keeps C++ TFunction callbacks (+0x280/+0x2c0) null so Martial Arts is never triggered.
		local widget = wbl:Create(alertView, spNoteClass, pc) --[[@as ToyBox_AlertContent_SPNote]]
		if not widget or not widget:IsValid() then
			error("WidgetBlueprintLibrary:Create returned invalid SPNote widget")
		end
		return widget
	end)
	if not ok then
		state.activeLog("Warning: CountDialog failed to create SPNote widget:", widgetOrErr)
		return nil
	end
	state.spNoteWidget = widgetOrErr --[[@as ToyBox_AlertContent_SPNote]]
	return state.spNoteWidget
end

---Public, idempotent initializer for shared CountDialog state, custom properties, and hooks.
---@param log ToyBoxLog?
---@param registerUE boolean? Whether to register custom properties and hooks (default true).
---@return ToyBoxCountDialogState
function CountDialog.init(log, registerUE)
	local state = CountDialog._state
	if not state then
		state = {
			propsRegistered = false,
			hooked = false,
			spNoteWidget = nil,
			prevAlertContent = nil,
			activeSession = nil,
			activeLog = log or noopLog,
			lastDisplayedCount = -1,
			lastDisplayedTitle = "",
			pollHandle = nil,
		}
		CountDialog._state = state
	elseif log and not state.activeSession then
		state.activeLog = log
	end

	if registerUE == false then
		return state
	end

	if not state.propsRegistered then
		state.propsRegistered = true
		for i = 1, #ALERT_BASE_CUSTOM_PROPS do
			local prop = ALERT_BASE_CUSTOM_PROPS[i]
			local ok, err = pcall(function()
				RegisterCustomProperty({
					["Name"] = prop.name,
					["Type"] = PropertyTypes.IntProperty,
					["BelongsToClass"] = ALERT_BASE_CLASS_PATH,
					["OffsetInternal"] = prop.offset,
				})
			end)
			if not ok then
				state.activeLog("Warning: failed to register", prop.name, "-", err)
			end
		end
		for i = 1, #SPNOTE_CUSTOM_PROPS do
			local prop = SPNOTE_CUSTOM_PROPS[i]
			local ok, err = pcall(function()
				RegisterCustomProperty({
					["Name"] = prop.name,
					["Type"] = PropertyTypes.IntProperty,
					["BelongsToClass"] = "/Script/JH.JHNeoUIAlertContent_SPNote",
					["OffsetInternal"] = prop.offset,
				})
			end)
			if not ok then
				state.activeLog("Warning: failed to register", prop.name, "-", err)
			end
		end
	end

	if not state.hooked then
		local function onConfirmHook(context)
			if isActiveSPNote(state, context) then
				-- Defer SLOT_Content restore and callback outside ProcessEvent so CloseAlert() finishes cleanly.
				confirmActiveSession(state, false, true)
			end
		end
		local function onCancelHook(context)
			if isActiveSPNote(state, context) then
				cancelActiveSession(state, "cancel", false, true)
			end
		end
		local pendingCountRefresh = false
		local function onCountChangedPre(context)
			pendingCountRefresh = isActiveSPNote(state, context)
		end
		local function onCountChangedPost()
			if not pendingCountRefresh then
				return
			end
			pendingCountRefresh = false
			ExecuteInGameThread(function()
				local session = state.activeSession
				local spNote = state.spNoteWidget
				if not session or not spNote or not spNote:IsValid() then
					return
				end
				local ok, val = pcall(function()
					if spNote.INPUT_Count and spNote.INPUT_Count:IsValid() then
						return spNote.INPUT_Count:GetValue()
					end
					return nil
				end)
				if ok and type(val) == "number" then
					updateDialogPreview(state, val)
				end
			end)
		end

		local logFn = state.activeLog
		local ok1 = safeRegisterHook(ALERT_BTN1_CLICK_FUNC, onConfirmHook, nil, logFn)
		local ok2 = safeRegisterHook(ALERT_BTN2_CLICK_FUNC, onCancelHook, nil, logFn)
		safeRegisterHook(ALERT_BTN_CONFIRM_FUNC, onConfirmHook, nil, logFn)
		safeRegisterHook(ALERT_BTN_CANCEL_FUNC, onCancelHook, nil, logFn)
		safeRegisterHook(ALERT_COUNT_MINUS_FUNC, onCountChangedPre, onCountChangedPost, logFn)
		safeRegisterHook(ALERT_COUNT_PLUS_FUNC, onCountChangedPre, onCountChangedPost, logFn)
		safeRegisterHook(ALERT_COUNT_MIN_FUNC, onCountChangedPre, onCountChangedPost, logFn)
		safeRegisterHook(ALERT_COUNT_MAX_FUNC, onCountChangedPre, onCountChangedPost, logFn)
		safeRegisterHook(ALERT_TEXT_COMMITTED_FUNC, onCountChangedPre, onCountChangedPost, logFn)
		safeRegisterHook(ALERT_MODULE_HIDE_FUNC, function(context)
			if isActiveSPNote(state, context) then
				ExecuteInGameThread(function()
					cancelActiveSession(state, "alert hide", false, false)
				end)
			end
		end, nil, logFn)
		safeRegisterHook(HIDE_MODULE_SINGULAR_FUNC, function(_, moduleIdParam)
			if not state.activeSession then
				return
			end
			if toLuaString(moduleIdParam:get()) == ALERT_MODULE_ID then
				ExecuteInGameThread(function()
					cancelActiveSession(state, "hide module", false, false)
				end)
			end
		end, nil, logFn)
		if ok1 or ok2 then
			state.hooked = true
		end
	end

	return state
end

---Creates a lightweight handle sharing CountDialog's singleton state and hooks.
---@param log ToyBoxLog?
---@return ToyBoxCountDialog
function CountDialog.new(log)
	return setmetatable({ _log = log or noopLog }, CountDialog)
end

---@return boolean
function CountDialog:isOpen()
	local state = CountDialog.init(nil, false)
	return state.activeSession ~= nil
end

---@param reason string?
function CountDialog:close(reason)
	local state = CountDialog.init(self._log, false)
	if not state.activeSession then
		return
	end
	cancelActiveSession(state, reason or "closed", true, false)
end

---@param opts ToyBoxCountDialogOptions
---@return boolean opened
function CountDialog:show(opts)
	local state = CountDialog.init(self._log, true)
	if state.activeSession then
		return false
	end
	if type(opts) ~= "table" or type(opts.max) ~= "number" or opts.max < 1 or type(opts.getTitle) ~= "function" then
		self._log("Warning: CountDialog:show called with invalid options.")
		return false
	end

	local maxCount = math.floor(opts.max)
	local initialCount = math.max(1, math.min(maxCount, math.floor(opts.initial or 1)))
	local countLabel = opts.countLabel or "Count:"
	local confirmText = opts.confirmText or "Confirm"
	local cancelText = opts.cancelText or "Cancel"
	local totalPoints = opts.totalPoints or maxCount
	local unitCost = opts.unitCost or 1
	local wrapTitle = opts.wrapTitle ~= false

	state.activeLog = self._log

	local uiSub = getNeoUISubsystem()
	if not uiSub then
		self._log("Warning: CountDialog could not find NeoUISubsystem.")
		return false
	end

	local alertView = getAlertView()
	if not alertView or not alertView:IsValid() then
		pcall(function()
			uiSub:ShowModuleSingular(FName(ALERT_MODULE_ID))
		end)
		alertView = getAlertView()
	end
	if not alertView or not alertView:IsValid() then
		self._log("Warning: CountDialog BPMV_JHNeoUIAlert_C instance not available.")
		return false
	end
	if not alertView.SLOT_Content or not alertView.SLOT_Content:IsValid() then
		self._log("Warning: CountDialog BPMV_JHNeoUIAlert_C SLOT_Content not valid.")
		return false
	end

	local spNote = ensureSPNoteWidget(state, alertView)
	if not spNote or not spNote:IsValid() then
		return false
	end
	bindAlertViewWeakPtr(state, alertView, spNote)

	pcall(function()
		local existing = alertView.SLOT_Content:GetContent()
		if existing and existing:IsValid() and existing:GetAddress() ~= spNote:GetAddress() then
			state.prevAlertContent = existing
		end
	end)

	pcall(function()
		spNote.ToyBox_SPNoteCurrentCount = initialCount
		spNote.ToyBox_SPNoteMaxCount = maxCount
		spNote.ToyBox_SPNoteMaxStacks = maxCount
		spNote.ToyBox_SPNoteTotalPoints = totalPoints
		spNote.ToyBox_SPNoteUnitCost = unitCost
		spNote.ToyBox_SPNoteCurrentStacks = initialCount
	end)
	pcall(function()
		if spNote.TXT_CountTip and spNote.TXT_CountTip:IsValid() then
			spNote.TXT_CountTip:SetText(FText(countLabel))
		end
		if spNote.Btn_1 and spNote.Btn_1:IsValid() then
			local label = FText(confirmText)
			spNote.Btn_1.TXT_Title = label
			spNote.Btn_1:UpdateTitle(label)
		end
		if spNote.Btn_2 and spNote.Btn_2:IsValid() then
			local label = FText(cancelText)
			spNote.Btn_2.TXT_Title = label
			spNote.Btn_2:UpdateTitle(label)
		end
		if spNote.INPUT_Count and spNote.INPUT_Count:IsValid() then
			local spin = spNote.INPUT_Count
			spin:SetMinFractionalDigits(0)
			spin:SetMaxFractionalDigits(0)
			spin:SetMinValue(1.0)
			spin:SetMaxValue(maxCount)
			spin:SetMinSliderValue(1.0)
			spin:SetMaxSliderValue(maxCount)
			spin:SetDelta(1.0)
			spin:SetAlwaysUsesDeltaSnap(true)
			spin:SetValue(initialCount)
		end
	end)

	configureTitleWrap(spNote, wrapTitle)

	local okSlot, slotErr = pcall(function()
		alertView.SLOT_Content:SetContent(spNote)
	end)
	if not okSlot then
		self._log("Warning: CountDialog failed to attach SPNote to Alert SLOT_Content:", slotErr)
		return false
	end

	state.activeSession = {
		max = maxCount,
		currentCount = initialCount,
		getTitle = opts.getTitle,
		onConfirm = opts.onConfirm,
		onCancel = opts.onCancel,
		log = self._log,
	}
	state.lastDisplayedCount = initialCount
	state.lastDisplayedTitle = ""

	pcall(function()
		uiSub:ShowModuleSingular(FName(ALERT_MODULE_ID))
	end)
	pcall(function()
		spNote:EVT_AlertModuleShow()
	end)
	syncSPNoteInputModeAndLayers(spNote, wrapTitle)
	updateDialogPreview(state, initialCount)
	startDialogPoll(state)
	return true
end

-- endregion: CountDialog

local M = {}

local PLAYER_NPC_ID = Utils.PLAYER_NPC_ID
local ITEM_SUBTYPE_PILL = 20 -- EItemSubType::Pill
local ACTION_TYPE_ADD_JINGMAI_POINT = 19 -- EActionType::AJingMaiPoint
local ITEM_RAND_POOL_NORMAL = 1 -- EItemRandPoolType::Normal

-- Keep conversion 1:1 for now; easy to expose later if desired.
local REFINE_RATIO = 1.0

local BTN_WIDTH = 212.0
local BTN_HEIGHT = 60.0
local BTN_RIGHT_X = 1360.0 -- 15 px left of JHCommon_BlockContainer_1 (1863 - 488 = 1375)
local BTN_TOP_Y = 928.0 -- aligned with VE_MeridianPoint (Top = 933, H = 46)

local MERIDIAN_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Prime/meridian/BPMV_PrimeMeridian.BPMV_PrimeMeridian_C"
local MERIDIAN_VIEW_RENDER_FUNC = MERIDIAN_VIEW_CLASS_PATH .. ":EVT_RenderView"
local MERIDIAN_VIEW_VISUAL_SHOW_FUNC = MERIDIAN_VIEW_CLASS_PATH .. ":EVT_VisualShow"

local COMMON_BTN_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Shared/Common/Btns/JHCommon_Btn.JHCommon_Btn_C"
local COMMON_BTN_CLICK_FUNC = COMMON_BTN_CLASS_PATH
	.. ":BndEvt__JHCommon_Btn_BTN_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
local COMMON_BTN_GAMEPAD_FUNC = COMMON_BTN_CLASS_PATH
	.. ":BndEvt__JHCommon_Btn_JHGPCBtn_K2Node_ComponentBoundEvent_2_JHNeoUIGamepadConfirmButtonClicked__DelegateSignature"

local VIEW_CLASS_NAME = "BPMV_PrimeMeridian_C"
local VM_CLASS_NAME = "JHNeoUIMeridianVM"
local NPC_ID_PROP_NAME = "ToyBox_MeridianNPCId"
local NPC_ID_FIELD_OFFSET = 0x150 -- UJHNeoUIMeridianVM active NPCId (v1.24.32: 0x1410b46ba)

---@class ToyBoxMeridianPill
---@field id integer
---@field value integer
---@field name string

---@param log ToyBoxLog
local function registerMeridianProps(log)
	local ok, err = pcall(function()
		RegisterCustomProperty({
			["Name"] = NPC_ID_PROP_NAME,
			["Type"] = PropertyTypes.IntProperty,
			["BelongsToClass"] = "/Script/JH.JHNeoUIMeridianVM",
			["OffsetInternal"] = NPC_ID_FIELD_OFFSET,
		})
	end)
	if not ok then
		log("Warning: failed to register", NPC_ID_PROP_NAME, "-", err)
	end
end

---@param log ToyBoxLog
---@return ToyBoxMeridianPill[]
local function loadMeridianPills(log)
	local itemResMgr = ObjectCache.get("ItemResManager") --[[@as UItemResManager?]]
	if not itemResMgr or not itemResMgr:IsValid() then
		log("Warning: ItemResManager not found.")
		return {}
	end
	local dt = itemResMgr.ItemDataTable
	if not dt or not dt:IsValid() then
		log("Warning: ItemDataTable not found.")
		return {}
	end

	---@type table<integer, ToyBoxMeridianPill>
	local byValue = {}
	local ok, err = pcall(function()
		dt:ForEachRow(function(_, rawRowData)
			if not rawRowData then
				return
			end
			local rowData = rawRowData --[[@as FItemInfoSetting]]
			if tonumber(rowData.ItemType) ~= ITEM_SUBTYPE_PILL then
				return
			end
			if not rowData.bCanStack then
				return
			end
			local id = tonumber(rowData.ID)
			if not id then
				return
			end
			local actions = rowData.Actions
			if not actions then
				return
			end
			local totalVal = 0
			local hasJingMai = false
			for i = 1, #actions do
				local act = actions[i]
				if act and tonumber(act.Type) == ACTION_TYPE_ADD_JINGMAI_POINT then
					local num = tonumber(act.Num) or 0
					if num > 0 then
						hasJingMai = true
						totalVal = totalVal + math.floor(num + 0.5)
					end
				end
			end
			if not hasJingMai or totalVal <= 0 then
				return
			end
			local existing = byValue[totalVal]
			if not existing or id < existing.id then
				local name = toLuaString(rowData.Name)
				if name == "" then
					name = tostring(totalVal) .. " MP Pill"
				end
				byValue[totalVal] = { id = id, value = totalVal, name = name }
			end
		end)
	end)
	if not ok then
		log("Warning: failed to scan ItemDataTable for meridian pills:", err)
		return {}
	end

	---@type ToyBoxMeridianPill[]
	local pills = {}
	for _, pill in pairs(byValue) do
		pills[#pills + 1] = pill
	end
	table.sort(pills, function(a, b)
		return a.value > b.value
	end)
	if #pills > 0 then
		local parts = {}
		for i = 1, #pills do
			parts[i] = string.format("%d=%s(%d)", pills[i].value, pills[i].name, pills[i].id)
		end
		log("Loaded meridian pill denominations:", table.concat(parts, ", "))
	else
		log("Warning: no meridian pills found in ItemDataTable.")
	end
	return pills
end

---@param totalPoints integer
---@param pills ToyBoxMeridianPill[]
---@return { pill: ToyBoxMeridianPill, qty: integer }[] breakdown, integer actualPoints
local function computePillBreakdown(totalPoints, pills)
	local remaining = totalPoints
	local actual = 0
	---@type { pill: ToyBoxMeridianPill, qty: integer }[]
	local breakdown = {}
	for i = 1, #pills do
		local pill = pills[i]
		if remaining >= pill.value then
			local qty = math.floor(remaining / pill.value)
			if qty > 0 then
				breakdown[#breakdown + 1] = { pill = pill, qty = qty }
				local spent = qty * pill.value
				remaining = remaining - spent
				actual = actual + spent
			end
		end
	end
	return breakdown, actual
end

---@param breakdown { pill: ToyBoxMeridianPill, qty: integer }[]
---@return string
local function formatBreakdown(breakdown)
	if #breakdown == 0 then
		return "None"
	end
	local parts = {}
	for i = 1, #breakdown do
		parts[i] = string.format("%dx %s", breakdown[i].qty, breakdown[i].pill.name)
	end
	return table.concat(parts, ", ")
end

---@param requestedCost integer
---@param pills ToyBoxMeridianPill[]
---@return integer
local function resolveClosestPillCost(requestedCost, pills)
	local bestVal = pills[1].value
	local bestDiff = math.abs(requestedCost - bestVal)
	for i = 2, #pills do
		local val = pills[i].value
		local diff = math.abs(requestedCost - val)
		if diff < bestDiff or (diff == bestDiff and val < bestVal) then
			bestVal = val
			bestDiff = diff
		end
	end
	return bestVal
end

---@param vm UJHNeoUIMeridianVM?
---@return integer
local function getActiveNpcId(vm)
	if vm and vm:IsValid() then
		local ok, npcId = pcall(function()
			return (vm --[[@as ToyBox_MeridianVM]]).ToyBox_MeridianNPCId
		end)
		if ok and type(npcId) == "number" and npcId >= 0 then
			return npcId
		end
	end
	return PLAYER_NPC_ID
end

---@param view ToyBox_MeridianView?
---@return UJHNeoUIMeridianVM?
local function getMeridianVM(view)
	if view and view:IsValid() then
		local ok, foundVm = pcall(function()
			return view:GetNeoUIVM()
		end)
		if ok and foundVm and foundVm:IsValid() then
			return foundVm --[[@as UJHNeoUIMeridianVM]]
		end
	end
	return ObjectCache.get(VM_CLASS_NAME) --[[@as UJHNeoUIMeridianVM?]]
end

---@param view ToyBox_MeridianView?
---@return UCanvasPanel?
local function getRootCanvas(view)
	if not view or not view:IsValid() then
		return nil
	end
	local ok, canvas = pcall(function()
		return view.PureBackground
	end)
	if ok and canvas and canvas:IsValid() then
		return canvas
	end
	local okFallback, fb = pcall(function()
		local btn = view.BTN_ResetMeridian2
		if btn and btn:IsValid() then
			return btn:GetParent()
		end
		return nil
	end)
	if okFallback and fb and fb:IsValid() then
		return fb --[[@as UCanvasPanel]]
	end
	return nil
end

---@param npcId integer
---@return integer
local function getMeridianPoints(npcId)
	local npcMgr = ObjectCache.get("NPCManager") --[[@as UNPCManager?]]
	if npcMgr then
		local ok, pts = pcall(function()
			return npcMgr:GetJingMaiPoint(npcId)
		end)
		if ok and type(pts) == "number" then
			return pts
		end
	end
	local info = getTeamInfoById(npcId)
	if info then
		local ok, pts = pcall(function()
			return info.JingMaiPoint
		end)
		if ok and type(pts) == "number" then
			return pts
		end
	end
	return 0
end

---@param log ToyBoxLog
---@param refineCost integer
function M.enable(log, refineCost)
	registerMeridianProps(log)
	CountDialog.init(log)

	local countDialog = CountDialog.new(log)
	---@type ToyBoxMeridianPill[]?
	local cachedPills = nil
	---@type integer?
	local resolvedCost = nil
	---@type UJHCommon_Btn_C?
	local refineBtn = nil
	local hookedBtnFuncs = false
	local hookedViewFuncs = false

	---@return ToyBoxMeridianPill[]
	local function getPills()
		if not cachedPills or #cachedPills == 0 then
			cachedPills = loadMeridianPills(log)
		end
		return cachedPills
	end

	---@return integer
	local function getEffectiveCost()
		if resolvedCost ~= nil then
			return resolvedCost
		end
		local pills = getPills()
		if #pills == 0 then
			return refineCost
		end
		resolvedCost = resolveClosestPillCost(refineCost, pills)
		if resolvedCost ~= refineCost then
			log(
				string.format(
					"Adjusted meridianRefineCost from %d to nearest pill denomination (%d).",
					refineCost,
					resolvedCost
				)
			)
		end
		return resolvedCost
	end

	local function updateRefineButtonState()
		if not refineBtn or not refineBtn:IsValid() then
			return
		end
		local view = ObjectCache.get(VIEW_CLASS_NAME) --[[@as ToyBox_MeridianView?]]
		local vm = getMeridianVM(view)
		local npcId = getActiveNpcId(vm)
		local pts = getMeridianPoints(npcId)
		local cost = getEffectiveCost()
		pcall(function()
			if pts >= cost then
				refineBtn:GotoNormalStatus()
			else
				refineBtn:GotoDisableStatus()
			end
		end)
	end

	---@param npcId integer
	---@param count integer
	local function applyMeridianRefine(npcId, count)
		local cost = getEffectiveCost()
		local currentMP = getMeridianPoints(npcId)
		local desiredPoints = math.floor(count * cost * REFINE_RATIO)
		local clampedPoints = math.min(currentMP, desiredPoints)
		local breakdown, actualPoints = computePillBreakdown(clampedPoints, getPills())
		if actualPoints <= 0 or #breakdown == 0 then
			log("Warning: no meridian pills can be created for", clampedPoints, "points.")
			return
		end

		local npcFuncLib = ObjectCache.getStatic("/Script/JH.Default__NPCFuncLib") --[[@as UNPCFuncLib?]]
		local itemMgr = ObjectCache.get("ItemManager") --[[@as UItemManager?]]
		if not npcFuncLib or not itemMgr then
			log("Warning: NPCFuncLib or ItemManager unavailable during meridian refine.")
			return
		end

		local okDeduct, deductErr = pcall(function()
			npcFuncLib:AddJingMaiPoint(npcId, -actualPoints, false)
		end)
		if not okDeduct then
			log("Warning: AddJingMaiPoint failed:", deductErr)
			return
		end

		local jhUiSub = ObjectCache.get("JHNeoUISubsystem") --[[@as UJHNeoUISubsystem?]]
		for i = 1, #breakdown do
			local entry = breakdown[i]
			local okAdd, addErr = pcall(function()
				itemMgr:AddItem(entry.pill.id, entry.qty, ITEM_RAND_POOL_NORMAL, false)
			end)
			if okAdd then
				if jhUiSub and jhUiSub:IsValid() then
					pcall(function()
						jhUiSub:ShowItemAcquirementMsg(entry.pill.id, entry.qty)
					end)
				end
			else
				log("Warning: AddItem failed for item", entry.pill.id, "-", addErr)
			end
		end

		local view = ObjectCache.get(VIEW_CLASS_NAME) --[[@as ToyBox_MeridianView?]]
		local vm = getMeridianVM(view)
		if vm and vm:IsValid() then
			pcall(function()
				vm:NotifyUpdateModule()
			end)
		end
		updateRefineButtonState()

		log(string.format("Meridian refine (NPCId=%d): -%d MP -> %s.", npcId, actualPoints, formatBreakdown(breakdown)))
	end

	local function openRefineDialog()
		local view = ObjectCache.get(VIEW_CLASS_NAME) --[[@as ToyBox_MeridianView?]]
		if not view or not view:IsValid() then
			return
		end
		local vm = getMeridianVM(view)
		local npcId = getActiveNpcId(vm)
		local currentMP = getMeridianPoints(npcId)
		local cost = getEffectiveCost()
		local maxStacks = math.floor(currentMP / cost)
		if maxStacks < 1 then
			log(string.format("Meridian refine: not enough MP (%d < %d).", currentMP, cost))
			return
		end
		if #getPills() == 0 then
			return
		end

		countDialog:show({
			max = maxStacks,
			initial = 1,
			countLabel = Locale.get("MeridianStacks"),
			confirmText = Locale.get("Confirm"),
			cancelText = Locale.get("Cancel"),
			totalPoints = currentMP,
			unitCost = cost,
			getTitle = function(count)
				local totalPoints = math.floor(count * cost * REFINE_RATIO)
				local _, actualPoints = computePillBreakdown(totalPoints, getPills())
				return Locale.format("MeridianRefineTitle", actualPoints)
			end,
			onConfirm = function(count)
				applyMeridianRefine(npcId, count)
			end,
		})
	end

	---@param context RemoteUnrealParam<UJHCommon_Btn_C>
	local function onRefineBtnClicked(context)
		if not refineBtn or not refineBtn:IsValid() then
			return
		end
		local clicked = context and context:get()
		if not clicked or not clicked:IsValid() or clicked:GetAddress() ~= refineBtn:GetAddress() then
			return
		end
		ExecuteInGameThread(openRefineDialog)
	end

	local function ensureButtonHooks()
		if hookedBtnFuncs then
			return
		end
		local ok1 = safeRegisterHook(COMMON_BTN_CLICK_FUNC, onRefineBtnClicked, nil, log)
		local ok2 = safeRegisterHook(COMMON_BTN_GAMEPAD_FUNC, onRefineBtnClicked, nil, log)
		if ok1 or ok2 then
			hookedBtnFuncs = true
		end
	end

	---@param viewArg ToyBox_MeridianView?
	local function ensureRefineButton(viewArg)
		local view = (viewArg and viewArg:IsValid() and viewArg or ObjectCache.get(VIEW_CLASS_NAME)) --[[@as ToyBox_MeridianView?]]
		if not view or not view:IsValid() then
			return
		end
		ObjectCache.set(VIEW_CLASS_NAME, view)

		local parentCanvas = getRootCanvas(view)
		if not parentCanvas or not parentCanvas:IsValid() then
			log("Warning: BPMV_PrimeMeridian PureBackground not found (skipping Refine Pills button).")
			return
		end

		if refineBtn and refineBtn:IsValid() then
			local parentOk, isSameParent = pcall(function()
				local existingParent = refineBtn:GetParent()
				return existingParent
					and existingParent:IsValid()
					and existingParent:GetAddress() == parentCanvas:GetAddress()
			end)
			if parentOk and isSameParent then
				pcall(function()
					local label = FText(Locale.get("RefinePills"))
					refineBtn.TXT_Title = label
					refineBtn:UpdateTitle(label)
				end)
				updateRefineButtonState()
				return
			end
			refineBtn = nil
		end

		local btnClass = StaticFindObject(COMMON_BTN_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
		if not btnClass or not btnClass:IsValid() then
			pcall(function()
				btnClass = LoadAsset(COMMON_BTN_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
			end)
		end
		if not btnClass or not btnClass:IsValid() then
			log("Warning: could not find JHCommon_Btn_C class.")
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
			if not pc or not pc:IsValid() then
				error("PlayerController not valid")
			end

			local btn = wbl:Create(view, btnClass, pc) --[[@as UJHCommon_Btn_C]]
			if not btn or not btn:IsValid() then
				error("WidgetBlueprintLibrary:Create returned invalid button")
			end

			local label = FText(Locale.get("RefinePills"))
			btn.TXT_Title = label
			btn:UpdateTitle(label)

			local slot = parentCanvas:AddChildToCanvas(btn) --[[@as UCanvasPanelSlot?]]
			if slot and slot:IsValid() then
				slot:SetAutoSize(false)
				slot:SetAnchors({ Minimum = { X = 0.0, Y = 0.0 }, Maximum = { X = 0.0, Y = 0.0 } })
				slot:SetAlignment({ X = 1.0, Y = 0.0 })
				slot:SetPosition({ X = BTN_RIGHT_X, Y = BTN_TOP_Y })
				slot:SetSize({ X = BTN_WIDTH, Y = BTN_HEIGHT })
				slot:SetZOrder(10)
			end

			-- Re-apply title after AddChildToCanvas in case Construct reset TXT_Title.
			btn.TXT_Title = label
			btn:UpdateTitle(label)
			if btn.txt and btn.txt:IsValid() then
				btn.txt:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
			end

			refineBtn = btn
			ensureButtonHooks()
			updateRefineButtonState()
			log(string.format("Added Refine Pills button to Meridian pane (cost=%d/stack).", refineCost))
		end)
		if not ok then
			log("Warning: failed to create Refine Pills button:", err)
		end
	end

	local function ensureViewHooks()
		if hookedViewFuncs then
			return
		end
		local renderObj = StaticFindObject(MERIDIAN_VIEW_RENDER_FUNC)
		local showObj = StaticFindObject(MERIDIAN_VIEW_VISUAL_SHOW_FUNC)
		if (not renderObj or not renderObj:IsValid()) and (not showObj or not showObj:IsValid()) then
			return
		end
		-- Non-/Script/ Blueprint hooks: UE4SS runs arg 2 as post-hook and ignores arg 3.
		local ok1 = renderObj
			and renderObj:IsValid()
			and safeRegisterHook(MERIDIAN_VIEW_RENDER_FUNC, function(context)
				local selfObj = context and context:get() --[[@as ToyBox_MeridianView?]]
				ExecuteInGameThread(function()
					ensureRefineButton(selfObj)
				end)
			end, nil, log)
		local ok2 = showObj
			and showObj:IsValid()
			and safeRegisterHook(MERIDIAN_VIEW_VISUAL_SHOW_FUNC, function(context)
				local selfObj = context and context:get() --[[@as ToyBox_MeridianView?]]
				ExecuteInGameThread(function()
					ensureRefineButton(selfObj)
				end)
			end, nil, log)
		if ok1 or ok2 then
			hookedViewFuncs = true
		end
	end

	-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
	---@param obj ToyBox_MeridianView
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject("/Script/JH.JHNeoUIMeridianView", function(obj)
		ObjectCache.set(VIEW_CLASS_NAME, obj)
		ExecuteInGameThread(function()
			ensureViewHooks()
		end)
		ExecuteInGameThreadWithDelay(100, function()
			ensureViewHooks()
			ensureRefineButton(obj)
		end)
	end)

	---@param obj ToyBox_MeridianView
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject(MERIDIAN_VIEW_CLASS_PATH, function(obj)
		ObjectCache.set(VIEW_CLASS_NAME, obj)
		ExecuteInGameThread(function()
			ensureViewHooks()
		end)
		ExecuteInGameThreadWithDelay(100, function()
			ensureViewHooks()
			ensureRefineButton(obj)
		end)
	end)

	ensureViewHooks()
	log(string.format("Registered meridian refine hooks (cost=%d/stack).", refineCost))
end

return M
