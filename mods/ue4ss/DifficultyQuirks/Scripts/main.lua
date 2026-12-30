local EXTREME_DIFFICULTY_MODE = 4
local MIN_TOGGLEABLE_QUIRK_ID = 1
local MAX_TOGGLEABLE_QUIRK_ID = 8
local OVERCOMER_ID = 9
local APEX_CHALLENGER_ID = 10
local GRID_COLUMNS = 2

local ACTIVE_OPACITY = 1.0
local INACTIVE_OPACITY = 0.38

local EDB_TABLE_PATH = "/Game/JH/Tables/ExtraDifficultyBuff.ExtraDifficultyBuff"
local EDB_PANEL_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/EDB/BPMV_EDBPanel.BPMV_EDBPanel_C"
local EDB_CELL_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/EDB/BPVE_EDBCell.BPVE_EDBCell_C"
local HUD_LOW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/HUD_Low/BPMV_HUDLow.BPMV_HUDLow_C"
local CONFIG_OTHERS_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/others/BPMV_JHConfigOthers.BPMV_JHConfigOthers_C"

local EDB_SHOW_AT_HUD_FN = EDB_PANEL_CLASS_PATH .. ":EVT_ShowAtHUD"
local EDB_SHOW_AT_ARENA_FN = EDB_PANEL_CLASS_PATH .. ":EVT_ShowAtArena"
local EDB_MOUSE_DOWN_FN = EDB_PANEL_CLASS_PATH .. ":OnMouseButtonDown_0"
local EDB_CELL_TOOLTIP_FN = EDB_CELL_CLASS_PATH .. ":GetToolTipWidget_0"
local HUD_LOW_CONSTRUCT_FN = HUD_LOW_CLASS_PATH .. ":Construct"
local HUD_LOW_SETUP_FN = HUD_LOW_CLASS_PATH .. ":EVT_SetupHierarchy"
local CONFIG_OTHERS_CONSTRUCT_FN = CONFIG_OTHERS_CLASS_PATH .. ":Construct"
local BTN_PRESS_FN = "/Script/JH.JHNeoUIGamepadConfirmButton:HandleBtnMainPress"
local LOAD_SAVE_DATA_FN = "/Script/JH.SaveManager:LoadSaveData"
local LOAD_SLOT_FN = "/Script/JH.SaveManager:LoadSlot"

local ENeoL10NCode = {
	ZH_Hans = 0,
	ZH_Hant = 1,
	EN = 2,
}

local ESlateVisibility = {
	Visible = 0,
	Collapsed = 1,
	Hidden = 2,
	HitTestInvisible = 3,
	SelfHitTestInvisible = 4,
}

local FALLBACK_NAMES = {
	[1] = "Samsara",
	[2] = "Effortless Mastery",
	[3] = "Relentless Vigor",
	[4] = "Fortune's Bounty",
	[5] = "Blessed Craftsmanship",
	[6] = "Fated Spoils",
	[7] = "Doubled Diligence",
	[8] = "Boundless Abundance",
	[9] = "Overcomer",
	[10] = "Apex Challenger",
}

local STATUS_LABELS = {
	[ENeoL10NCode.EN] = {
		Active = "[Active — Click to disable]",
		Inactive = "[Inactive — Click to enable]",
		SettingsOnly = "[Configure in Settings -> Others]",
		PendingSync = "[Open Settings -> Others once (or save & reload) to apply in combat]",
	},
	[ENeoL10NCode.ZH_Hans] = {
		Active = "[已启用 — 点击禁用]",
		Inactive = "[未启用 — 点击启用]",
		SettingsOnly = "[请在设置 -> 其他中调整]",
		PendingSync = "[请打开一次设置 -> 其他（或存档重读）以在战斗中生效]",
	},
	[ENeoL10NCode.ZH_Hant] = {
		Active = "[已啟用 — 點擊停用]",
		Inactive = "[未啟用 — 點擊啟用]",
		SettingsOnly = "[請在設定 -> 其他中調整]",
		PendingSync = "[請開啟一次設定 -> 其他（或存檔重讀）以在戰鬥中生效]",
	},
}

local edbTable = nil
local activePanel = nil
local isHudPopupOpen = false
local isSyncingCache = false
local pendingCacheSync = false
local warnedPendingSync = false
local lastToggleQuirkId = nil
local lastToggleClock = 0
local mouseHookRegistered = false

-- Current popup cell bindings (cleared on each EVT_ShowAtHUD / EVT_ShowAtArena)
local buttonToQuirkId = {}
local cellToQuirkId = {}
local cellsByQuirkId = {}
local quirkMetaCache = {}
local textLibCache = nil

local hookFlags = {
	edbShowHud = false,
	edbShowArena = false,
	edbMouseDown = false,
	edbCellTooltip = false,
	hudConstruct = false,
	hudSetup = false,
	othersConstruct = false,
	btnPress = false,
	loadSaveData = false,
	loadSlot = false,
}

---@param message string
local function log(message)
	print("[DifficultyQuirks] " .. tostring(message) .. "\n")
end

local function unwrapParam(param)
	if type(param) == "userdata" then
		local ok, value = pcall(function()
			return param:get()
		end)
		if ok then
			return value
		end
	end
	return param
end

local function isValidObj(obj)
	if not obj then
		return false
	end
	local ok, valid = pcall(function()
		return obj:IsValid()
	end)
	return ok and valid == true
end

local function toLuaString(value)
	if value == nil then
		return ""
	end
	if type(value) == "string" then
		return value
	end
	if type(value) == "userdata" then
		local ok, str = pcall(function()
			return value:ToString()
		end)
		if ok and type(str) == "string" then
			return str
		end
	end
	return tostring(value)
end

local function getObjectKey(obj)
	if not isValidObj(obj) then
		return nil
	end
	local ok, addr = pcall(function()
		return obj:GetAddress()
	end)
	if ok and addr ~= nil then
		return addr
	end
	local okName, name = pcall(function()
		return obj:GetFullName()
	end)
	if okName and name ~= nil then
		return name
	end
	return nil
end

local function getTextLib()
	if not isValidObj(textLibCache) then
		textLibCache = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
	end
	return isValidObj(textLibCache) and textLibCache or nil
end

local function stringToText(str)
	local lib = getTextLib()
	if lib then
		local ok, txt = pcall(function()
			return lib:Conv_StringToText(str)
		end)
		if ok and txt ~= nil then
			return txt
		end
	end
	return str
end

local function getCurrentLangCode()
	local l10n = StaticFindObject("/Script/NeoUI.Default__NeoUIL10NCenter")
	if isValidObj(l10n) then
		local ok, code = pcall(function()
			return l10n:L10N_CurLanCode()
		end)
		if ok and code ~= nil then
			return code
		end
	end
	return ENeoL10NCode.EN
end

local function getStatusLabels()
	return STATUS_LABELS[getCurrentLangCode()] or STATUS_LABELS[ENeoL10NCode.EN]
end

local function getSaveManager()
	local mgr = FindFirstOf("SaveManager")
	return isValidObj(mgr) and mgr or nil
end

local function getExtraDifficultyManager()
	local mgr = FindFirstOf("JHExtraDifficultyManager")
	return isValidObj(mgr) and mgr or nil
end

local function isExtremeDifficulty()
	local saveMgr = getSaveManager()
	if not saveMgr then
		return false
	end
	local ok, mode = pcall(function()
		return saveMgr:GetDifficultyMode()
	end)
	return ok and mode == EXTREME_DIFFICULTY_MODE
end

local function getOvercomerLevel()
	local saveMgr = getSaveManager()
	if not saveMgr then
		return 0
	end
	local ok, level = pcall(function()
		return saveMgr:GetED9Level()
	end)
	if ok and type(level) == "number" then
		return level
	end
	return 0
end

local function getEdbTable()
	if isValidObj(edbTable) then
		return edbTable
	end
	local ok, asset = pcall(function()
		return StaticFindObject(EDB_TABLE_PATH)
	end)
	if ok and isValidObj(asset) then
		edbTable = asset
		return edbTable
	end
	ok, asset = pcall(function()
		return LoadAsset(EDB_TABLE_PATH)
	end)
	if ok and isValidObj(asset) then
		edbTable = asset
		return edbTable
	end
	return nil
end

local function getCanonicalIconPath(id, highlighted)
	if highlighted then
		return string.format("/Game/JH/UI/Icon/Buff/EDBuff_%02d_0.EDBuff_%02d_0", id, id)
	end
	return string.format("/Game/JH/UI/Icon/Buff/EDBuff_%02d.EDBuff_%02d", id, id)
end

-- Vanilla BPVE_EDBCell stores the package path (without ".AssetName") in "item_icon".
local function getCanonicalIconPackagePath(id)
	return string.format("/Game/JH/UI/Icon/Buff/EDBuff_%02d", id)
end

local function isValidAssetPath(s)
	return type(s) == "string" and s:sub(1, 6) == "/Game/"
end

local function getSoftObjectPathString(softPtr)
	if not softPtr then
		return ""
	end

	local ok, path = pcall(function()
		return softPtr:GetAssetPathName()
	end)
	if ok and path ~= nil then
		local s = toLuaString(path)
		if isValidAssetPath(s) then
			return s
		end
	end

	ok, path = pcall(function()
		local sop = softPtr:ToSoftObjectPath()
		if sop then
			return sop.AssetPathName
		end
		return nil
	end)
	if ok and path ~= nil then
		local s = toLuaString(path)
		if isValidAssetPath(s) then
			return s
		end
	end

	ok, path = pcall(function()
		return softPtr.ObjectPath.AssetPathName
	end)
	if ok and path ~= nil then
		local s = toLuaString(path)
		if isValidAssetPath(s) then
			return s
		end
	end

	ok, path = pcall(function()
		return softPtr:ToString()
	end)
	if ok and path ~= nil then
		local s = toLuaString(path)
		if isValidAssetPath(s) then
			return s
		end
	end

	return ""
end

local function resolveTexture(softPtr, pathHint)
	if softPtr then
		local ok, tex = pcall(function()
			return softPtr:Get()
		end)
		if ok and isValidObj(tex) then
			return tex
		end

		ok, tex = pcall(function()
			return softPtr:LoadSynchronous()
		end)
		if ok and isValidObj(tex) then
			return tex
		end
	end

	if pathHint and pathHint ~= "" then
		local ok, tex = pcall(function()
			return StaticFindObject(pathHint)
		end)
		if ok and isValidObj(tex) then
			return tex
		end
		ok, tex = pcall(function()
			return LoadAsset(pathHint)
		end)
		if ok and isValidObj(tex) then
			return tex
		end
		local pkgPath = pathHint:match("^([^%.]+)")
		if pkgPath and pkgPath ~= pathHint then
			ok, tex = pcall(function()
				return LoadAsset(pkgPath)
			end)
			if ok and isValidObj(tex) then
				return tex
			end
		end
	end

	return nil
end

local function getQuirkMeta(id)
	local cached = quirkMetaCache[id]
	local langCode = getCurrentLangCode()
	if cached and cached.langCode == langCode then
		return cached
	end

	local meta = {
		id = id,
		langCode = langCode,
		name = FALLBACK_NAMES[id] or ("Quirk " .. tostring(id)),
		desc = "",
		normalIconPath = getCanonicalIconPath(id, false),
		highlightIconPath = getCanonicalIconPath(id, false),
		tipIconPath = getCanonicalIconPackagePath(id),
		normalIcon = nil,
		highlightIcon = nil,
	}

	local normalPtr, hiPtr = nil, nil
	local dt = getEdbTable()
	if dt then
		local ok, row = pcall(function()
			return dt:FindRow(tostring(id))
		end)
		if ok and row then
			local okName, nameVal = pcall(function()
				return toLuaString(row.BuffName)
			end)
			if okName and nameVal ~= "" then
				meta.name = nameVal
			end

			local okDesc, descVal = pcall(function()
				return toLuaString(row.BuffDesc)
			end)
			if okDesc then
				meta.desc = descVal
			end

			local okIcon
			okIcon, normalPtr = pcall(function()
				return row.BuffIcon
			end)
			if okIcon and normalPtr then
				local p = getSoftObjectPathString(normalPtr)
				if p ~= "" then
					meta.normalIconPath = p
					meta.tipIconPath = p:match("^([^%.]+)") or p
				end
			end

			local okHi
			okHi, hiPtr = pcall(function()
				return row.HighlightedIcon
			end)
			if okHi and hiPtr then
				local p = getSoftObjectPathString(hiPtr)
				if p ~= "" then
					meta.highlightIconPath = p
				end
			end
		end
	end

	-- Vanilla active cells display BuffIcon (EDBuff_XX); keep dim/opacity for inactive visual state.
	meta.normalIcon = resolveTexture(normalPtr, meta.normalIconPath)
	meta.highlightIcon = meta.normalIcon or resolveTexture(hiPtr, meta.highlightIconPath)

	if not meta.normalIcon then
		meta.normalIcon = meta.highlightIcon
	end
	if not meta.normalIcon and not meta.highlightIcon then
		log(
			string.format(
				"Warning: failed to load icon texture for quirk %d (%s / %s)",
				id,
				meta.normalIconPath,
				meta.highlightIconPath
			)
		)
	end

	quirkMetaCache[id] = meta
	return meta
end

local function getActiveIdSet(edbMgr)
	local set = {}
	if not isValidObj(edbMgr) then
		return set
	end
	local ok, err = pcall(function()
		edbMgr.CurrentExtraDifficultyBuffIds:ForEach(function(a, b)
			-- UE4SS TSet:ForEach typically passes (elem); tolerate (index, elem) as well.
			local elem = (b ~= nil) and b or a
			local val = unwrapParam(elem)
			if type(val) == "number" then
				set[val] = true
			end
		end)
	end)
	if not ok then
		log("Failed to read CurrentExtraDifficultyBuffIds: " .. tostring(err))
	end
	return set
end

local function writeActiveIdSet(edbMgr, idSet)
	local ids = {}
	for id, enabled in pairs(idSet) do
		if enabled and type(id) == "number" then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	edbMgr.CurrentExtraDifficultyBuffIds = ids
	return ids
end

local function ensureHudHintVisible()
	if not isExtremeDifficulty() then
		return
	end
	local huds = FindAllOf("BPMV_HUDLow_C")
	if not huds then
		return
	end
	for _, hud in ipairs(huds) do
		if isValidObj(hud) then
			local hint = hud.IMG_EDBHint
			if isValidObj(hint) then
				pcall(function()
					local vis = hint:GetVisibility()
					if vis == ESlateVisibility.Collapsed or vis == ESlateVisibility.Hidden then
						hint:SetVisibility(ESlateVisibility.Visible)
					end
				end)
			end
		end
	end
end

-- UJHExtraDifficultyManager keeps an unreflected C++ cache (TArray<FJHExtraDifficultyBuff*> at +0x30)
-- that combat checks read instead of CurrentExtraDifficultyBuffIds (+0x40).
-- Toggling BPMV_JHConfigOthers.Line7 (Apex Challenger, ID 10) off/on (or on/off) and restoring it
-- invokes the game's native RemoveEDB/AddEDB -> RebuildCache() without touching ED9Level or memory offsets.
local function syncExtraDifficultyCache(edbMgr, activeIds)
	if isSyncingCache then
		return false
	end

	local othersView = FindFirstOf("BPMV_JHConfigOthers_C")
	if not isValidObj(othersView) then
		pendingCacheSync = true
		if not warnedPendingSync then
			warnedPendingSync = true
			log(
				"Settings -> Others not loaded yet; open Settings -> Others once (or save & reload) to sync combat cache."
			)
		end
		return false
	end

	local line7 = othersView.Line7
	if not isValidObj(line7) or not isValidObj(line7.CB_Main) then
		pendingCacheSync = true
		return false
	end

	local wasApexActive = activeIds[APEX_CHALLENGER_ID] == true
	local flipIdx = wasApexActive and 0 or 1
	local restoreIdx = wasApexActive and 1 or 0

	isSyncingCache = true
	local ok, err = pcall(function()
		local cb = line7.CB_Main
		cb:SetSelectedIndex(flipIdx)
		line7:HandleSelectionChanged()
		cb:SetSelectedIndex(restoreIdx)
		line7:HandleSelectionChanged()
	end)
	isSyncingCache = false

	if not ok then
		pendingCacheSync = true
		log("Failed to rebuild EDB cache via Settings -> Others Line7: " .. tostring(err))
		return false
	end

	pendingCacheSync = false
	warnedPendingSync = false
	-- RebuildCache() hides IMG_EDBHint when the set is empty and may refresh the popup.
	ensureHudHintVisible()
	return true
end

local loggedVanillaSample = false

local function logVanillaCellSample(grid)
	if loggedVanillaSample or not isValidObj(grid) then
		return
	end
	local count = 0
	pcall(function()
		count = grid:GetChildrenCount()
	end)
	if count <= 0 then
		return
	end
	loggedVanillaSample = true
	local cell = nil
	pcall(function()
		cell = grid:GetChildAt(0)
	end)
	if not isValidObj(cell) then
		return
	end
	pcall(function()
		local icon = toLuaString(cell:GetValueSafe_String("item_icon"))
		local name = toLuaString(cell:GetValueSafe_Text("item_name"))
		local hasData = isValidObj(cell.InternalDataObj)
		local dataClass = hasData and cell.InternalDataObj:GetClass():GetFullName() or "nil"
		local resName = "nil"
		if isValidObj(cell.IMG_Icon) and cell.IMG_Icon.Brush and isValidObj(cell.IMG_Icon.Brush.ResourceObject) then
			resName = cell.IMG_Icon.Brush.ResourceObject:GetFullName()
		end
		log(
			string.format(
				"Vanilla cell sample: data=%s iconStr='%s' name='%s' imgRes='%s'",
				dataClass,
				icon,
				name,
				resName
			)
		)
	end)
end

local function makeCellClickable(cell)
	if not isValidObj(cell) then
		return
	end
	pcall(function()
		-- Keep the gamepad focus glow collapsed; otherwise PC mouse mode shows a blinking artifact.
		if isValidObj(cell.JHGPCBtn_ActiveBG) then
			cell.JHGPCBtn_ActiveBG:SetVisibility(ESlateVisibility.Collapsed)
		end
		if isValidObj(cell.IMG_Icon) then
			cell.IMG_Icon:SetVisibility(ESlateVisibility.HitTestInvisible)
		end
		if isValidObj(cell.TXT_Name) then
			cell.TXT_Name:SetVisibility(ESlateVisibility.HitTestInvisible)
		end
		if isValidObj(cell.BTN_EDBCell) then
			local btn = cell.BTN_EDBCell
			btn:SetVisibility(ESlateVisibility.Visible)
			local slot = btn.Slot
			if isValidObj(slot) then
				pcall(function()
					slot:SetZOrder(10)
				end)
			end
			if isValidObj(btn.BtnMain) then
				btn.BtnMain:SetVisibility(ESlateVisibility.Visible)
				btn.BtnMain:SetIsEnabled(true)
			end
		end
	end)
end

local function createCommonTipWidget(titleStr, iconPkgPath, descStr)
	local uiSub = FindFirstOf("JHNeoUISubsystem")
	if not isValidObj(uiSub) then
		return nil
	end
	local tipWidget = nil
	local ok, err = pcall(function()
		local tipsVm = uiSub:Tips()
		if isValidObj(tipsVm) then
			tipWidget = tipsVm:ShowCommonTip(stringToText(titleStr), iconPkgPath or "", stringToText(descStr))
		end
	end)
	if not ok then
		log("ShowCommonTip failed: " .. tostring(err))
		return nil
	end
	return isValidObj(tipWidget) and tipWidget or nil
end

local function buildTooltipText(quirkId, enabled)
	local meta = getQuirkMeta(quirkId)
	local labels = getStatusLabels()
	local isToggleable = quirkId >= MIN_TOGGLEABLE_QUIRK_ID and quirkId <= MAX_TOGGLEABLE_QUIRK_ID

	local statusLine
	if isToggleable then
		statusLine = enabled and labels.Active or labels.Inactive
		if pendingCacheSync then
			statusLine = statusLine .. "\n" .. labels.PendingSync
		end
	else
		statusLine = labels.SettingsOnly
	end

	local fullDesc = meta.desc ~= "" and (meta.desc .. "\n\n" .. statusLine) or statusLine
	return meta, fullDesc
end

-- ShowCommonTip mutates and returns a singleton CommonTipVE widget, so we must only call it
-- for the cell currently being hovered (inside GetToolTipWidget_0) or right after toggling it.
local function updateSingletonTooltipForQuirk(quirkId, enabled)
	local meta, fullDesc = buildTooltipText(quirkId, enabled)
	local iconPath = meta.tipIconPath or getCanonicalIconPackagePath(quirkId)
	return createCommonTipWidget(meta.name, iconPath, fullDesc)
end

local function updateCellVisuals(cell, quirkId, enabled)
	if not isValidObj(cell) then
		return
	end

	local meta = getQuirkMeta(quirkId)
	local isToggleable = quirkId >= MIN_TOGGLEABLE_QUIRK_ID and quirkId <= MAX_TOGGLEABLE_QUIRK_ID
	local iconTex = enabled and meta.highlightIcon or meta.normalIcon

	pcall(function()
		if isValidObj(cell.TXT_Name) then
			cell.TXT_Name:SetText(stringToText(meta.name))
		end
	end)

	pcall(function()
		if iconTex and isValidObj(cell.IMG_Icon) then
			cell.IMG_Icon:SetBrushFromTexture(iconTex, false)
		end
	end)

	pcall(function()
		if isValidObj(cell.TXT_LV) then
			if quirkId == OVERCOMER_ID and enabled then
				local lv = getOvercomerLevel()
				if lv > 0 then
					cell.TXT_LV:SetText(stringToText(tostring(lv)))
					cell.TXT_LV:SetVisibility(ESlateVisibility.Visible)
				else
					cell.TXT_LV:SetVisibility(ESlateVisibility.Collapsed)
				end
			else
				cell.TXT_LV:SetVisibility(ESlateVisibility.Collapsed)
			end
		end
	end)

	pcall(function()
		local opacity = (isToggleable and not enabled) and INACTIVE_OPACITY or ACTIVE_OPACITY
		cell:SetRenderOpacity(opacity)
	end)
end

local function refreshAllPopupCells(activeIds)
	for id, cell in pairs(cellsByQuirkId) do
		if isValidObj(cell) then
			updateCellVisuals(cell, id, activeIds[id] == true)
		end
	end
end

local function clearBindings()
	buttonToQuirkId = {}
	cellToQuirkId = {}
	cellsByQuirkId = {}
end

local function populateInteractivePanel(edbView)
	if not isValidObj(edbView) then
		log("populateInteractivePanel: invalid edbView")
		return
	end
	if not isExtremeDifficulty() then
		log("populateInteractivePanel: not Extreme difficulty")
		isHudPopupOpen = false
		clearBindings()
		return
	end

	local grid = edbView.CT_EDBCells
	local edbMgr = getExtraDifficultyManager()
	if not isValidObj(grid) or not edbMgr then
		log("populateInteractivePanel: missing CT_EDBCells or JHExtraDifficultyManager")
		return
	end

	local cellClass = edbView.EDBCellClass
	if not isValidObj(cellClass) then
		cellClass = StaticFindObject(EDB_CELL_CLASS_PATH)
	end
	local widgetLib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
	if not isValidObj(cellClass) or not isValidObj(widgetLib) then
		log("Missing EDBCellClass or WidgetBlueprintLibrary.")
		return
	end

	local activeIds = getActiveIdSet(edbMgr)
	local owningPlayer = nil
	pcall(function()
		owningPlayer = edbView:GetOwningPlayer()
	end)

	-- Show all toggleable quirks (1..8), plus active Overcomer/Apex (9..10) as read-only indicators.
	local displayIds = {}
	for id = MIN_TOGGLEABLE_QUIRK_ID, MAX_TOGGLEABLE_QUIRK_ID do
		table.insert(displayIds, id)
	end
	if activeIds[OVERCOMER_ID] then
		table.insert(displayIds, OVERCOMER_ID)
	end
	if activeIds[APEX_CHALLENGER_ID] then
		table.insert(displayIds, APEX_CHALLENGER_ID)
	end

	logVanillaCellSample(grid)
	clearBindings()
	grid:ClearChildren()

	local createdCount = 0
	for index, quirkId in ipairs(displayIds) do
		local ok, cell = pcall(function()
			return widgetLib:Create(edbView, cellClass, owningPlayer)
		end)
		if ok and isValidObj(cell) then
			local isToggleable = quirkId >= MIN_TOGGLEABLE_QUIRK_ID and quirkId <= MAX_TOGGLEABLE_QUIRK_ID
			local row = math.floor((index - 1) / GRID_COLUMNS)
			local col = (index - 1) % GRID_COLUMNS
			grid:AddChildToUniformGrid(cell, row, col)
			makeCellClickable(cell)
			updateCellVisuals(cell, quirkId, activeIds[quirkId] == true)
			cellsByQuirkId[quirkId] = cell
			local cellKey = getObjectKey(cell)
			if cellKey ~= nil then
				cellToQuirkId[cellKey] = quirkId
			end
			createdCount = createdCount + 1

			if isToggleable then
				local btn = cell.BTN_EDBCell
				local btnKey = getObjectKey(btn)
				if btnKey ~= nil then
					buttonToQuirkId[btnKey] = quirkId
				end
			end
		else
			log("Failed to create cell widget for quirk " .. tostring(quirkId))
		end
	end

	local activeList = {}
	for id = 1, 10 do
		if activeIds[id] then
			table.insert(activeList, tostring(id))
		end
	end
	log(
		string.format(
			"Populated HUD quirk popup: %d cells (active IDs: [%s])",
			createdCount,
			table.concat(activeList, ", ")
		)
	)

	activePanel = edbView
	isHudPopupOpen = true
end

local function toggleQuirk(quirkId)
	local now = os.clock()
	if lastToggleQuirkId == quirkId and (now - lastToggleClock) < 0.15 then
		return
	end
	lastToggleQuirkId = quirkId
	lastToggleClock = now

	if not isExtremeDifficulty() then
		return
	end
	local edbMgr = getExtraDifficultyManager()
	if not edbMgr then
		return
	end

	local activeIds = getActiveIdSet(edbMgr)
	local newState = not (activeIds[quirkId] == true)
	activeIds[quirkId] = newState

	writeActiveIdSet(edbMgr, activeIds)
	local synced = syncExtraDifficultyCache(edbMgr, activeIds)
	ensureHudHintVisible()

	local meta = getQuirkMeta(quirkId)
	log(
		string.format(
			"%s (%d): %s (cache synced: %s)",
			meta.name,
			quirkId,
			newState and "ON" or "OFF",
			tostring(synced)
		)
	)

	-- RebuildCache() calls the EDB module's refresh vfunc, which may replace CT_EDBCells children.
	-- If our tracked cells were detached, rebuild the interactive grid; otherwise update in-place.
	if isHudPopupOpen and isValidObj(activePanel) then
		local grid = activePanel.CT_EDBCells
		local sampleCell = cellsByQuirkId[quirkId]
		local stillAttached = false
		if isValidObj(grid) and isValidObj(sampleCell) then
			local ok, parent = pcall(function()
				return sampleCell:GetParent()
			end)
			stillAttached = ok and isValidObj(parent) and getObjectKey(parent) == getObjectKey(grid)
		end

		if stillAttached then
			refreshAllPopupCells(activeIds)
		else
			populateInteractivePanel(activePanel)
		end

		-- Refresh the live singleton tooltip with the quirk we just toggled.
		updateSingletonTooltipForQuirk(quirkId, activeIds[quirkId] == true)
	end
end

local function tryHook(flagKey, fnPath, preCb, postCb)
	if hookFlags[flagKey] then
		return true
	end
	local fn = StaticFindObject(fnPath)
	if not isValidObj(fn) then
		return false
	end
	if postCb ~= nil then
		RegisterHook(fnPath, preCb, postCb)
	else
		RegisterHook(fnPath, preCb)
	end
	hookFlags[flagKey] = true
	return true
end

local function ensureHooksRegistered()
	-- NOTE: In UE4SS v4.0.0, Blueprint script hooks only invoke the first callback (post-execution).
	-- Always pass logic as the single callback for Blueprint functions.
	tryHook("edbShowHud", EDB_SHOW_AT_HUD_FN, function(Context)
		if isSyncingCache then
			return
		end
		local edbView = unwrapParam(Context)
		ExecuteInGameThread(function()
			local ok, err = pcall(populateInteractivePanel, edbView)
			if not ok then
				log("EVT_ShowAtHUD error: " .. tostring(err))
			end
		end)
	end)

	tryHook("edbShowArena", EDB_SHOW_AT_ARENA_FN, function()
		if isSyncingCache then
			return
		end
		isHudPopupOpen = false
		activePanel = nil
		clearBindings()
	end)

	tryHook("edbMouseDown", EDB_MOUSE_DOWN_FN, function()
		if isSyncingCache then
			return
		end
		isHudPopupOpen = false
		activePanel = nil
		clearBindings()
	end)

	tryHook("edbCellTooltip", EDB_CELL_TOOLTIP_FN, function(Context)
		if not isHudPopupOpen then
			return
		end
		local cell = unwrapParam(Context)
		local cellKey = getObjectKey(cell)
		local quirkId = cellKey ~= nil and cellToQuirkId[cellKey] or nil
		if not quirkId then
			return
		end
		local edbMgr = getExtraDifficultyManager()
		local activeIds = edbMgr and getActiveIdSet(edbMgr) or {}
		updateSingletonTooltipForQuirk(quirkId, activeIds[quirkId] == true)
	end)

	tryHook("hudConstruct", HUD_LOW_CONSTRUCT_FN, function()
		ExecuteInGameThread(function()
			pcall(ensureHudHintVisible)
		end)
	end)

	tryHook("hudSetup", HUD_LOW_SETUP_FN, function()
		ExecuteInGameThread(function()
			pcall(ensureHudHintVisible)
		end)
	end)

	tryHook("othersConstruct", CONFIG_OTHERS_CONSTRUCT_FN, function()
		if not pendingCacheSync then
			return
		end
		ExecuteInGameThread(function()
			local edbMgr = getExtraDifficultyManager()
			if not edbMgr then
				return
			end
			local activeIds = getActiveIdSet(edbMgr)
			if syncExtraDifficultyCache(edbMgr, activeIds) then
				log("Synced pending quirk changes after Settings -> Others loaded.")
				if isHudPopupOpen and isValidObj(activePanel) then
					refreshAllPopupCells(activeIds)
				end
			end
		end)
	end)

	tryHook("btnPress", BTN_PRESS_FN, function(Context)
		local btn = unwrapParam(Context)
		if not isValidObj(btn) then
			return
		end
		local btnKey = getObjectKey(btn)
		local quirkId = btnKey ~= nil and buttonToQuirkId[btnKey] or nil
		if quirkId then
			log(
				string.format(
					"HandleBtnMainPress matched quirk %d (popup=%s syncing=%s)",
					quirkId,
					tostring(isHudPopupOpen),
					tostring(isSyncingCache)
				)
			)
		else
			local okName, fullName = pcall(function()
				return btn:GetFullName()
			end)
			if okName and type(fullName) == "string" and fullName:find("BPVE_EDBCell", 1, true) then
				log(
					string.format(
						"HandleBtnMainPress UNMATCHED on EDBCell: %s (key=%s popup=%s)",
						fullName,
						tostring(btnKey),
						tostring(isHudPopupOpen)
					)
				)
			end
			return
		end
		if isSyncingCache or not isHudPopupOpen then
			return
		end
		ExecuteInGameThread(function()
			local ok, err = pcall(toggleQuirk, quirkId)
			if not ok then
				log("toggleQuirk error: " .. tostring(err))
			end
		end)
	end, function() end)

	local resetPendingSync = function()
		pendingCacheSync = false
		warnedPendingSync = false
		ExecuteInGameThread(function()
			pcall(ensureHudHintVisible)
		end)
	end
	tryHook("loadSaveData", LOAD_SAVE_DATA_FN, function() end, resetPendingSync)
	tryHook("loadSlot", LOAD_SLOT_FN, function() end, resetPendingSync)
end

local function isPopupCurrentlyVisible()
	if not isHudPopupOpen or not isValidObj(activePanel) then
		return false
	end
	local vis = nil
	local ok = pcall(function()
		vis = activePanel:GetVisibility()
	end)
	if not ok then
		return false
	end
	if vis == ESlateVisibility.Collapsed or vis == ESlateVisibility.Hidden then
		isHudPopupOpen = false
		activePanel = nil
		clearBindings()
		return false
	end
	return true
end

local function findHoveredToggleableQuirkId()
	for id = MIN_TOGGLEABLE_QUIRK_ID, MAX_TOGGLEABLE_QUIRK_ID do
		local cell = cellsByQuirkId[id]
		if isValidObj(cell) then
			local hovered = false
			pcall(function()
				if cell:IsHovered() then
					hovered = true
				elseif isValidObj(cell.BTN_EDBCell) and cell.BTN_EDBCell:IsHovered() then
					hovered = true
				elseif
					isValidObj(cell.BTN_EDBCell)
					and isValidObj(cell.BTN_EDBCell.BtnMain)
					and cell.BTN_EDBCell.BtnMain:IsHovered()
				then
					hovered = true
				end
			end)
			if hovered then
				return id
			end
		end
	end
	return nil
end

local function ensureMouseClickBind()
	if mouseHookRegistered then
		return
	end
	if not Key or not Key.LEFT_MOUSE_BUTTON then
		log("Key.LEFT_MOUSE_BUTTON not available; relying on HandleBtnMainPress only.")
		return
	end
	mouseHookRegistered = true
	RegisterKeyBind(Key.LEFT_MOUSE_BUTTON, function()
		if isSyncingCache or not isHudPopupOpen then
			return
		end
		ExecuteInGameThread(function()
			if not isPopupCurrentlyVisible() then
				return
			end
			local hoveredId = findHoveredToggleableQuirkId()
			if hoveredId then
				local ok, err = pcall(toggleQuirk, hoveredId)
				if not ok then
					log("toggleQuirk (mouse) error: " .. tostring(err))
				end
			end
		end)
	end)
end

local function start()
	log("Initializing...")
	if ModRef then
		ModRef:SetSharedVariable("DifficultyQuirks_Enabled", true)
		ModRef.OnUnload = function()
			ModRef:SetSharedVariable("DifficultyQuirks_Enabled", false)
		end
	end
	ensureMouseClickBind()

	NotifyOnNewObject("/Script/JH.JHNeoUIEDBPanelView", function()
		ExecuteInGameThread(ensureHooksRegistered)
	end)

	NotifyOnNewObject("/Script/JH.JHNeoUIHUDLowView", function()
		ExecuteInGameThread(function()
			ensureHooksRegistered()
			pcall(ensureHudHintVisible)
		end)
	end)

	NotifyOnNewObject("/Script/JH.JHNeoUIConfig_OthersView", function()
		ExecuteInGameThread(ensureHooksRegistered)
	end)

	ExecuteInGameThread(function()
		ensureHooksRegistered()
		pcall(ensureHudHintVisible)
	end)
end

start()
