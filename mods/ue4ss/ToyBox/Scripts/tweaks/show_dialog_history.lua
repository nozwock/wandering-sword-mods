local objectCache = require("object_cache")
local utils = require("utils")
local safeRegisterHook = utils.safeRegisterHook
local toLuaString = utils.toLuaString
local normalizeNewlines = utils.normalizeNewlines

local M = {}

local DIALOG_MAIN_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Dialog/BPVE_DialogModuleMain.BPVE_DialogModuleMain_C"
local DIALOG_MAIN_RENDER_VIEW_FN = DIALOG_MAIN_CLASS_PATH .. ":EVT_RenderView"
local DIALOG_MAIN_SHOW_DATA_FN = DIALOG_MAIN_CLASS_PATH .. ":EVT_ShowMainData"
local DIALOG_NARRATION_SHOW_DATA_FN =
	"/Game/JH/JHNeoUI/Modules/Dialog/BPVE_DialogModule_Narration.BPVE_DialogModule_Narration_C:EVT_ShowMainData"
local SHOW_MODULE_SINGULAR_FN = "/Script/NeoUI.NeoUISubsystem:ShowModuleSingular"
local HIDE_MODULE_SINGULAR_FN = "/Script/NeoUI.NeoUISubsystem:HideModuleSingular"
local PLAYER_CONTROLLER_ESCAPE_FN = "/Script/JH.JHPlayerController:Escape"
local SKIP_CG_START_ANIM_FN = "/Game/JH/UI/Common/UWBP_SkipCG.UWBP_SkipCG_C:EVT_StartLongPressAnim"
local SKIP_CG_CONSOLE_START_ANIM_FN = "/Game/JH/UI/Common/UWBPC_SkipCG.UWBPC_SkipCG_C:EVT_StartLongPressAnim"
local DIALOG_HISTORY_VIEW_CLASS = "JHNeoUIDialogHistoryView"
local UI_MANAGER_CLASS = "UIManager"
local BUTTON_GAP_Y = 8.0
local SLATE_VISIBILITY_COLLAPSED = 1
local SLATE_VISIBILITY_HIDDEN = 2

-- The game pushes every line of a dialog group into history up front via OpenDialogAction
-- (v1.24.32: 0x140fea1c0) / OpenNarrationAction (v1.24.32: 0x140fea626) before starting the
-- dialog group, so opening Memories mid-group spoils upcoming unseen lines. The backing history
-- container (a native ring buffer inside UJHNeoUIDialogHistoryVM) isn't reflected to Lua, so
-- trimDialogHistoryView trims the rendered TXT_Main text on open instead.
--
-- Approaches that didn't work:
--   - Hooking /Script/JH.DialogModuleVM:StartShowDialog: C++ calls StartShowDialog
--     (v1.24.32: 0x141055020) directly from 0x140ff340f (native-to-native), bypassing
--     ProcessEvent, so UE4SS never fires.
--   - Hooking /Script/NeoUI.NeoUIUniversalModuleViewBase:EVT_VisualShow: BPMV_DialogHistory has
--     no override for it, so UE4SS's script hook never fires (tested in-game on v1.24.32).
--   - String-matching vm.Contents[i].Text against TXT_Main: Contents stores raw prefixed text
--     (e.g. "1 - 宇文逸 $@$...") before placeholder/speaker formatting (v1.24.32: 0x141253ca0).
--
-- Instead, track group changes and line advances via EVT_ShowMainData (v1.24.32: 0x14127ec20,
-- called via ProcessEvent exclusively from the two ShowLine paths: 0x14105304c regular and
-- 0x141053628 narration) and strip unseen trailing "<Y>...</>\n...\n" blocks when Memories opens.

---@param a string[]
---@param b string[]
---@return boolean
local function sameStringArray(a, b)
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

---@param text string
---@param count integer
---@return string?
local function stripTrailingEntries(text, count)
	local s = normalizeNewlines(text)
	for _ = 1, count do
		-- Entries are formatted as "<Y>%s</>\n%s\n" (Default/Narration).
		local cutPos
		local searchEnd = #s
		while searchEnd > 0 do
			local tagPos = s:sub(1, searchEnd):match(".*()<Y>")
			if not tagPos then
				return nil
			end
			local headerEnd = s:find("\n", tagPos, true)
			if
				(tagPos == 1 or s:sub(tagPos - 1, tagPos - 1) == "\n")
				and headerEnd
				and s:sub(headerEnd - 3, headerEnd - 1) == "</>"
			then
				cutPos = tagPos - 1
				break
			end
			searchEnd = tagPos - 1
		end
		if not cutPos then
			return nil
		end
		s = s:sub(1, cutPos)
	end
	return s
end

---@param view UBPVE_DialogModuleMain_C
---@param container UNeoUICanvasPanelBase
local function ensureOnScreenPosition(view, container)
	local slot = container.Slot
	if not slot or not slot:IsValid() or not slot:IsA("/Script/UMG.CanvasPanelSlot") then
		return
	end
	---@cast slot UCanvasPanelSlot
	local pos = slot:GetPosition() --[[@as FVector2D]]
	-- In BPVE_DialogModuleMain.uasset, CT_GotoDH is anchored at bottom-left (0, 1)
	-- with Top = +1000.0 (parked off the bottom of the screen).
	if pos.Y <= 0 then
		return
	end
	local autoPlay = view.CT_AutoPlay
	if not autoPlay or not autoPlay:IsValid() then
		return
	end
	local autoSlot = autoPlay.Slot
	if not autoSlot or not autoSlot:IsValid() or not autoSlot:IsA("/Script/UMG.CanvasPanelSlot") then
		return
	end
	---@cast autoSlot UCanvasPanelSlot
	local autoPos = autoSlot:GetPosition() --[[@as FVector2D]]
	local size = slot:GetSize() --[[@as FVector2D]]
	slot:SetPosition({ X = autoPos.X, Y = autoPos.Y - size.Y - BUTTON_GAP_Y })
end

---@param log ToyBoxLog
function M.enable(log)
	local hookedRender = false
	local hookedMainData = false
	local hookedNarrationData = false
	local hookedSkipCG = false
	local hookedSkipCGConsole = false
	local groupActive = false
	---@type string[]
	local lastGroupTexts = {}
	local currentLineIndex = 0
	---@type integer?
	local savedSkipVisibility = nil

	---@return USkipCGWidget?
	local function getSkipCGWidget()
		local uiManager = objectCache.get(UI_MANAGER_CLASS) --[[@as UUIManager?]]
		if not uiManager or not uiManager:IsValid() then
			return nil
		end
		local ok, widget = pcall(function()
			return uiManager:GetSkipCGWidget() --[[@as USkipCGWidget?]]
		end)
		if ok and widget and widget:IsValid() then
			return widget
		end
		return nil
	end

	---@return boolean
	local function isDialogHistoryOpen()
		local historyView = objectCache.get(DIALOG_HISTORY_VIEW_CLASS) --[[@as UJHNeoUIDialogHistoryView?]]
		if not historyView or not historyView:IsValid() then
			return false
		end
		local ok, open = pcall(function()
			if not historyView:IsVisible() then
				return false
			end
			if historyView:IsInViewport() then
				return true
			end
			local parent = historyView:GetParent()
			return parent ~= nil and parent:IsValid()
		end)
		return ok and open == true
	end

	local function restoreSkipCG()
		if savedSkipVisibility == nil then
			return
		end
		local visToRestore = savedSkipVisibility
		savedSkipVisibility = nil
		local skipWidget = getSkipCGWidget()
		if not skipWidget then
			return
		end
		local ok, err = pcall(function()
			skipWidget:SetVisibility(visToRestore)
		end)
		if not ok then
			log("Warning: failed to restore SkipCG widget visibility:", err)
		end
	end

	local function restoreSkipCGIfClosed()
		if savedSkipVisibility ~= nil and not isDialogHistoryOpen() then
			restoreSkipCG()
		end
	end

	-- Unlike CT_AutoPlay (inside BPVE_DialogModuleMain, below BPMV_DialogHistory), SkipCGWidget
	-- lives on UUIManager at a higher Z-order, so it renders over Memories. Any key press raises
	-- its RenderOpacity back to 1.0 (v1.24.32: 0x14125e850), guarded only by IsVisible(), so
	-- collapse Visibility while Memories is open instead of zeroing opacity. Both keyboard
	-- (v1.24.32: 0x1411344f5) and gamepad (v1.24.32: 0x14113a344) hold-to-skip invoke
	-- EVT_StartLongPressAnim via ProcessEvent, which we stop immediately while open.
	---@param skipWidget USkipCGWidget?
	local function suppressSkipCG(skipWidget)
		skipWidget = skipWidget or getSkipCGWidget()
		if not skipWidget or not skipWidget:IsValid() then
			return
		end
		local ok, err = pcall(function()
			if savedSkipVisibility == nil then
				local vis = skipWidget:GetVisibility() --[[@as integer]]
				if vis ~= SLATE_VISIBILITY_COLLAPSED and vis ~= SLATE_VISIBILITY_HIDDEN then
					savedSkipVisibility = vis
				end
			end
			skipWidget:EVT_StopLongPressAnim()
			if savedSkipVisibility ~= nil then
				skipWidget:SetVisibility(SLATE_VISIBILITY_COLLAPSED)
			end
		end)
		if not ok then
			log("Warning: failed to hide SkipCG widget while DialogHistory is open:", err)
		end
	end

	---@param Context RemoteUnrealParam<USkipCGWidget>
	local function onStartLongPressAnimPost(Context)
		local skipWidget = Context:get()
		if not skipWidget or not skipWidget:IsValid() then
			return
		end
		if isDialogHistoryOpen() then
			suppressSkipCG(skipWidget)
		elseif savedSkipVisibility ~= nil then
			restoreSkipCG()
		end
	end

	---@return boolean
	local function tryHookSkipCG()
		if not hookedSkipCG then
			local fn = StaticFindObject(SKIP_CG_START_ANIM_FN)
			if fn and fn:IsValid() then
				if safeRegisterHook(SKIP_CG_START_ANIM_FN, onStartLongPressAnimPost, nil, log) then
					hookedSkipCG = true
				end
			end
		end
		if not hookedSkipCGConsole then
			local fn = StaticFindObject(SKIP_CG_CONSOLE_START_ANIM_FN)
			if fn and fn:IsValid() then
				if safeRegisterHook(SKIP_CG_CONSOLE_START_ANIM_FN, onStartLongPressAnimPost, nil, log) then
					hookedSkipCGConsole = true
				end
			end
		end
		return hookedSkipCG and hookedSkipCGConsole
	end

	---@param Context RemoteUnrealParam<UBPVE_DialogModuleMain_C>
	local function onRenderViewPost(Context)
		local view = Context:get()
		if not view or not view:IsValid() then
			return
		end
		local container = view.CT_GotoDH
		if not container or not container:IsValid() then
			return
		end
		local ok, err = pcall(function()
			container:SetVisual_AsContainer(true)
			ensureOnScreenPosition(view, container)
		end)
		if not ok then
			log("Warning: failed to show dialog Memories button:", err)
		end
	end

	---@param Context RemoteUnrealParam<UBPVE_DialogModuleMain_C>
	local function onShowMainDataPost(Context)
		restoreSkipCGIfClosed()
		local view = Context:get()
		if not view or not view:IsValid() then
			return
		end
		local ok, err = pcall(function()
			local vm = view:GetOwnerVM_Unsafe() --[[@as UDialogModuleVM?]]
			if not vm or not vm:IsValid() then
				return
			end
			local contents = vm.Contents
			if not contents then
				groupActive = false
				lastGroupTexts = {}
				currentLineIndex = 0
				return
			end
			local count = contents:GetArrayNum()
			---@type string[]
			local texts = {}
			for i = 1, count do
				texts[i] = toLuaString(contents[i].Text)
			end
			if count == 0 then
				groupActive = false
				lastGroupTexts = {}
				currentLineIndex = 0
			elseif sameStringArray(texts, lastGroupTexts) then
				currentLineIndex = math.min(currentLineIndex + 1, count)
			else
				groupActive = true
				lastGroupTexts = texts
				currentLineIndex = 1
			end
		end)
		if not ok then
			log("Warning: failed to track dialog line progress:", err)
		end
	end

	local function trimDialogHistoryView()
		local groupCount = #lastGroupTexts
		if not groupActive or currentLineIndex >= groupCount then
			return
		end
		local unseenCount = groupCount - currentLineIndex
		local historyView = objectCache.get(DIALOG_HISTORY_VIEW_CLASS) --[[@as UJHNeoUIDialogHistoryView?]]
		if not historyView or not historyView:IsValid() then
			log("Warning: DialogHistory view not found; could not trim", unseenCount, "unseen lines.")
			return
		end
		local txtMain = historyView.TXT_Main
		if not txtMain or not txtMain:IsValid() then
			log("Warning: DialogHistory TXT_Main not found; could not trim", unseenCount, "unseen lines.")
			return
		end
		local ok, err = pcall(function()
			local fullText = toLuaString(txtMain:GetText())
			local trimmed = stripTrailingEntries(fullText, unseenCount)
			if trimmed then
				txtMain:SetText(FText(trimmed))
				local sbMain = historyView.SB_Main
				if sbMain and sbMain:IsValid() then
					sbMain:ScrollToEnd()
				end
			else
				log("Warning: failed to match", unseenCount, "trailing entries in DialogHistory text.")
			end
		end)
		if not ok then
			log("Warning: failed to trim unseen dialog history lines:", err)
		end
	end

	---@return boolean
	local function tryHook()
		if not hookedRender then
			local fn = StaticFindObject(DIALOG_MAIN_RENDER_VIEW_FN)
			if fn and fn:IsValid() then
				-- For non-/Script/ Blueprint functions, RegisterHook runs arg 2 as post-hook and ignores arg 3.
				if safeRegisterHook(DIALOG_MAIN_RENDER_VIEW_FN, onRenderViewPost, nil, log) then
					hookedRender = true
				end
			end
		end
		if not hookedMainData then
			local fn = StaticFindObject(DIALOG_MAIN_SHOW_DATA_FN)
			if fn and fn:IsValid() then
				if safeRegisterHook(DIALOG_MAIN_SHOW_DATA_FN, onShowMainDataPost, nil, log) then
					hookedMainData = true
				end
			end
		end
		if not hookedNarrationData then
			local fn = StaticFindObject(DIALOG_NARRATION_SHOW_DATA_FN)
			if fn and fn:IsValid() then
				if safeRegisterHook(DIALOG_NARRATION_SHOW_DATA_FN, onShowMainDataPost, nil, log) then
					hookedNarrationData = true
				end
			end
		end
		return hookedRender and hookedMainData and hookedNarrationData
	end

	if not tryHook() then
		-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
		---@param _ UDialogModuleMainVE
		---@diagnostic disable-next-line: redundant-parameter
		NotifyOnNewObject("/Script/JH.DialogModuleMainVE", function(_)
			---@diagnostic disable-next-line: redundant-return-value
			return tryHook()
		end)
	end

	if not tryHookSkipCG() then
		---@param _ USkipCGWidget
		---@diagnostic disable-next-line: redundant-parameter
		NotifyOnNewObject("/Script/JH.SkipCGWidget", function(_)
			---@diagnostic disable-next-line: redundant-return-value
			return tryHookSkipCG()
		end)
	end

	local pendingTrim = false
	local pendingRestoreSkipCG = false
	-- Note: UE4SS native /Script/ post-hooks receive the return value (here a UObject*) instead of
	-- input params, so capture ModuleID in the pre-hook and trim after ShowModuleSingular returns.
	-- (Gamepad shortcut calls v1.24.32: 0x1413c9b70 directly in C++, bypassing ShowModuleSingular.)
	safeRegisterHook(SHOW_MODULE_SINGULAR_FN, function(_, ModuleIDParam)
		local moduleId = toLuaString(ModuleIDParam:get())
		pendingTrim = (moduleId == "DialogHistory")
	end, function()
		if pendingTrim then
			pendingTrim = false
			trimDialogHistoryView()
			tryHookSkipCG()
			suppressSkipCG()
		end
	end, log)

	safeRegisterHook(HIDE_MODULE_SINGULAR_FN, function(_, ModuleIDParam)
		local moduleId = toLuaString(ModuleIDParam:get())
		pendingRestoreSkipCG = (moduleId == "DialogHistory")
	end, function()
		if pendingRestoreSkipCG then
			pendingRestoreSkipCG = false
			restoreSkipCG()
		end
	end, log)

	safeRegisterHook(PLAYER_CONTROLLER_ESCAPE_FN, function() end, function()
		restoreSkipCGIfClosed()
	end, log)

	log("Initialized always show dialog history tweak.")
end

return M
