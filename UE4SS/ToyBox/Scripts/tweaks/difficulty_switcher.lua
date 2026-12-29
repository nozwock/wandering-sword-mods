local UEHelpers = require("UEHelpers.UEHelpers")

local M = {}

local TITLE_MAP_NAME = "LV_NewGame"
local MIN_DIFFICULTY = 1
local MAX_DIFFICULTY = 4
local DEFAULT_DIFFICULTY = 2
local EXTREME_DIFFICULTY = 4
local ELITE_MULTIPLIER_THRESHOLD = 1.5 -- matches 0x141263360

-- Hardcoded NPC IDs forced to Normal (2) difficulty in 0x141236dcf..0x141236ee0.
---@type table<integer, boolean>
local FORCED_NORMAL_NPC_IDS = {
	[5015] = true,
	[5513] = true,
	[7502] = true,
	[8001] = true,
	[8500] = true,
	[8506] = true,
	[10047] = true,
	[10131] = true,
	[10221] = true,
	[10268] = true,
	[10269] = true,
	[10309] = true,
	[10804] = true,
	[11509] = true,
	[11708] = true,
	[12010] = true,
	[12011] = true,
	[17005] = true,
	[17012] = true,
	[17115] = true,
	[19112] = true,
	[19703] = true,
	[19706] = true,
}

---@class ToyBoxDifficultyMultipliers
---@field JingMaiPoint number
---@field Strength number
---@field Constitution number
---@field Agility number
---@field BaseNeiLi number
---@field JingTongLi number
---@field JingMaiPoint_Elite number
---@field Strength_Elite number
---@field Constitution_Elite number
---@field Agility_Elite number
---@field BaseNeiLi_Elite number
---@field JingTongLi_Elite number

-- Attributes scaled in 0x141236f82..0x141237047 (core stats, deterministic from FNPCSetting)
-- and UJHAttributeSet::InitAttributes 0x140f7aecc..0x140f7b031 (6 weapon masteries via JingTongLi,
-- randomized with rand() at creation in 0x14125b990 so base is nil and ratio is always used).
local SCALED_ATTR_FIELDS = {
	{ spec = "Strength", eliteSpec = "Strength_Elite", attr = "Strength", base = "Strength" },
	{ spec = "Constitution", eliteSpec = "Constitution_Elite", attr = "Constitution", base = "Constitution" },
	{ spec = "Agility", eliteSpec = "Agility_Elite", attr = "Agility", base = "Agility" },
	{ spec = "BaseNeiLi", eliteSpec = "BaseNeiLi_Elite", attr = "NeiLi", base = "BaseNeiLi" },
	{ spec = "JingTongLi", eliteSpec = "JingTongLi_Elite", attr = "BoxingLevel" },
	{ spec = "JingTongLi", eliteSpec = "JingTongLi_Elite", attr = "FencingLevel" },
	{ spec = "JingTongLi", eliteSpec = "JingTongLi_Elite", attr = "SabreLevel" },
	{ spec = "JingTongLi", eliteSpec = "JingTongLi_Elite", attr = "SpearLevel" },
	{ spec = "JingTongLi", eliteSpec = "JingTongLi_Elite", attr = "HiddenWeaponsLevel" },
	{ spec = "JingTongLi", eliteSpec = "JingTongLi_Elite", attr = "OtherWeaponsLevel" },
}

local DIFFICULTY_ICON_PATHS = {
	"/Game/JH/JHNeoUI/UIAssets/HUD/zhujiemian08_nandu0.zhujiemian08_nandu0",
	"/Game/JH/JHNeoUI/UIAssets/HUD/zhujiemian08_nandu1.zhujiemian08_nandu1",
	"/Game/JH/JHNeoUI/UIAssets/HUD/zhujiemian08_nandu2.zhujiemian08_nandu2",
	"/Game/JH/JHNeoUI/UIAssets/HUD/zhujiemian08_nandu3.zhujiemian08_nandu3",
}

local OTHERS_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/others/BPMV_JHConfigOthers.BPMV_JHConfigOthers_C"
local CONFIG_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/BPMV_ConfigView2.BPMV_ConfigView2_C"
local VIDEO_ITEM_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPVE_JHConfigVideoItem2.BPVE_JHConfigVideoItem2_C"
local OTHERS_VIEW_CONSTRUCT_FN = OTHERS_VIEW_CLASS_PATH .. ":Construct"
local CONFIG_VIEW_SHOW_FN = CONFIG_VIEW_CLASS_PATH .. ":EVT_VisualShow"
local CONFIG_VIEW_TAB_SYNC_FN = CONFIG_VIEW_CLASS_PATH .. ":EVT_SyncTabIndex"
local VIDEO_ITEM_SELECTION_FN = VIDEO_ITEM_CLASS_PATH
	.. ":BndEvt__BPVE_JHConfigVideoItem2_CB_Main_K2Node_ComponentBoundEvent_0_OnSelectionChangedEvent__DelegateSignature"
local L10N_UPDATE_FN = "/Script/NeoUI.NeoUIL10NCenter:UpdateLanAndLocal"

local CUSTOM_CATEGORY_ID = 99
local DIFFICULTY_LINE_ID = 200 -- Distinct from GraphicsOptions (99-107) and vanilla Others (CategoryId 1, LineId 0-10)
local OTHERS_TAB_INDEX = 5 -- CT_Contents slot[5] / BTN_Others.TabIndex in BPMV_ConfigView2
local ROW_BOTTOM_PADDING = 5.0

-- Mirror UE4 enum values (see NeoUI_enums.lua / UMG_enums.lua / SlateCore_enums.lua)
local ENeoL10NCode = {
	ZH_Hans = 0,
	ZH_Hant = 1,
	EN = 2,
}

local ESlateVisibility = {
	Visible = 0,
	Collapsed = 1,
	SelfHitTestInvisible = 4,
}

local EUINavigation = {
	Left = 0,
	Right = 1,
	Up = 2,
	Down = 3,
}

local EUINavigationRule = {
	Explicit = 1,
	Stop = 3,
}

local ESelectInfo = {
	Direct = 3,
}

---@class ToyBoxDifficultyOption
---@field label string
---@field value string
---@field mode EDifficultyMode

---@class ToyBoxDifficultyLabels
---@field title string
---@field [integer] string

---@class ToyBoxSlotSnapshot
---@field widget UWidget
---@field padding FMargin?
---@field size FSlateChildSize?
---@field hAlign EHorizontalAlignment?
---@field vAlign EVerticalAlignment?

---@type ToyBoxDifficultyOption[]
local DIFFICULTIES = {
	{ label = "Easy", value = "1", mode = 1 },
	{ label = "Normal", value = "2", mode = 2 },
	{ label = "Hard", value = "3", mode = 3 },
	{ label = "Extreme", value = "4", mode = 4 },
}

---@type table<ENeoL10NCode, ToyBoxDifficultyLabels>
local LABELS_BY_LANG = {
	[ENeoL10NCode.ZH_Hans] = {
		title = "难度",
		[1] = "简单",
		[2] = "普通",
		[3] = "困难",
		[4] = "极难",
	},
	[ENeoL10NCode.ZH_Hant] = {
		title = "難度",
		[1] = "簡單",
		[2] = "普通",
		[3] = "困難",
		[4] = "極難",
	},
	[ENeoL10NCode.EN] = {
		title = "Difficulty",
		[1] = "Easy",
		[2] = "Normal",
		[3] = "Hard",
		[4] = "Extreme",
	},
}

---@type table<string, EDifficultyMode>
local LABEL_TO_MODE = {}
for _, labels in pairs(LABELS_BY_LANG) do
	for _, entry in ipairs(DIFFICULTIES) do
		LABEL_TO_MODE[labels[entry.mode]] = entry.mode
	end
end

---@type ToyBoxLog
local log = function() end

---@type boolean
local othersHooksRegistered = false
---@type boolean
local configViewHooksRegistered = false
---@type boolean
local langHookRegistered = false
---@type boolean
local isSyncing = false

---@type USaveManager?
local cachedSaveManager = nil
---@type UJHExtraDifficultyManager?
local cachedExtraDifficultyMgr = nil
---@type UNPCManager?
local cachedNpcManager = nil
---@type UNPCResManager?
local cachedNpcResManager = nil
---@type UTeamManager?
local cachedTeamManager = nil
---@type UJHGameConfig?
local cachedGameConfig = nil
---@type UBPMV_HUDLow_C?
local cachedHudLow = nil
---@type UBPMV_ConfigView2_C?
local cachedConfigView = nil
---@type UJHNeoUIConfigModuleVM2?
local cachedConfigVM = nil
---@type UBPMV_JHConfigOthers_C?
local cachedOthersView = nil
---@type UClass?
local cachedItemClass = nil
---@type UWidgetBlueprintLibrary?
local cachedWidgetLib = nil
---@type UKismetTextLibrary?
local cachedTextLib = nil
---@type UNeoUIL10NCenter?
local cachedL10n = nil

---@generic T
---@param param RemoteUnrealParam<T>|T
---@return T
local function unwrapParam(param)
	if type(param) == "userdata" then
		---@cast param RemoteUnrealParam<any>
		local ok, value = pcall(function()
			return param:get()
		end)
		if ok then
			return value
		end
	end
	return param
end

---@param value string|FString|FText|FName|any
---@return string
local function toLuaString(value)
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

---@return USaveManager?
local function getSaveManager()
	if cachedSaveManager and cachedSaveManager:IsValid() then
		return cachedSaveManager
	end
	local obj = FindFirstOf("SaveManager") --[[@as USaveManager?]]
	if obj and obj:IsValid() then
		cachedSaveManager = obj
		return obj
	end
	cachedSaveManager = nil
	return nil
end

---@return UJHExtraDifficultyManager?
local function getExtraDifficultyManager()
	if cachedExtraDifficultyMgr and cachedExtraDifficultyMgr:IsValid() then
		return cachedExtraDifficultyMgr
	end
	local obj = FindFirstOf("JHExtraDifficultyManager") --[[@as UJHExtraDifficultyManager?]]
	if obj and obj:IsValid() then
		cachedExtraDifficultyMgr = obj
		return obj
	end
	cachedExtraDifficultyMgr = nil
	return nil
end

---@return UBPMV_HUDLow_C?
local function getHudLow()
	if cachedHudLow and cachedHudLow:IsValid() then
		return cachedHudLow
	end
	local obj = FindFirstOf("BPMV_HUDLow_C") --[[@as UBPMV_HUDLow_C?]]
	if obj and obj:IsValid() then
		cachedHudLow = obj
		return obj
	end
	cachedHudLow = nil
	return nil
end

---@return UJHNeoUIConfigModuleVM2?
local function getConfigVM()
	if cachedConfigVM and cachedConfigVM:IsValid() then
		return cachedConfigVM
	end
	if cachedConfigView and cachedConfigView:IsValid() then
		local ok, vm = pcall(function()
			return cachedConfigView:GetNeoUIVM()
		end)
		if ok and vm and vm:IsValid() then
			---@cast vm UJHNeoUIConfigModuleVM2
			cachedConfigVM = vm
			return vm
		end
	end
	local obj = FindFirstOf("JHNeoUIConfigModuleVM2") --[[@as UJHNeoUIConfigModuleVM2?]]
	if obj and obj:IsValid() then
		cachedConfigVM = obj
		return obj
	end
	cachedConfigVM = nil
	return nil
end

---@param portrait UBPVE_HUD_Portrait_C
---@param mode integer
---@return UTexture2D?
local function loadDifficultyIconTexture(portrait, mode)
	local okSoft, softTex = pcall(function()
		local softPtr = portrait.DifficultyModeImgs[mode]
		if not softPtr then
			return nil
		end
		local okGet, tex = pcall(function()
			return softPtr:Get()
		end)
		if okGet and tex and tex:IsValid() then
			return tex
		end
		local okLoad, loaded = pcall(function()
			return softPtr:LoadSynchronous()
		end)
		if okLoad and loaded and loaded:IsValid() then
			return loaded
		end
		return nil
	end)
	if okSoft and softTex and softTex:IsValid() then
		return softTex
	end

	local path = DIFFICULTY_ICON_PATHS[mode]
	if path then
		local okStatic, tex = pcall(function()
			return StaticFindObject(path)
		end)
		if okStatic and tex and tex:IsValid() then
			---@cast tex UTexture2D
			return tex
		end
		local okAsset, loaded = pcall(function()
			return LoadAsset(path)
		end)
		if okAsset and loaded and loaded:IsValid() then
			---@cast loaded UTexture2D
			return loaded
		end
	end
	return nil
end

---@param hud UBPMV_HUDLow_C
---@param mode integer
local function refreshHudDifficultyIcon(hud, mode)
	local okPortrait, portrait = pcall(function()
		return hud.VE_Portrait
	end)
	if not okPortrait or not portrait or not portrait:IsValid() then
		return
	end
	---@cast portrait UBPVE_HUD_Portrait_C

	-- Keep the portrait's InternalDataObj in sync so EVT_RenderView won't revert the icon.
	pcall(function()
		-- UE4SS accepts Lua strings for FString parameters at runtime.
		---@diagnostic disable-next-line: param-type-mismatch
		portrait:SetValueSafe_Int32("difficulty_index", mode - 1)
	end)

	local okImg, img = pcall(function()
		return portrait.IMG_DifficultyMode
	end)
	if not okImg or not img or not img:IsValid() then
		return
	end

	-- Load explicitly because UJHNeoUIHUDPortraitVE::RenderDifficultyMode only calls TSoftObjectPtr::Get().
	local tex = loadDifficultyIconTexture(portrait, mode)
	if tex then
		pcall(function()
			img:SetBrushFromTexture(tex, false)
		end)
	else
		pcall(function()
			portrait:RenderDifficultyMode(img, mode - 1)
		end)
	end
end

---@return boolean
local function isDifficultyQuirksEnabled()
	if not ModRef then
		return false
	end
	-- Types.lua omits the VariableName parameter on ModRef:GetSharedVariable.
	---@diagnostic disable-next-line: redundant-parameter
	return ModRef:GetSharedVariable("DifficultyQuirks_Enabled") == true
end

---@param hud UBPMV_HUDLow_C
---@param mode integer
local function refreshHudEdbHint(hud, mode)
	local okHint, hint = pcall(function()
		return hud.IMG_EDBHint
	end)
	if not okHint or not hint or not hint:IsValid() then
		return
	end
	local show = false
	if mode == EXTREME_DIFFICULTY then
		if isDifficultyQuirksEnabled() then
			show = true
		else
			local edbMgr = getExtraDifficultyManager()
			if edbMgr then
				local okNum, count = pcall(function()
					return #edbMgr.CurrentExtraDifficultyBuffIds
				end)
				show = okNum and type(count) == "number" and count > 0
			end
		end
	end
	pcall(function()
		hint:SetVisibility(show and ESlateVisibility.SelfHitTestInvisible or ESlateVisibility.Collapsed)
	end)
end

---@param mode integer
local function refreshHud(mode)
	local hud = getHudLow()
	if not hud then
		return
	end
	refreshHudDifficultyIcon(hud, mode)
	refreshHudEdbHint(hud, mode)
end

local function refreshConfigOthers()
	local configVM = getConfigVM()
	if not configVM then
		return
	end
	pcall(function()
		configVM:UpdateEntryInfo(false)
	end)
end

---@return UNPCManager?
local function getNpcManager()
	if cachedNpcManager and cachedNpcManager:IsValid() then
		return cachedNpcManager
	end
	local obj = FindFirstOf("NPCManager") --[[@as UNPCManager?]]
	if obj and obj:IsValid() then
		cachedNpcManager = obj
		return obj
	end
	cachedNpcManager = nil
	return nil
end

---@return UNPCResManager?
local function getNpcResManager()
	if cachedNpcResManager and cachedNpcResManager:IsValid() then
		return cachedNpcResManager
	end
	local obj = FindFirstOf("NPCResManager") --[[@as UNPCResManager?]]
	if obj and obj:IsValid() then
		cachedNpcResManager = obj
		return obj
	end
	cachedNpcResManager = nil
	return nil
end

---@return UTeamManager?
local function getTeamManager()
	if cachedTeamManager and cachedTeamManager:IsValid() then
		return cachedTeamManager
	end
	local obj = FindFirstOf("TeamManager") --[[@as UTeamManager?]]
	if obj and obj:IsValid() then
		cachedTeamManager = obj
		return obj
	end
	cachedTeamManager = nil
	return nil
end

---@return UJHGameConfig?
local function getGameConfig()
	if cachedGameConfig and cachedGameConfig:IsValid() then
		return cachedGameConfig
	end
	local gi = UEHelpers.GetGameInstance()
	if gi and gi:IsValid() then
		---@cast gi UJHGameInstance
		local ok, cfg = pcall(function()
			return gi:GetGameConfig()
		end)
		if ok and cfg and cfg:IsValid() then
			---@cast cfg UJHGameConfig
			cachedGameConfig = cfg
			return cfg
		end
		local okField, fieldCfg = pcall(function()
			return gi.GameConfig
		end)
		if okField and fieldCfg and fieldCfg:IsValid() then
			cachedGameConfig = fieldCfg
			return fieldCfg
		end
	end
	local obj = FindFirstOf("BP_JHGameConfig_C") --[[@as UJHGameConfig?]]
	if obj and obj:IsValid() then
		cachedGameConfig = obj
		return obj
	end
	cachedGameConfig = nil
	return nil
end

---@param mode integer
---@return ToyBoxDifficultyMultipliers?
local function getDifficultySpec(mode)
	local cfg = getGameConfig()
	if not cfg then
		log("Warning: UJHGameConfig not found.")
		return nil
	end
	local ok, rawSpec = pcall(function()
		return cfg.Difficultys:Find(mode)
	end)
	if not ok then
		log(string.format("Warning: Difficultys:Find(%d) failed: %s", mode, tostring(rawSpec)))
		return nil
	end
	local spec = unwrapParam(rawSpec)
	if not spec then
		log(string.format("Warning: Difficultys:Find(%d) returned nil.", mode))
		return nil
	end
	local okRead, out = pcall(function()
		return {
			JingMaiPoint = spec.JingMaiPoint,
			Strength = spec.Strength,
			Constitution = spec.Constitution,
			Agility = spec.Agility,
			BaseNeiLi = spec.BaseNeiLi,
			JingTongLi = spec.JingTongLi,
			JingMaiPoint_Elite = spec.JingMaiPoint_Elite,
			Strength_Elite = spec.Strength_Elite,
			Constitution_Elite = spec.Constitution_Elite,
			Agility_Elite = spec.Agility_Elite,
			BaseNeiLi_Elite = spec.BaseNeiLi_Elite,
			JingTongLi_Elite = spec.JingTongLi_Elite,
		}
	end)
	if not okRead or type(out.Strength) ~= "number" then
		log(string.format("Warning: failed to read DifficultySpec fields for mode %d: %s", mode, tostring(out)))
		return nil
	end
	return out
end

---@return table<integer, boolean>
local function collectTeamNpcIds()
	---@type table<integer, boolean>
	local ids = {}
	local teamMgr = getTeamManager()
	if not teamMgr then
		return ids
	end
	for _, listName in ipairs({ "TeamInfos", "FightTeamInfos", "RingFightTeamInfos" }) do
		pcall(function()
			local list = teamMgr[listName]
			if not list then
				return
			end
			list:ForEach(function(_, elem)
				local info = unwrapParam(elem) --[[@as UTeamInfo?]]
				if info and info:IsValid() then
					local npcId = info.NPCId
					if type(npcId) == "number" then
						ids[npcId] = true
					end
				end
			end)
		end)
	end
	return ids
end

local LOG2_E = 1.4426950408889634 -- 0x1456ed654 (0x3fb8aa3b)

---@param x number
---@param exp number
---@return number
local function safePow(x, exp)
	if x <= 0 then
		return 0
	end
	return x ^ exp
end

---@param x number
---@return number
local function calcTurnRate(x)
	if x <= 0 then
		return 0
	end
	return math.log(x) * LOG2_E * 70.0
end

---@param x number
---@return number
local function calcActionPoint(x)
	return safePow(0.4 * x, 0.2) + 2.0
end

-- Exact GE_Derived additive MMC formulas (0x140f8b6c0..0x140f8e180).
-- Only CurrentValue is adjusted here because GE_Derived is an Infinite GameplayEffect;
-- leaving BaseValue untouched avoids double-counting when combat ASC re-evaluates it.
---@type { source: string, target: string, calc: fun(x: number): number }[]
local DERIVED_ATTR_DELTAS = {
	{
		source = "Constitution",
		target = "MaxHealth",
		calc = function(n)
			return 25.0 * n
		end,
	},
	{
		source = "NeiLi",
		target = "MaxMana",
		calc = function(n)
			return 30.0 * n
		end,
	},
	{
		source = "Strength",
		target = "AttackPower",
		calc = function(n)
			return 5.0 * safePow(n, 0.9)
		end,
	},
	{
		source = "Constitution",
		target = "Defense",
		calc = function(n)
			return 3.0 * n
		end,
	},
	{
		source = "Strength",
		target = "Crit",
		calc = function(n)
			return safePow(n, 0.6)
		end,
	},
	{
		source = "Agility",
		target = "Dodge",
		calc = function(n)
			return safePow(n, 0.4)
		end,
	},
	{ source = "NeiLi", target = "TurnRate", calc = calcTurnRate },
	{ source = "Agility", target = "ActionPoint", calc = calcActionPoint },
}

---@param attrSet UJHAttributeSet
---@param oldCore table<string, number>
---@param newCore table<string, number>
local function applyDerivedStatDeltas(attrSet, oldCore, newCore)
	for i = 1, #DERIVED_ATTR_DELTAS do
		local d = DERIVED_ATTR_DELTAS[i]
		local oldSrc = oldCore[d.source]
		local newSrc = newCore[d.source]
		if type(oldSrc) == "number" and type(newSrc) == "number" and oldSrc ~= newSrc then
			local delta = d.calc(newSrc) - d.calc(oldSrc)
			if delta ~= 0 then
				pcall(function()
					local target = attrSet[d.target]
					if not target or type(target.CurrentValue) ~= "number" then
						return
					end
					local oldCur = target.CurrentValue
					local newCur = oldCur + delta
					target.CurrentValue = newCur

					-- Keep Health/Mana synced with MaxHealth/MaxMana when full (or clamped when below).
					local poolName = d.target == "MaxHealth" and "Health" or (d.target == "MaxMana" and "Mana" or nil)
					if poolName then
						local pool = attrSet[poolName]
						if pool and type(pool.CurrentValue) == "number" then
							if math.abs(pool.CurrentValue - oldCur) <= 0.5 then
								pool.CurrentValue = newCur
							elseif pool.CurrentValue > newCur then
								pool.CurrentValue = newCur
							end
						end
					end
				end)
			end
		end
	end
end

---@param oldMode integer
---@param newMode integer
local function rescaleCachedNPCs(oldMode, newMode)
	if oldMode == newMode then
		return
	end
	local oldSpec = getDifficultySpec(oldMode)
	local newSpec = getDifficultySpec(newMode)
	if not oldSpec or not newSpec then
		log(
			string.format(
				"Warning: failed to read DifficultySpec for %d -> %d; skipping NPC rescaling.",
				oldMode,
				newMode
			)
		)
		return
	end

	local npcMgr = getNpcManager()
	if not npcMgr then
		return
	end
	local npcResMgr = getNpcResManager()
	local npcTable = npcResMgr and npcResMgr.NPCTable or nil

	local teamIds = collectTeamNpcIds()
	local rescaled = 0

	-- Core attributes (0x141236f82..0x141237047) use exact additive delta base * (newMult - oldMult)
	-- so flat meridian/pill/quest bonuses stay intact (verified 3552/3552 stats across 888 NPCs).
	-- Weapon masteries are randomized at creation (0x14125b990), so they fall back to newMult / oldMult.
	local ok, err = pcall(function()
		npcMgr.NPCInfos:ForEach(function(keyParam, valParam)
			local npcId = unwrapParam(keyParam)
			local info = unwrapParam(valParam) --[[@as UTeamInfo?]]
			if type(npcId) ~= "number" or not info or not info:IsValid() then
				return
			end
			if FORCED_NORMAL_NPC_IDS[npcId] or teamIds[npcId] then
				return
			end
			local attrSet = info.AttributeSet
			if not attrSet or not attrSet:IsValid() then
				return
			end

			local row = nil
			local isElite = false
			if npcTable ~= nil and npcTable:IsValid() then
				local okRow, found = pcall(function()
					return npcTable:FindRow(tostring(npcId))
				end)
				if okRow and found then
					row = found
					if type(row.EliteAttributeMultiplier) == "number" then
						isElite = row.EliteAttributeMultiplier >= ELITE_MULTIPLIER_THRESHOLD
					end
				end
			end

			---@type table<string, number>
			local oldCore = {}
			---@type table<string, number>
			local newCore = {}

			for i = 1, #SCALED_ATTR_FIELDS do
				local entry = SCALED_ATTR_FIELDS[i]
				local fieldName = isElite and entry.eliteSpec or entry.spec
				local oldMult = oldSpec[fieldName]
				local newMult = newSpec[fieldName]
				if type(oldMult) == "number" and oldMult > 0 and type(newMult) == "number" and oldMult ~= newMult then
					pcall(function()
						local attr = attrSet[entry.attr]
						if not attr then
							return
						end
						local curBase = attr.BaseValue
						local curVal = attr.CurrentValue
						if entry.base and type(curVal) == "number" then
							oldCore[entry.attr] = curVal
						end
						if entry.base and row and type(row[entry.base]) == "number" then
							local delta = row[entry.base] * (newMult - oldMult)
							if type(curBase) == "number" then
								attr.BaseValue = curBase + delta
							end
							if type(curVal) == "number" then
								local nextVal = curVal + delta
								attr.CurrentValue = nextVal
								newCore[entry.attr] = nextVal
							end
						else
							local ratio = newMult / oldMult
							if type(curBase) == "number" then
								attr.BaseValue = curBase * ratio
							end
							if type(curVal) == "number" then
								local nextVal = curVal * ratio
								attr.CurrentValue = nextVal
								if entry.base then
									newCore[entry.attr] = nextVal
								end
							end
						end
					end)
				end
			end

			-- Practically only for visual purposes (e.g. Observe UI): battle and save/load
			-- recalculate derived stats from the core attributes via GE_Derived anyway.
			applyDerivedStatDeltas(attrSet, oldCore, newCore)

			local jmpField = isElite and "JingMaiPoint_Elite" or "JingMaiPoint"
			local oldJmp = oldSpec[jmpField]
			local newJmp = newSpec[jmpField]
			if type(oldJmp) == "number" and oldJmp > 0 and type(newJmp) == "number" and oldJmp ~= newJmp then
				pcall(function()
					if type(info.JingMaiPoint) == "number" and info.JingMaiPoint > 0 then
						info.JingMaiPoint = math.floor(info.JingMaiPoint * (newJmp / oldJmp))
					end
				end)
			end

			rescaled = rescaled + 1
		end)
	end)

	if not ok then
		log("Warning: failed to rescale cached NPCs:", tostring(err))
		return
	end
	log(string.format("Rescaled %d cached NPCs (%d -> %d).", rescaled, oldMode, newMode))
end

---@param saveMgr USaveManager
local function resetExtraDifficultyQuirks(saveMgr)
	local edbMgr = getExtraDifficultyManager()
	if not edbMgr then
		return
	end

	local hadQuirks = false
	local okCount, count = pcall(function()
		return #edbMgr.CurrentExtraDifficultyBuffIds
	end)
	if okCount and type(count) == "number" and count > 0 then
		hadQuirks = true
	end

	local hadEd9Level = false
	local okEd9, ed9Level = pcall(function()
		return saveMgr:GetED9Level()
	end)
	if okEd9 and type(ed9Level) == "number" and ed9Level ~= 0 then
		hadEd9Level = true
	end

	if not hadQuirks and not hadEd9Level then
		return
	end

	if hadQuirks then
		local okEmpty, err = pcall(function()
			edbMgr.CurrentExtraDifficultyBuffIds:Empty()
		end)
		if not okEmpty then
			log("Warning: failed to clear CurrentExtraDifficultyBuffIds:", tostring(err))
		end
	end

	if hadEd9Level then
		pcall(function()
			saveMgr:SetED9Level(0)
		end)
	end

	-- UJHExtraDifficultyManager keeps an unreflected cache at +0x30 that HasActingBuff (0x14116eb50)
	-- reads instead of CurrentExtraDifficultyBuffIds (+0x40) without checking DifficultyMode.
	-- Calling Line7/Line6 HandleSelectionChanged() at index 0 invokes RemoveEDB -> RebuildCache()
	-- (0x141172e00) even when the ID is already absent, without touching bHostileNeiGong or locks.
	local othersView = cachedOthersView
	if not othersView or not othersView:IsValid() then
		othersView = FindFirstOf("BPMV_JHConfigOthers_C") --[[@as UBPMV_JHConfigOthers_C?]]
		if othersView and othersView:IsValid() then
			cachedOthersView = othersView
		end
	end

	local rebuilt = false
	if othersView and othersView:IsValid() then
		local okLine7, line7 = pcall(function()
			return othersView.Line7
		end)
		if okLine7 and line7 and line7:IsValid() and line7.CB_Main and line7.CB_Main:IsValid() then
			local okCb, err = pcall(function()
				line7.CB_Main:SetSelectedIndex(0)
				line7:HandleSelectionChanged()
			end)
			if okCb then
				rebuilt = true
			else
				log("Warning: failed to rebuild EDB cache via Line7:", tostring(err))
			end
		end

		if hadEd9Level then
			local okLine6, line6 = pcall(function()
				return othersView.Line6
			end)
			if okLine6 and line6 and line6:IsValid() and line6.CB_Main and line6.CB_Main:IsValid() then
				pcall(function()
					line6.CB_Main:SetSelectedIndex(0)
					line6:HandleSelectionChanged()
				end)
			end
		end
	end

	if rebuilt then
		log("Cleared active Difficulty Quirks and rebuilt cache.")
	else
		log("Warning: cleared Difficulty Quirks, but could not rebuild native cache (Settings -> Others not loaded).")
	end
end

---@return string
local function getCurrentLevelName()
	local world = UEHelpers.GetWorldContextObject()
	if not world or not world:IsValid() then
		return ""
	end
	local statics = UEHelpers.GetGameplayStatics()
	if not statics or not statics:IsValid() then
		return ""
	end
	local ok, name = pcall(function()
		return statics:GetCurrentLevelName(world, true)
	end)
	if not ok or name == nil then
		return ""
	end
	if type(name) == "string" then
		return name
	end
	local okStr, str = pcall(function()
		return name:ToString()
	end)
	if okStr and type(str) == "string" then
		return str
	end
	return ""
end

---@return { label: string, value: string }[]
function M.getDifficulties()
	local out = {}
	for i = 1, #DIFFICULTIES do
		local entry = DIFFICULTIES[i]
		out[i] = { label = entry.label, value = entry.value }
	end
	return out
end

---@return boolean
function M.isSaveLoaded()
	if not getSaveManager() then
		return false
	end
	local levelName = getCurrentLevelName()
	return levelName ~= "" and levelName ~= TITLE_MAP_NAME
end

---@return EDifficultyMode?
function M.getCurrentDifficulty()
	if not M.isSaveLoaded() then
		return nil
	end
	local saveMgr = getSaveManager()
	if not saveMgr then
		return nil
	end
	local ok, mode = pcall(function()
		return saveMgr:GetDifficultyMode()
	end)
	if not ok or type(mode) ~= "number" then
		return nil
	end
	if mode == 0 then
		return DEFAULT_DIFFICULTY
	end
	return mode
end

---@param mode EDifficultyMode|string
---@return boolean
function M.setDifficulty(mode)
	local numMode = math.floor(tonumber(mode) or -1)
	if numMode < MIN_DIFFICULTY or numMode > MAX_DIFFICULTY then
		log("Invalid difficulty mode:", tostring(mode))
		return false
	end
	if not M.isSaveLoaded() then
		log("Cannot change difficulty: no save is loaded")
		return false
	end
	local saveMgr = getSaveManager()
	if not saveMgr then
		log("Cannot change difficulty: SaveManager not found")
		return false
	end
	local oldMode = M.getCurrentDifficulty()
	local ok, err = pcall(function()
		saveMgr:SetDifficultyMode(numMode)
	end)
	if not ok then
		log("Failed to set difficulty:", tostring(err))
		return false
	end
	if oldMode and oldMode ~= numMode then
		rescaleCachedNPCs(oldMode, numMode)
	end
	if numMode ~= EXTREME_DIFFICULTY then
		resetExtraDifficultyQuirks(saveMgr)
	end
	refreshHud(numMode)
	refreshConfigOthers()
	local label = DIFFICULTIES[numMode] and DIFFICULTIES[numMode].label or tostring(numMode)
	log(string.format("Set difficulty to %s (%d)", label, numMode))
	return true
end

---@return UClass?
local function getVideoItemClass()
	if cachedItemClass and cachedItemClass:IsValid() then
		return cachedItemClass
	end
	local obj = StaticFindObject(VIDEO_ITEM_CLASS_PATH) --[[@as UClass?]]
	if obj and obj:IsValid() then
		cachedItemClass = obj
		return obj
	end
	cachedItemClass = nil
	return nil
end

---@return UWidgetBlueprintLibrary?
local function getWidgetLib()
	if cachedWidgetLib and cachedWidgetLib:IsValid() then
		return cachedWidgetLib
	end
	local obj = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") --[[@as UWidgetBlueprintLibrary?]]
	if obj and obj:IsValid() then
		cachedWidgetLib = obj
		return obj
	end
	cachedWidgetLib = nil
	return nil
end

---@return UKismetTextLibrary?
local function getTextLib()
	if cachedTextLib and cachedTextLib:IsValid() then
		return cachedTextLib
	end
	local obj = StaticFindObject("/Script/Engine.Default__KismetTextLibrary") --[[@as UKismetTextLibrary?]]
	if obj and obj:IsValid() then
		cachedTextLib = obj
		return obj
	end
	cachedTextLib = nil
	return nil
end

---@return UNeoUIL10NCenter?
local function getL10nCenter()
	if cachedL10n and cachedL10n:IsValid() then
		return cachedL10n
	end
	local obj = StaticFindObject("/Script/NeoUI.Default__NeoUIL10NCenter") --[[@as UNeoUIL10NCenter?]]
	if obj and obj:IsValid() then
		cachedL10n = obj
		return obj
	end
	cachedL10n = nil
	return nil
end

---@return ENeoL10NCode
local function getCurrentLangCode()
	local l10n = getL10nCenter()
	if l10n then
		local ok, code = pcall(function()
			return l10n:L10N_CurLanCode()
		end)
		if ok and code ~= nil then
			return code
		end
	end
	return ENeoL10NCode.EN
end

---@return ToyBoxDifficultyLabels
local function getLabels()
	local langCode = getCurrentLangCode()
	return LABELS_BY_LANG[langCode] or LABELS_BY_LANG[ENeoL10NCode.EN]
end

---@param othersView UBPMV_JHConfigOthers_C
---@return UWidget?
local function findFirstNativeLine(othersView)
	local candidates = {
		othersView.Line0,
		othersView.Line1,
		othersView.Line2,
		othersView.Line3,
		othersView.Line4,
		othersView.Line5,
	}
	for i = 1, #candidates do
		local line = candidates[i]
		if line and line:IsValid() then
			return line
		end
	end
	return nil
end

---@param verticalBox UVerticalBox
---@return UBPVE_JHConfigVideoItem2_C?
local function findDifficultyItem(verticalBox)
	local count = verticalBox:GetChildrenCount()
	---@cast count integer
	for i = 0, count - 1 do
		local child = verticalBox:GetChildAt(i)
		if child and child:IsValid() then
			---@cast child UBPVE_JHConfigVideoItem2_C
			local ok, matches = pcall(function()
				return child.CategoryId == CUSTOM_CATEGORY_ID and child.LineId == DIFFICULTY_LINE_ID
			end)
			if ok and matches then
				return child
			end
		end
	end
	return nil
end

---@param child UWidget
---@return ToyBoxSlotSnapshot
local function snapshotChildSlot(child)
	---@type ToyBoxSlotSnapshot
	local snap = { widget = child }
	local ok, slot = pcall(function()
		return child.Slot
	end)
	if not ok or not slot or not slot:IsValid() then
		return snap
	end
	---@cast slot UVerticalBoxSlot
	local okPad, p = pcall(function()
		local pad = slot.Padding
		return { Left = pad.Left, Top = pad.Top, Right = pad.Right, Bottom = pad.Bottom }
	end)
	if okPad then
		snap.padding = p
	end
	local okSize, sz = pcall(function()
		local s = slot.Size
		return { Value = s.Value, SizeRule = s.SizeRule }
	end)
	if okSize then
		snap.size = sz
	end
	local okH, h = pcall(function()
		return slot.HorizontalAlignment
	end)
	if okH then
		snap.hAlign = h
	end
	local okV, v = pcall(function()
		return slot.VerticalAlignment
	end)
	if okV then
		snap.vAlign = v
	end
	return snap
end

---@param slot UVerticalBoxSlot?
---@param snap ToyBoxSlotSnapshot
local function applySlotSnapshot(slot, snap)
	if not slot or not slot:IsValid() then
		return
	end
	if snap.padding then
		pcall(function()
			slot:SetPadding(snap.padding)
		end)
	end
	if snap.size then
		pcall(function()
			slot:SetSize(snap.size)
		end)
	end
	if snap.hAlign ~= nil then
		pcall(function()
			slot:SetHorizontalAlignment(snap.hAlign)
		end)
	end
	if snap.vAlign ~= nil then
		pcall(function()
			slot:SetVerticalAlignment(snap.vAlign)
		end)
	end
end

---@param parentBox UVerticalBox
---@param item UBPVE_JHConfigVideoItem2_C
local function ensureItemAtTop(parentBox, item)
	local count = parentBox:GetChildrenCount()
	---@cast count integer
	if count > 0 then
		local first = parentBox:GetChildAt(0)
		if first and first:IsValid() and first:GetAddress() == item:GetAddress() then
			return
		end
	end

	---@type ToyBoxSlotSnapshot[]
	local existing = {}
	local itemAddr = item:GetAddress()
	for i = 0, count - 1 do
		local child = parentBox:GetChildAt(i)
		if child and child:IsValid() and child:GetAddress() ~= itemAddr then
			existing[#existing + 1] = snapshotChildSlot(child)
		end
	end

	parentBox:ClearChildren()

	local diffSlot = parentBox:AddChildToVerticalBox(item) --[[@as UVerticalBoxSlot?]]
	if diffSlot and diffSlot:IsValid() then
		diffSlot:SetPadding({ Left = 0.0, Top = 0.0, Right = 0.0, Bottom = ROW_BOTTOM_PADDING })
	end

	for i = 1, #existing do
		local snap = existing[i]
		local slot = parentBox:AddChildToVerticalBox(snap.widget) --[[@as UVerticalBoxSlot?]]
		applySlotSnapshot(slot, snap)
	end
end

---@param item UBPVE_JHConfigVideoItem2_C
local function syncDifficultyItem(item)
	local cb = item.CB_Main
	if not cb or not cb:IsValid() then
		return
	end

	local labels = getLabels()
	local currentMode = M.getCurrentDifficulty() or DEFAULT_DIFFICULTY
	local currentLabel = labels[currentMode] or labels[DEFAULT_DIFFICULTY]

	local textLib = getTextLib()
	if textLib and item.TXT_Title and item.TXT_Title:IsValid() then
		-- UE4SS accepts Lua strings for FString parameters at runtime.
		---@diagnostic disable-next-line: param-type-mismatch
		local titleText = textLib:Conv_StringToText(labels.title)
		---@cast titleText FText
		item.TXT_Title:SetText(titleText)
	end

	isSyncing = true
	local ok, err = pcall(function()
		local needsRebuild = cb:GetOptionCount() ~= #DIFFICULTIES
		if not needsRebuild then
			for i = 1, #DIFFICULTIES do
				local entry = DIFFICULTIES[i]
				if toLuaString(cb:GetOptionAtIndex(i - 1)) ~= labels[entry.mode] then
					needsRebuild = true
					break
				end
			end
		end

		if needsRebuild then
			cb:ClearOptions()
			for i = 1, #DIFFICULTIES do
				local entry = DIFFICULTIES[i]
				---@diagnostic disable-next-line: param-type-mismatch
				cb:AddOption(labels[entry.mode])
			end
		end

		---@diagnostic disable-next-line: param-type-mismatch
		cb:SetSelectedOption(currentLabel)
	end)
	isSyncing = false

	if not ok then
		log("Failed to sync Difficulty dropdown:", tostring(err))
	end
end

---@param othersView UBPMV_JHConfigOthers_C?
local function injectOrSync(othersView)
	if not othersView or not othersView:IsValid() then
		return
	end
	cachedOthersView = othersView

	local firstLine = findFirstNativeLine(othersView)
	if not firstLine then
		return
	end

	local parentBox = firstLine:GetParent()
	if not parentBox or not parentBox:IsValid() then
		return
	end
	---@cast parentBox UVerticalBox

	local item = findDifficultyItem(parentBox)
	if not M.isSaveLoaded() then
		if item then
			item:SetVisibility(ESlateVisibility.Collapsed)
			pcall(function()
				firstLine:SetNavigationRuleBase(EUINavigation.Up, EUINavigationRule.Stop)
			end)
		end
		return
	end

	if not item then
		local itemClass = getVideoItemClass()
		local widgetLib = getWidgetLib()
		if not itemClass or not widgetLib then
			log("Difficulty dropdown dependencies not loaded.")
			return
		end
		local owningPlayer = othersView:GetOwningPlayer() --[[@as APlayerController]]
		item = widgetLib:Create(othersView, itemClass, owningPlayer) --[[@as UBPVE_JHConfigVideoItem2_C?]]
		if not item or not item:IsValid() then
			log("Failed to create Difficulty item widget.")
			return
		end

		item.CategoryId = CUSTOM_CATEGORY_ID
		item.LineId = DIFFICULTY_LINE_ID
		ensureItemAtTop(parentBox, item)
		log("Added Difficulty dropdown to Others settings tab.")
	else
		ensureItemAtTop(parentBox, item)
		item:SetVisibility(ESlateVisibility.Visible)
	end

	syncDifficultyItem(item)

	pcall(function()
		item:SetNavigationRuleBase(EUINavigation.Up, EUINavigationRule.Stop)
		item:SetNavigationRuleBase(EUINavigation.Left, EUINavigationRule.Stop)
		item:SetNavigationRuleBase(EUINavigation.Right, EUINavigationRule.Stop)
		item:SetNavigationRuleExplicit(EUINavigation.Down, firstLine)
		firstLine:SetNavigationRuleExplicit(EUINavigation.Up, item)
	end)
end

local function syncCachedView()
	if not cachedOthersView or not cachedOthersView:IsValid() then
		cachedOthersView = FindFirstOf("BPMV_JHConfigOthers_C") --[[@as UBPMV_JHConfigOthers_C?]]
	end
	if not cachedOthersView or not cachedOthersView:IsValid() then
		return
	end
	local ok, err = pcall(injectOrSync, cachedOthersView)
	if not ok then
		log("Failed to sync Others settings view:", tostring(err))
	end
end

---@return boolean
local function ensureLangHookRegistered()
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
		ExecuteInGameThread(syncCachedView)
	end)
	langHookRegistered = true
	return true
end

---@return boolean
local function ensureConfigViewHooksRegistered()
	if configViewHooksRegistered then
		return true
	end
	local showFn = StaticFindObject(CONFIG_VIEW_SHOW_FN)
	local tabFn = StaticFindObject(CONFIG_VIEW_TAB_SYNC_FN)
	if not showFn or not showFn:IsValid() or not tabFn or not tabFn:IsValid() then
		return false
	end

	---@param Context RemoteUnrealParam<UBPMV_ConfigView2_C>|UBPMV_ConfigView2_C
	RegisterHook(CONFIG_VIEW_SHOW_FN, function(Context)
		local configView = unwrapParam(Context)
		if configView and configView:IsValid() then
			cachedConfigView = configView
		end
		ExecuteInGameThread(syncCachedView)
	end)

	---@param Context RemoteUnrealParam<UBPMV_ConfigView2_C>|UBPMV_ConfigView2_C
	---@param TabIndex RemoteUnrealParam<integer>|integer
	RegisterHook(CONFIG_VIEW_TAB_SYNC_FN, function(Context, TabIndex)
		local configView = unwrapParam(Context)
		if configView and configView:IsValid() then
			cachedConfigView = configView
		end
		if unwrapParam(TabIndex) == OTHERS_TAB_INDEX then
			ExecuteInGameThread(syncCachedView)
		end
	end)

	configViewHooksRegistered = true
	return true
end

---@return boolean
local function ensureOthersHooksRegistered()
	if othersHooksRegistered then
		return true
	end
	local constructFn = StaticFindObject(OTHERS_VIEW_CONSTRUCT_FN)
	local selectionFn = StaticFindObject(VIDEO_ITEM_SELECTION_FN)
	if not constructFn or not constructFn:IsValid() or not selectionFn or not selectionFn:IsValid() then
		return false
	end

	---@param Context RemoteUnrealParam<UBPMV_JHConfigOthers_C>|UBPMV_JHConfigOthers_C
	RegisterHook(OTHERS_VIEW_CONSTRUCT_FN, function(Context)
		local othersView = unwrapParam(Context)
		local ok, err = pcall(injectOrSync, othersView)
		if not ok then
			log("Construct hook error:", tostring(err))
		end
	end)

	---@param Context RemoteUnrealParam<UBPVE_JHConfigVideoItem2_C>|UBPVE_JHConfigVideoItem2_C
	---@param SelectedItem RemoteUnrealParam<FString>|FString
	---@param SelectionType RemoteUnrealParam<ESelectInfo>|ESelectInfo
	RegisterHook(VIDEO_ITEM_SELECTION_FN, function(Context, SelectedItem, SelectionType)
		if isSyncing then
			return
		end
		local item = unwrapParam(Context)
		if not item or not item:IsValid() then
			return
		end
		local okId, matches = pcall(function()
			return item.CategoryId == CUSTOM_CATEGORY_ID and item.LineId == DIFFICULTY_LINE_ID
		end)
		if not okId or not matches then
			return
		end
		if unwrapParam(SelectionType) == ESelectInfo.Direct then
			return
		end
		local selectedLabel = toLuaString(unwrapParam(SelectedItem))
		local mode = LABEL_TO_MODE[selectedLabel]
		if not mode then
			return
		end
		M.setDifficulty(mode)
		syncDifficultyItem(item)
	end)

	othersHooksRegistered = true
	log("Registered Others settings hooks.")
	return true
end

---@return boolean
local function ensureHooksRegistered()
	ensureLangHookRegistered()
	ensureConfigViewHooksRegistered()
	return ensureOthersHooksRegistered()
end

---@param logger ToyBoxLog
function M.enable(logger)
	log = logger

	-- Keep listener active in case BPMV_JHConfigOthers_C is recreated across map/UI reloads.
	-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
	---@param obj UBPMV_JHConfigOthers_C
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject("/Script/JH.JHNeoUIConfig_OthersView", function(obj)
		ExecuteInGameThread(function()
			ensureHooksRegistered()
			local ok, err = pcall(injectOrSync, obj)
			if not ok then
				log("NotifyOnNewObject error:", tostring(err))
			end
		end)
	end)

	ExecuteInGameThread(function()
		if ensureHooksRegistered() then
			syncCachedView()
		end
	end)

	log("Initialized difficulty dropdown tweak.")
end

return M
