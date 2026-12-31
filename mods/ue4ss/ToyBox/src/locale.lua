local ObjectCache = require("object_cache")

-- Mirrors ENeoL10NCode in NeoUI_enums.lua.
local Lang = {
	ZH_Hans = 0,
	ZH_Hant = 1,
	EN = 2,
}

---@type table<string, table<integer, string>>
local Strings = {
	Confirm = {
		[Lang.ZH_Hans] = "确定",
		[Lang.ZH_Hant] = "確定",
		[Lang.EN] = "Confirm",
	},
	Cancel = {
		[Lang.ZH_Hans] = "取消",
		[Lang.ZH_Hant] = "取消",
		[Lang.EN] = "Cancel",
	},
	RefinePills = {
		[Lang.ZH_Hans] = "炼制丹药",
		[Lang.ZH_Hant] = "煉製丹藥",
		[Lang.EN] = "Refine Pills",
	},
	MeridianStacks = {
		[Lang.ZH_Hans] = "份数:",
		[Lang.ZH_Hant] = "份數:",
		[Lang.EN] = "Stacks:",
	},
	MeridianRefineTitle = {
		[Lang.ZH_Hans] = "消耗 %d 经脉点炼制丹药",
		[Lang.ZH_Hant] = "消耗 %d 經脈點煉製丹藥",
		[Lang.EN] = "Refine %d Meridian Points into Pills",
	},
	UpgradeAll = {
		[Lang.ZH_Hans] = "全部升级",
		[Lang.ZH_Hant] = "全部升級",
		[Lang.EN] = "Upgrade All",
	},
	SelectAll = {
		[Lang.ZH_Hans] = "全选",
		[Lang.ZH_Hant] = "全選",
		[Lang.EN] = "Select All",
	},
	Difficulty = {
		[Lang.ZH_Hans] = "难度",
		[Lang.ZH_Hant] = "難度",
		[Lang.EN] = "Difficulty",
	},
	DifficultyEasy = {
		[Lang.ZH_Hans] = "简单",
		[Lang.ZH_Hant] = "簡單",
		[Lang.EN] = "Easy",
	},
	DifficultyNormal = {
		[Lang.ZH_Hans] = "普通",
		[Lang.ZH_Hant] = "普通",
		[Lang.EN] = "Normal",
	},
	DifficultyHard = {
		[Lang.ZH_Hans] = "困难",
		[Lang.ZH_Hant] = "困難",
		[Lang.EN] = "Hard",
	},
	DifficultyExtreme = {
		[Lang.ZH_Hans] = "极难",
		[Lang.ZH_Hant] = "極難",
		[Lang.EN] = "Extreme",
	},
}

local Locale = {
	Lang = Lang,
	Strings = Strings,
}

local L10N_UPDATE_FN = "/Script/NeoUI.NeoUIL10NCenter:UpdateLanAndLocal"

---@type (fun())[]
local langChangeListeners = {}
local langHookRegistered = false

---@return integer
function Locale.getLanguage()
	local l10n = ObjectCache.getStatic("/Script/NeoUI.Default__NeoUIL10NCenter") --[[@as UNeoUIL10NCenter?]]
	if l10n then
		local ok, code = pcall(function()
			return l10n:L10N_CurLanCode()
		end)
		if ok and code ~= nil then
			return code
		end
	end
	return Lang.EN
end

---@param key string
---@param lang integer?
---@return string
function Locale.get(key, lang)
	local entries = Strings[key]
	if not entries then
		return key
	end
	if lang == nil then
		lang = Locale.getLanguage()
	end
	return entries[lang] or entries[Lang.EN] or key
end

---@param key string
---@param ... any
---@return string
function Locale.format(key, ...)
	return string.format(Locale.get(key), ...)
end

---@param callback fun()
---@return boolean
function Locale.onLanguageChange(callback)
	langChangeListeners[#langChangeListeners + 1] = callback
	if langHookRegistered then
		return true
	end
	local fn = StaticFindObject(L10N_UPDATE_FN)
	if not fn or not fn:IsValid() then
		return false
	end
	-- UE4SS supports a 3rd post-hook callback for native UFunctions; Types.lua only declares 2 args.
	---@diagnostic disable-next-line: redundant-parameter
	RegisterHook(L10N_UPDATE_FN, function() end, function()
		ExecuteInGameThread(function()
			for i = 1, #langChangeListeners do
				pcall(langChangeListeners[i])
			end
		end)
	end)
	langHookRegistered = true
	return true
end

return Locale
