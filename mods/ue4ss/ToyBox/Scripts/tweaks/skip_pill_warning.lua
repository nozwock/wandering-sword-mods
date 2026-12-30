local objectCache = require("object_cache")
local utils = require("utils")
local safeRegisterHook = utils.safeRegisterHook
local normalizeNewlines = utils.normalizeNewlines
local toLuaString = utils.toLuaString

local M = {}

-- Alternative approach (pending-flag): avoid text/localization matching by hooking
--   - UJHNeoUIItemEntryWDT:HandleCommonDoubleClick (read entry:GetBindedDataObj() -> UItemInfoSpec.ItemDefId)
--   - UJHNeoUIItemEntryWDT:HandleCommonSingleClick (track which item opened the popup menu)
--   - UJHNeoUIPopupMenuVM:HandleMenuItemClick (arm flag only when "Use" is selected for a Pill)
--   - BPCMP_JHAlert_Simple_C:EVT_ChangeBtnMode (consume flag, hide opacity, defer HandleBtn1Click)
-- Disarming the flag via ExecuteInGameThreadWithDelay(0, ...) prevents stale flags if a click
-- doesn't open an alert (e.g. locked item). Not used here because the single-hook localized
-- template match covers every input path (double-click, popup menu, gamepad) with no extra
-- hooks or stale-flag risk.

local ALERT_SIMPLE_BP_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Alert/Simple/BPCMP_JHAlert_Simple.BPCMP_JHAlert_Simple_C"
local ALERT_CHANGE_BTN_MODE_FN = ALERT_SIMPLE_BP_CLASS_PATH .. ":EVT_ChangeBtnMode"
local TEXT_LIB_PATH = "/Script/Engine.Default__KismetTextLibrary"

local LOC_NAMESPACE = "JHNeoUI_Prime"
local LOC_KEY = "use_item_20_tip"
local ITEM_SUBTYPE_PILL = 20

---@param s string
---@return string
local function escapePattern(s)
	return (s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

---@param template string
---@return { pattern: string, itemSlots: integer }?
local function compileTemplate(template)
	local norm = normalizeNewlines(template)
	local parts = { "^" }
	local itemSlots = 0
	local pos = 1
	local len = #norm

	while pos <= len do
		local nextTok, tokEnd = norm:find("{[01]}", pos)
		if not nextTok then
			parts[#parts + 1] = escapePattern(norm:sub(pos))
			break
		end
		if nextTok > pos then
			parts[#parts + 1] = escapePattern(norm:sub(pos, nextTok - 1))
		end
		local tok = norm:sub(nextTok, tokEnd)
		if tok == "{0}" then
			itemSlots = itemSlots + 1
			parts[#parts + 1] = "(.-)"
		else
			parts[#parts + 1] = ".-"
		end
		pos = tokEnd + 1
	end

	if itemSlots == 0 then
		return nil
	end
	parts[#parts + 1] = "$"
	return {
		pattern = table.concat(parts),
		itemSlots = itemSlots,
	}
end

---@return string?, string?
local function getLocalizedTemplate()
	local textLib = objectCache.getStatic(TEXT_LIB_PATH) --[[@as UKismetTextLibrary?]]
	if not textLib then
		return nil, "KismetTextLibrary unavailable"
	end
	---@type { OutText?: FText }
	local outParam = {}
	local ok, found = pcall(function()
		-- UE4SS expects a Lua table for out-parameters and populates it by parameter name (OutText).
		-- UE4SS accepts Lua strings for FString parameters at runtime.
		---@diagnostic disable-next-line: param-type-mismatch
		return textLib:FindTextInLocalizationTable(LOC_NAMESPACE, LOC_KEY, outParam --[[@as FText]])
	end)
	if not ok then
		return nil, tostring(found)
	end
	if not found then
		return nil, "not found"
	end
	local str = toLuaString(outParam.OutText)
	if str == "" then
		return nil, "empty OutText"
	end
	return normalizeNewlines(str)
end

---@param itemName string
---@param itemSubType integer
---@param excludedIds table<integer, boolean>?
---@param log ToyBoxLog
---@return boolean
local function isItemOfSubType(itemName, itemSubType, excludedIds, log)
	local itemResMgr = objectCache.get("ItemResManager") --[[@as UItemResManager?]]
	if not itemResMgr then
		return false
	end
	local dt = itemResMgr.ItemDataTable
	if not dt or not dt:IsValid() then
		return false
	end
	local matched = false
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FItemInfoSetting
		dt:ForEachRow(function(_, rowData)
			if tonumber(rowData.ItemType) == itemSubType and toLuaString(rowData.Name) == itemName then
				local id = tonumber(rowData.ID)
				matched = not excludedIds or not id or not excludedIds[id]
				return true
			end
		end)
	end)
	if not ok then
		log("Warning: failed to read ItemDataTable:", err)
		return false
	end
	return matched
end

---@param log ToyBoxLog
---@param excludeIds integer[]?
function M.enable(log, excludeIds)
	---@type table<integer, boolean>
	local excludedIds = {}
	if type(excludeIds) == "table" then
		for _, id in ipairs(excludeIds) do
			local numId = tonumber(id)
			if numId then
				excludedIds[numId] = true
			end
		end
	end

	local hooked = false
	local pendingConfirm = false

	---@type string?
	local cachedTemplateStr = nil
	---@type { pattern: string, itemSlots: integer }?
	local cachedMatcher = nil
	local warnedTemplateError = false

	---@param desc string
	---@return string?
	local function extractPillWarningItemName(desc)
		local norm = normalizeNewlines(desc)
		if norm == "" then
			return nil
		end

		local liveTmpl, tmplErr = getLocalizedTemplate()
		if not liveTmpl then
			if not warnedTemplateError then
				warnedTemplateError = true
				log(
					string.format(
						"Warning: could not resolve localized template %s:%s (%s); pill warning skip disabled.",
						LOC_NAMESPACE,
						LOC_KEY,
						tostring(tmplErr)
					)
				)
			end
			return nil
		end
		warnedTemplateError = false

		if liveTmpl ~= cachedTemplateStr then
			cachedTemplateStr = liveTmpl
			cachedMatcher = compileTemplate(liveTmpl)
			if not cachedMatcher then
				log(
					string.format(
						"Warning: failed to compile localized template %s:%s: %q",
						LOC_NAMESPACE,
						LOC_KEY,
						liveTmpl
					)
				)
			end
		end
		if not cachedMatcher then
			return nil
		end
		local cap1, cap2 = norm:match(cachedMatcher.pattern)
		if cap1 and (cachedMatcher.itemSlots < 2 or cap1 == cap2) then
			return cap1
		end

		return nil
	end

	---@param desc string
	---@return boolean
	local function isPillWarning(desc)
		local itemName = extractPillWarningItemName(desc)
		if not itemName then
			return false
		end
		-- Exclude EItemSubType::Skip26 (manual fragments), which share the same use_item_20_tip prompt.
		return isItemOfSubType(itemName, ITEM_SUBTYPE_PILL, excludedIds, log)
	end

	---@param Context RemoteUnrealParam<UJHNeoUIAlertContentSimple>
	---@param IsTwo RemoteUnrealParam<boolean>
	local function onChangeBtnMode(Context, IsTwo)
		if pendingConfirm or not IsTwo or IsTwo:get() ~= true then
			return
		end
		local alert = Context:get()
		if not alert or not alert:IsValid() then
			return
		end
		local descWidget = alert.TXT_Desc
		if not descWidget or not descWidget:IsValid() then
			return
		end
		local okText, descText = pcall(function()
			return toLuaString(descWidget:GetText())
		end)
		if not okText or not isPillWarning(descText) then
			return
		end

		pendingConfirm = true
		local prevOpacity = 1.0
		pcall(function()
			local opacity = alert:GetRenderOpacity()
			if type(opacity) == "number" then
				prevOpacity = opacity
			end
			alert:SetRenderOpacity(0.0)
		end)

		-- UJHNeoUIAlertContentSimple assigns onConfirm and calls Show() after EVT_ChangeBtnMode returns,
		-- so defer HandleBtn1Click() until the next tick to avoid firing the previous alert's callback.
		ExecuteInGameThreadWithDelay(0, function()
			pendingConfirm = false
			if not alert:IsValid() then
				return
			end
			local okClick, clickErr = pcall(function()
				alert:HandleBtn1Click()
			end)
			pcall(function()
				alert:SetRenderOpacity(prevOpacity)
			end)
			if not okClick then
				log("Warning: failed to auto-confirm pill warning:", clickErr)
			end
		end)
	end

	---@return boolean
	local function tryHook()
		if hooked then
			return true
		end
		local fn = StaticFindObject(ALERT_CHANGE_BTN_MODE_FN)
		if not fn or not fn:IsValid() then
			return false
		end
		if safeRegisterHook(ALERT_CHANGE_BTN_MODE_FN, onChangeBtnMode, nil, log) then
			hooked = true
			return true
		end
		return false
	end

	if not tryHook() then
		-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
		---@param _ UJHNeoUIAlertContentSimple
		---@diagnostic disable-next-line: redundant-parameter
		NotifyOnNewObject("/Script/JH.JHNeoUIAlertContentSimple", function(_)
			---@diagnostic disable-next-line: redundant-return-value
			return tryHook()
		end)
	end

	log("Initialized skip pill warning tweak.")
end

return M
