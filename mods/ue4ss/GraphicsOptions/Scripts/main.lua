local UEHelpers = require("UEHelpers")

local VIDEO_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPMV_JHConfigVideo.BPMV_JHConfigVideo_C"
local VIDEO_ITEM_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPVE_JHConfigVideoItem2.BPVE_JHConfigVideoItem2_C"
local VIDEO_VIEW_CONSTRUCT_FN = VIDEO_VIEW_CLASS_PATH .. ":Construct"
local VIDEO_ITEM_SELECTION_FN = VIDEO_ITEM_CLASS_PATH
	.. ":BndEvt__BPVE_JHConfigVideoItem2_CB_Main_K2Node_ComponentBoundEvent_0_OnSelectionChangedEvent__DelegateSignature"

local CUSTOM_CATEGORY_ID = 99
local VIDEO_TAB_INDEX = 1 -- CT_Contents slot[1] / BTN_Video.TabIndex in BPMV_ConfigView2

local QUALITY_PRESET_HIGH = "High"
local QUALITY_PRESET_LOW = "Low"
local QUALITY_PRESET_CUSTOM = "Custom"

local SCALE_PRESET_50 = "50"
local SCALE_PRESET_75 = "75"
local SCALE_PRESET_100 = "100"

local LEVEL_PRESET_LOW = "Low"
local LEVEL_PRESET_MEDIUM = "Medium"
local LEVEL_PRESET_HIGH = "High"
local LEVEL_PRESET_EPIC = "Epic"
local LEVEL_PRESET_CUSTOM = "Custom"

local AA_PRESET_OFF = "Off"
local AA_PRESET_LOW = "Low"
local AA_PRESET_MEDIUM = "Medium"
local AA_PRESET_HIGH = "High"

local FPS_PRESET_30 = "30"
local FPS_PRESET_60 = "60"
local FPS_PRESET_NONE = "None"

---@alias QualityPresetKey "High"|"Low"|"Custom"
---@alias ResolutionScaleKey "50"|"75"|"100"
---@alias ScalabilityLevelKey "Low"|"Medium"|"High"|"Epic"|"Custom"
---@alias AntiAliasingKey "Off"|"Low"|"Medium"|"High"
---@alias FpsLimitKey "30"|"60"|"None"

---@class QualityPreset
---@field ResolutionQuality number
---@field ViewDistanceQuality integer
---@field AntiAliasingQuality integer
---@field ShadowQuality integer
---@field PostProcessQuality integer
---@field TextureQuality integer
---@field EffectsQuality integer
---@field FoliageQuality integer
---@field ShadingQuality integer

---@class RowLabels
---@field Title string
---@field [string] string

---@class CustomRowDef
---@field name string
---@field lineId integer
---@field order string[]
---@field getOptions? fun(currentKey: string): string[]
---@field labelsByLang table<ENeoL10NCode, RowLabels>
---@field labelToKey? table<string, string>
---@field detect fun(gus: UGameUserSettings?): string
---@field apply fun(presetKey: string)

-- Mirror UE4 enum values (see NeoUI_enums.lua / SlateCore_enums.lua)
local ENeoL10NCode = {
	ZH_Hans = 0,
	ZH_Hant = 1,
	EN = 2,
	ENeoL10NCode_MAX = 3,
}

local EUINavigation = {
	Left = 0,
	Right = 1,
	Up = 2,
	Down = 3,
	Next = 4,
	Previous = 5,
	Num = 6,
	Invalid = 7,
	EUINavigation_MAX = 8,
}

local EUINavigationRule = {
	Escape = 0,
	Explicit = 1,
	Wrap = 2,
	Stop = 3,
	Custom = 4,
	CustomBoundary = 5,
	Invalid = 6,
	EUINavigationRule_MAX = 7,
}

local ESelectInfo = {
	OnKeyPress = 0,
	OnNavigation = 1,
	OnMouseClick = 2,
	Direct = 3,
	ESelectInfo_MAX = 4,
}

---@type table<QualityPresetKey, QualityPreset>
local QUALITY_PRESETS = {
	[QUALITY_PRESET_HIGH] = {
		ResolutionQuality = 100.0,
		ViewDistanceQuality = 3,
		AntiAliasingQuality = 3,
		ShadowQuality = 3,
		PostProcessQuality = 3,
		TextureQuality = 3,
		EffectsQuality = 3,
		FoliageQuality = 3,
		ShadingQuality = 3,
	},
	[QUALITY_PRESET_LOW] = {
		ResolutionQuality = 50.0,
		ViewDistanceQuality = 2,
		AntiAliasingQuality = 0,
		ShadowQuality = 1,
		PostProcessQuality = 1,
		TextureQuality = 1,
		EffectsQuality = 1,
		FoliageQuality = 1,
		ShadingQuality = 1,
	},
}

---@type table<ResolutionScaleKey, number>
local SCALE_VALUES = {
	[SCALE_PRESET_50] = 50.0,
	[SCALE_PRESET_75] = 75.0,
	[SCALE_PRESET_100] = 100.0,
}

---@type table<ScalabilityLevelKey, integer>
local LEVEL_VALUES = {
	[LEVEL_PRESET_LOW] = 0,
	[LEVEL_PRESET_MEDIUM] = 1,
	[LEVEL_PRESET_HIGH] = 2,
	[LEVEL_PRESET_EPIC] = 3,
}

---@type table<AntiAliasingKey, integer>
local AA_VALUES = {
	[AA_PRESET_OFF] = 0,
	[AA_PRESET_LOW] = 1,
	[AA_PRESET_MEDIUM] = 2,
	[AA_PRESET_HIGH] = 3,
}

---@type table<FpsLimitKey, number>
local FPS_PRESETS = {
	[FPS_PRESET_30] = 30.0,
	[FPS_PRESET_60] = 60.0,
	[FPS_PRESET_NONE] = 0.0,
}

local SHADOW_DISTANCE_CVARS = {
	"r.Shadow.DistanceScale 1.0",
	"r.Shadow.RadiusThreshold 0.01",
	"r.LightMaxDrawDistanceScale 1",
}

---@type boolean
local hooksRegistered = false
---@type boolean
local langHookRegistered = false
---@type boolean
local revertHookRegistered = false
---@type boolean
local isSyncing = false
---@type boolean
local shadowDistanceApplied = false

---@param message string
local function log(message)
	print("[GraphicsOptions] " .. tostring(message) .. "\n")
end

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

---@return UGameUserSettings?
local function getGameUserSettings()
	local cdo = StaticFindObject("/Script/Engine.Default__GameUserSettings")
	if not cdo or not cdo:IsValid() then
		return nil
	end
	---@cast cdo UGameUserSettings
	local gus = cdo:GetGameUserSettings()
	---@cast gus UGameUserSettings?
	if not gus or not gus:IsValid() then
		return nil
	end
	return gus
end

local function applyShadowDistanceCVars()
	if shadowDistanceApplied then
		return
	end

	local worldCtx = UEHelpers.GetWorldContextObject()
	if not worldCtx or not worldCtx:IsValid() then
		return
	end

	local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
	if not ksl or not ksl:IsValid() then
		return
	end
	---@cast ksl UKismetSystemLibrary

	for _, cmd in ipairs(SHADOW_DISTANCE_CVARS) do
		pcall(function()
			-- UE4SS accepts Lua strings for FString parameters and nil for optional APlayerController*.
			---@diagnostic disable-next-line: param-type-mismatch
			ksl:ExecuteConsoleCommand(worldCtx, cmd, nil)
		end)
	end

	shadowDistanceApplied = true
	log("Applied max shadow draw distance CVars.")
end

---@param gus UGameUserSettings
---@param message string
local function commitSettings(gus, message)
	gus:ApplyNonResolutionSettings()
	gus:SaveSettings()
	applyShadowDistanceCVars()
	log(message)
end

---@param gus UGameUserSettings?
---@return number?
local function getResolutionScaleValue(gus)
	if not gus then
		return nil
	end
	---@type { CurrentScaleNormalized?: number }, { CurrentScaleValue?: number }, { MinScaleValue?: number }, { MaxScaleValue?: number }
	local norm, val, minV, maxV = {}, {}, {}, {}
	local ok = pcall(function()
		-- UE4SS populates float out-params via tables, though Engine.lua types them as numbers.
		---@diagnostic disable-next-line: param-type-mismatch
		gus:GetResolutionScaleInformationEx(norm, val, minV, maxV)
	end)
	if ok and type(val.CurrentScaleValue) == "number" then
		return val.CurrentScaleValue
	end
	return nil
end

---@return ENeoL10NCode
local function getCurrentLangCode()
	local l10n = StaticFindObject("/Script/NeoUI.Default__NeoUIL10NCenter")
	if l10n and l10n:IsValid() then
		---@cast l10n UNeoUIL10NCenter
		local ok, code = pcall(function()
			return l10n:L10N_CurLanCode()
		end)
		if ok and code ~= nil then
			return code
		end
	end
	return ENeoL10NCode.EN
end

---@param gus UGameUserSettings
---@param preset QualityPreset
---@return boolean
local function matchesQualityPreset(gus, preset)
	local scale = getResolutionScaleValue(gus)
	if scale ~= nil and math.abs(scale - preset.ResolutionQuality) >= 0.5 then
		return false
	end

	return gus:GetViewDistanceQuality() == preset.ViewDistanceQuality
		and gus:GetAntiAliasingQuality() == preset.AntiAliasingQuality
		and gus:GetShadowQuality() == preset.ShadowQuality
		and gus:GetPostProcessingQuality() == preset.PostProcessQuality
		and gus:GetTextureQuality() == preset.TextureQuality
		and gus:GetVisualEffectQuality() == preset.EffectsQuality
		and gus:GetFoliageQuality() == preset.FoliageQuality
		and gus:GetShadingQuality() == preset.ShadingQuality
end

---@param gus UGameUserSettings?
---@return QualityPresetKey
local function detectQualityPreset(gus)
	if not gus then
		return QUALITY_PRESET_HIGH
	end

	if matchesQualityPreset(gus, QUALITY_PRESETS[QUALITY_PRESET_HIGH]) then
		return QUALITY_PRESET_HIGH
	end
	if matchesQualityPreset(gus, QUALITY_PRESETS[QUALITY_PRESET_LOW]) then
		return QUALITY_PRESET_LOW
	end

	return QUALITY_PRESET_CUSTOM
end

---@param gus UGameUserSettings
---@param preset QualityPreset
local function applyQualityFields(gus, preset)
	gus:SetResolutionScaleValueEx(preset.ResolutionQuality)
	gus:SetViewDistanceQuality(preset.ViewDistanceQuality)
	gus:SetAntiAliasingQuality(preset.AntiAliasingQuality)
	gus:SetShadowQuality(preset.ShadowQuality)
	gus:SetPostProcessingQuality(preset.PostProcessQuality)
	gus:SetTextureQuality(preset.TextureQuality)
	gus:SetVisualEffectQuality(preset.EffectsQuality)
	gus:SetFoliageQuality(preset.FoliageQuality)
	gus:SetShadingQuality(preset.ShadingQuality)
end

---@param presetKey QualityPresetKey
local function applyQualityPreset(presetKey)
	if presetKey == QUALITY_PRESET_CUSTOM then
		return
	end

	local preset = QUALITY_PRESETS[presetKey]
	if not preset then
		log("Unknown quality preset: " .. tostring(presetKey))
		return
	end

	local gus = getGameUserSettings()
	if not gus then
		log("UGameUserSettings is not available.")
		return
	end

	applyQualityFields(gus, preset)
	commitSettings(gus, "Applied quality preset: " .. presetKey)
end

---@param gus UGameUserSettings?
---@return ResolutionScaleKey
local function detectResolutionScalePreset(gus)
	local scale = getResolutionScaleValue(gus)
	if scale == nil then
		return SCALE_PRESET_100
	end

	if scale <= 62.5 then
		return SCALE_PRESET_50
	elseif scale <= 87.5 then
		return SCALE_PRESET_75
	end
	return SCALE_PRESET_100
end

---@param presetKey ResolutionScaleKey
local function applyResolutionScalePreset(presetKey)
	local value = SCALE_VALUES[presetKey]
	if value == nil then
		log("Unknown resolution scale preset: " .. tostring(presetKey))
		return
	end

	local gus = getGameUserSettings()
	if not gus then
		log("UGameUserSettings is not available.")
		return
	end

	gus:SetResolutionScaleValueEx(value)
	commitSettings(gus, "Applied resolution scale: " .. presetKey .. "%")
end

---@generic K
---@param value integer
---@param keyByValue table<integer, K>
---@param fallback K
---@return K
local function detectLevelPreset(value, keyByValue, fallback)
	return keyByValue[value] or fallback
end

---@type table<integer, ScalabilityLevelKey>
local LEVEL_KEYS_BY_VALUE = {}
for k, v in pairs(LEVEL_VALUES) do
	LEVEL_KEYS_BY_VALUE[v] = k
end

---@type table<integer, AntiAliasingKey>
local AA_KEYS_BY_VALUE = {}
for k, v in pairs(AA_VALUES) do
	AA_KEYS_BY_VALUE[v] = k
end

---@class ScalabilityRowSpec
---@field name string
---@field lineId integer
---@field enTitle string
---@field zhTitle string
---@field getters (fun(gus: UGameUserSettings): integer)[]
---@field setters (fun(gus: UGameUserSettings, level: integer))[]

---@param spec ScalabilityRowSpec
---@return CustomRowDef
local function makeScalabilityRow(spec)
	local baseOptions = { LEVEL_PRESET_LOW, LEVEL_PRESET_MEDIUM, LEVEL_PRESET_HIGH, LEVEL_PRESET_EPIC }
	local allOptions = {
		LEVEL_PRESET_LOW,
		LEVEL_PRESET_MEDIUM,
		LEVEL_PRESET_HIGH,
		LEVEL_PRESET_EPIC,
		LEVEL_PRESET_CUSTOM,
	}

	---@type RowLabels
	local zhLabels = {
		Title = spec.zhTitle,
		[LEVEL_PRESET_LOW] = "低",
		[LEVEL_PRESET_MEDIUM] = "中",
		[LEVEL_PRESET_HIGH] = "高",
		[LEVEL_PRESET_EPIC] = "极高",
		[LEVEL_PRESET_CUSTOM] = "自定义",
	}

	return {
		name = spec.name,
		lineId = spec.lineId,
		order = allOptions,
		getOptions = function(currentKey)
			if currentKey == LEVEL_PRESET_CUSTOM then
				return allOptions
			end
			return baseOptions
		end,
		labelsByLang = {
			[ENeoL10NCode.ZH_Hans] = zhLabels,
			[ENeoL10NCode.ZH_Hant] = zhLabels,
			[ENeoL10NCode.EN] = {
				Title = spec.enTitle,
				[LEVEL_PRESET_LOW] = "Low",
				[LEVEL_PRESET_MEDIUM] = "Medium",
				[LEVEL_PRESET_HIGH] = "High",
				[LEVEL_PRESET_EPIC] = "Epic",
				[LEVEL_PRESET_CUSTOM] = "Custom",
			},
		},
		detect = function(gus)
			if not gus then
				return LEVEL_PRESET_EPIC
			end
			local first = spec.getters[1](gus)
			for i = 2, #spec.getters do
				if spec.getters[i](gus) ~= first then
					return LEVEL_PRESET_CUSTOM
				end
			end
			return detectLevelPreset(first, LEVEL_KEYS_BY_VALUE, LEVEL_PRESET_CUSTOM)
		end,
		apply = function(presetKey)
			if presetKey == LEVEL_PRESET_CUSTOM then
				return
			end
			local level = LEVEL_VALUES[presetKey]
			if level == nil then
				log("Unknown " .. spec.name .. " preset: " .. tostring(presetKey))
				return
			end
			local gus = getGameUserSettings()
			if not gus then
				log("UGameUserSettings is not available.")
				return
			end
			for _, setter in ipairs(spec.setters) do
				setter(gus, level)
			end
			commitSettings(gus, "Applied " .. spec.name .. ": " .. presetKey .. " (" .. tostring(level) .. ")")
		end,
	}
end

---@param gus UGameUserSettings?
---@return AntiAliasingKey
local function detectAntiAliasingPreset(gus)
	if not gus then
		return AA_PRESET_HIGH
	end
	local quality = gus:GetAntiAliasingQuality()
	---@cast quality integer
	return detectLevelPreset(quality, AA_KEYS_BY_VALUE, AA_PRESET_HIGH)
end

---@param presetKey AntiAliasingKey
local function applyAntiAliasingPreset(presetKey)
	local level = AA_VALUES[presetKey]
	if level == nil then
		log("Unknown anti-aliasing preset: " .. tostring(presetKey))
		return
	end

	local gus = getGameUserSettings()
	if not gus then
		log("UGameUserSettings is not available.")
		return
	end

	gus:SetAntiAliasingQuality(level)
	commitSettings(gus, "Applied anti-aliasing: " .. presetKey .. " (" .. tostring(level) .. ")")
end

---@param gus UGameUserSettings?
---@return FpsLimitKey
local function detectFpsPreset(gus)
	if not gus then
		return FPS_PRESET_NONE
	end

	local limit = gus:GetFrameRateLimit()
	---@cast limit number
	if limit > 0 and math.abs(limit - 30.0) < 0.5 then
		return FPS_PRESET_30
	elseif limit > 0 and math.abs(limit - 60.0) < 0.5 then
		return FPS_PRESET_60
	end

	return FPS_PRESET_NONE
end

---@param presetKey FpsLimitKey
local function applyFpsPreset(presetKey)
	local limit = FPS_PRESETS[presetKey]
	if limit == nil then
		log("Unknown FPS preset: " .. tostring(presetKey))
		return
	end

	local gus = getGameUserSettings()
	if not gus then
		log("UGameUserSettings is not available.")
		return
	end

	gus:SetFrameRateLimit(limit)
	commitSettings(gus, "Applied FPS limit: " .. presetKey .. " (" .. tostring(limit) .. ")")
end

---@type RowLabels
local ZH_QUALITY_LABELS = {
	Title = "画质",
	[QUALITY_PRESET_HIGH] = "高",
	[QUALITY_PRESET_LOW] = "低",
	[QUALITY_PRESET_CUSTOM] = "自定义",
}

---@type RowLabels
local ZH_SCALE_LABELS = {
	Title = "分辨率缩放",
	[SCALE_PRESET_50] = "50%",
	[SCALE_PRESET_75] = "75%",
	[SCALE_PRESET_100] = "100%",
}

---@type RowLabels
local ZH_AA_LABELS = {
	Title = "抗锯齿",
	[AA_PRESET_OFF] = "关",
	[AA_PRESET_LOW] = "低",
	[AA_PRESET_MEDIUM] = "中",
	[AA_PRESET_HIGH] = "高",
}

---@type RowLabels
local ZH_FPS_LABELS = {
	Title = "帧率上限",
	[FPS_PRESET_30] = "30",
	[FPS_PRESET_60] = "60",
	[FPS_PRESET_NONE] = "无",
}

---@type CustomRowDef[]
local CUSTOM_ROWS = {
	{
		name = "FPSLimit",
		lineId = 100,
		order = { FPS_PRESET_30, FPS_PRESET_60, FPS_PRESET_NONE },
		labelsByLang = {
			[ENeoL10NCode.ZH_Hans] = ZH_FPS_LABELS,
			[ENeoL10NCode.ZH_Hant] = ZH_FPS_LABELS,
			[ENeoL10NCode.EN] = {
				Title = "FPS Limit",
				[FPS_PRESET_30] = "30",
				[FPS_PRESET_60] = "60",
				[FPS_PRESET_NONE] = "None",
			},
		},
		detect = detectFpsPreset,
		apply = applyFpsPreset,
	},
	{
		name = "Quality",
		lineId = 99,
		order = { QUALITY_PRESET_HIGH, QUALITY_PRESET_LOW, QUALITY_PRESET_CUSTOM },
		getOptions = function(currentKey)
			if currentKey == QUALITY_PRESET_CUSTOM then
				return { QUALITY_PRESET_HIGH, QUALITY_PRESET_LOW, QUALITY_PRESET_CUSTOM }
			end
			return { QUALITY_PRESET_HIGH, QUALITY_PRESET_LOW }
		end,
		labelsByLang = {
			[ENeoL10NCode.ZH_Hans] = ZH_QUALITY_LABELS,
			[ENeoL10NCode.ZH_Hant] = ZH_QUALITY_LABELS,
			[ENeoL10NCode.EN] = {
				Title = "Quality",
				[QUALITY_PRESET_HIGH] = "High",
				[QUALITY_PRESET_LOW] = "Low",
				[QUALITY_PRESET_CUSTOM] = "Custom",
			},
		},
		detect = detectQualityPreset,
		apply = applyQualityPreset,
	},
	{
		name = "ResolutionScale",
		lineId = 101,
		order = { SCALE_PRESET_50, SCALE_PRESET_75, SCALE_PRESET_100 },
		labelsByLang = {
			[ENeoL10NCode.ZH_Hans] = ZH_SCALE_LABELS,
			[ENeoL10NCode.ZH_Hant] = ZH_SCALE_LABELS,
			[ENeoL10NCode.EN] = {
				Title = "Resolution Scale",
				[SCALE_PRESET_50] = "50%",
				[SCALE_PRESET_75] = "75%",
				[SCALE_PRESET_100] = "100%",
			},
		},
		detect = detectResolutionScalePreset,
		apply = applyResolutionScalePreset,
	},
	{
		name = "AntiAliasing",
		lineId = 103,
		order = { AA_PRESET_OFF, AA_PRESET_LOW, AA_PRESET_MEDIUM, AA_PRESET_HIGH },
		labelsByLang = {
			[ENeoL10NCode.ZH_Hans] = ZH_AA_LABELS,
			[ENeoL10NCode.ZH_Hant] = ZH_AA_LABELS,
			[ENeoL10NCode.EN] = {
				Title = "Anti-Aliasing",
				[AA_PRESET_OFF] = "Off",
				[AA_PRESET_LOW] = "Low",
				[AA_PRESET_MEDIUM] = "Medium",
				[AA_PRESET_HIGH] = "High",
			},
		},
		detect = detectAntiAliasingPreset,
		apply = applyAntiAliasingPreset,
	},
	makeScalabilityRow({
		name = "ViewDistance",
		lineId = 106,
		enTitle = "View Distance",
		zhTitle = "视距",
		getters = {
			function(gus)
				local v = gus:GetViewDistanceQuality()
				---@cast v integer
				return v
			end,
		},
		setters = {
			function(gus, level)
				gus:SetViewDistanceQuality(level)
			end,
		},
	}),
	makeScalabilityRow({
		name = "Foliage",
		lineId = 107,
		enTitle = "Foliage",
		zhTitle = "植被",
		getters = {
			function(gus)
				local v = gus:GetFoliageQuality()
				---@cast v integer
				return v
			end,
		},
		setters = {
			function(gus, level)
				gus:SetFoliageQuality(level)
			end,
		},
	}),
	makeScalabilityRow({
		name = "TexturesAndShading",
		lineId = 105,
		enTitle = "Textures & Shading",
		zhTitle = "纹理与着色",
		getters = {
			function(gus)
				local v = gus:GetTextureQuality()
				---@cast v integer
				return v
			end,
			function(gus)
				local v = gus:GetShadingQuality()
				---@cast v integer
				return v
			end,
		},
		setters = {
			function(gus, level)
				gus:SetTextureQuality(level)
			end,
			function(gus, level)
				gus:SetShadingQuality(level)
			end,
		},
	}),
	makeScalabilityRow({
		name = "ShadowQuality",
		lineId = 102,
		enTitle = "Shadow",
		zhTitle = "阴影",
		getters = {
			function(gus)
				local v = gus:GetShadowQuality()
				---@cast v integer
				return v
			end,
		},
		setters = {
			function(gus, level)
				gus:SetShadowQuality(level)
			end,
		},
	}),
	makeScalabilityRow({
		name = "Effects",
		lineId = 104,
		enTitle = "Effects",
		zhTitle = "特效",
		getters = {
			function(gus)
				local v = gus:GetVisualEffectQuality()
				---@cast v integer
				return v
			end,
			function(gus)
				local v = gus:GetPostProcessingQuality()
				---@cast v integer
				return v
			end,
		},
		setters = {
			function(gus, level)
				gus:SetVisualEffectQuality(level)
			end,
			function(gus, level)
				gus:SetPostProcessingQuality(level)
			end,
		},
	}),
}

---@type table<integer, CustomRowDef>
local ROWS_BY_LINE_ID = {}
for _, row in ipairs(CUSTOM_ROWS) do
	ROWS_BY_LINE_ID[row.lineId] = row
	row.labelToKey = {}
	for _, labels in pairs(row.labelsByLang) do
		for _, key in ipairs(row.order) do
			row.labelToKey[labels[key]] = key
		end
	end
end

---@param row CustomRowDef
---@return RowLabels
local function getRowLabels(row)
	local langCode = getCurrentLangCode()
	return row.labelsByLang[langCode] or row.labelsByLang[ENeoL10NCode.EN]
end

---@param verticalBox UVerticalBox
---@param lineId integer
---@return UBPVE_JHConfigVideoItem2_C?
local function findCustomItem(verticalBox, lineId)
	local count = verticalBox:GetChildrenCount()
	---@cast count integer
	for i = 0, count - 1 do
		local child = verticalBox:GetChildAt(i)
		if child and child:IsValid() then
			---@cast child UBPVE_JHConfigVideoItem2_C
			local ok, matches = pcall(function()
				return child.CategoryId == CUSTOM_CATEGORY_ID and child.LineId == lineId
			end)
			if ok and matches then
				return child
			end
		end
	end
	return nil
end

---@param item UBPVE_JHConfigVideoItem2_C?
---@return CustomRowDef?
local function findRowDefForItem(item)
	if not item or not item:IsValid() then
		return nil
	end
	local ok, lineId = pcall(function()
		if item.CategoryId == CUSTOM_CATEGORY_ID then
			return item.LineId
		end
		return nil
	end)
	if ok and lineId ~= nil then
		return ROWS_BY_LINE_ID[lineId]
	end
	return nil
end

---@param item UBPVE_JHConfigVideoItem2_C
---@param row CustomRowDef
local function syncRowItem(item, row)
	local cb = item.CB_Main
	if not cb or not cb:IsValid() then
		return
	end

	local labels = getRowLabels(row)
	local currentKey = row.detect(getGameUserSettings())
	local options = row.getOptions and row.getOptions(currentKey) or row.order

	local textLib = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
	if textLib and textLib:IsValid() and item.TXT_Title and item.TXT_Title:IsValid() then
		---@cast textLib UKismetTextLibrary
		-- UE4SS accepts Lua strings for FString parameters at runtime.
		---@diagnostic disable-next-line: param-type-mismatch
		local titleText = textLib:Conv_StringToText(labels.Title)
		---@cast titleText FText
		item.TXT_Title:SetText(titleText)
	end

	isSyncing = true
	local ok, err = pcall(function()
		local needsRebuild = cb:GetOptionCount() ~= #options
		if not needsRebuild then
			for i, key in ipairs(options) do
				if toLuaString(cb:GetOptionAtIndex(i - 1)) ~= labels[key] then
					needsRebuild = true
					break
				end
			end
		end

		if needsRebuild then
			cb:ClearOptions()
			for _, key in ipairs(options) do
				---@diagnostic disable-next-line: param-type-mismatch
				cb:AddOption(labels[key])
			end
		end

		---@diagnostic disable-next-line: param-type-mismatch
		cb:SetSelectedOption(labels[currentKey])
	end)
	isSyncing = false

	if not ok then
		log("Failed to sync " .. row.name .. " dropdown: " .. tostring(err))
	end
end

---@param parentBox UVerticalBox?
local function syncParentRows(parentBox)
	if not parentBox or not parentBox:IsValid() then
		return
	end
	for _, row in ipairs(CUSTOM_ROWS) do
		local item = findCustomItem(parentBox, row.lineId)
		if item then
			syncRowItem(item, row)
		end
	end
end

---@param videoView UBPMV_JHConfigVideo_C?
local function injectOrSync(videoView)
	if not videoView or not videoView:IsValid() then
		return
	end

	---@type UWidget?
	local lastLine = videoView.Line2
	if not lastLine or not lastLine:IsValid() then
		lastLine = videoView.Line1
	end
	if not lastLine or not lastLine:IsValid() then
		lastLine = videoView.Line0
	end
	if not lastLine or not lastLine:IsValid() then
		return
	end

	local parentBox = lastLine:GetParent()
	if not parentBox or not parentBox:IsValid() then
		return
	end
	---@cast parentBox UVerticalBox

	local itemClass = StaticFindObject(VIDEO_ITEM_CLASS_PATH)
	local widgetLib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
	local owningPlayer = videoView:GetOwningPlayer()
	---@cast owningPlayer APlayerController

	---@type UWidget
	local prevWidget = lastLine
	local addedAny = false

	for _, row in ipairs(CUSTOM_ROWS) do
		local item = findCustomItem(parentBox, row.lineId)
		if not item then
			if not itemClass or not itemClass:IsValid() then
				log("BPVE_JHConfigVideoItem2_C class not loaded.")
				return
			end
			if not widgetLib or not widgetLib:IsValid() then
				log("WidgetBlueprintLibrary not available.")
				return
			end
			---@cast itemClass UClass
			---@cast widgetLib UWidgetBlueprintLibrary

			item = widgetLib:Create(videoView, itemClass, owningPlayer)
			---@cast item UBPVE_JHConfigVideoItem2_C
			if not item or not item:IsValid() then
				log("Failed to create " .. row.name .. " item widget.")
				return
			end

			item.CategoryId = CUSTOM_CATEGORY_ID
			item.LineId = row.lineId

			local slot = parentBox:AddChildToVerticalBox(item)
			---@cast slot UVerticalBoxSlot
			if slot and slot:IsValid() then
				slot:SetPadding({ Left = 0.0, Top = 0.0, Right = 0.0, Bottom = 5.0 })
			end

			addedAny = true
			log("Added " .. row.name .. " dropdown to Graphics settings tab.")
		end

		syncRowItem(item, row)

		pcall(function()
			prevWidget:SetNavigationRuleExplicit(EUINavigation.Down, item)
			item:SetNavigationRuleExplicit(EUINavigation.Up, prevWidget)
			item:SetNavigationRuleBase(EUINavigation.Left, EUINavigationRule.Stop)
			item:SetNavigationRuleBase(EUINavigation.Right, EUINavigationRule.Stop)
		end)

		prevWidget = item
	end

	if prevWidget ~= lastLine then
		pcall(function()
			prevWidget:SetNavigationRuleBase(EUINavigation.Down, EUINavigationRule.Stop)
		end)
	end

	if addedAny then
		log("Finished setting up Graphics settings entries.")
	end
end

local function injectExistingViews()
	---@type UBPMV_JHConfigVideo_C[]?
	local views = FindAllOf("BPMV_JHConfigVideo_C")
	if not views then
		return
	end
	for _, view in ipairs(views) do
		local ok, err = pcall(injectOrSync, view)
		if not ok then
			log("Failed to inject into existing view: " .. tostring(err))
		end
	end
end

---@return boolean
local function ensureLangHookRegistered()
	if langHookRegistered then
		return true
	end

	local fnPath = "/Script/NeoUI.NeoUIL10NCenter:UpdateLanAndLocal"
	local fn = StaticFindObject(fnPath)
	if not fn or not fn:IsValid() then
		return false
	end

	-- UE4SS supports a 3rd post-hook callback for native UFunctions; Types.lua only declares 2 args.
	---@diagnostic disable-next-line: redundant-parameter
	RegisterHook(fnPath, function() end, function()
		ExecuteInGameThread(injectExistingViews)
	end)

	langHookRegistered = true
	return true
end

local function resetCustomVideoSettings()
	local gus = getGameUserSettings()
	if not gus then
		log("UGameUserSettings is not available.")
		return
	end

	applyQualityFields(gus, QUALITY_PRESETS[QUALITY_PRESET_HIGH])
	gus:SetFrameRateLimit(FPS_PRESETS[FPS_PRESET_NONE])
	commitSettings(gus, "Reset custom Graphics options to defaults (High, FPS Limit: None).")
	injectExistingViews()
end

---@return boolean
local function ensureRevertHookRegistered()
	if revertHookRegistered then
		return true
	end

	local fnPath = "/Script/JH.JHNeoUIConfigModuleView2:HandleRevertBtn"
	local fn = StaticFindObject(fnPath)
	if not fn or not fn:IsValid() then
		return false
	end

	local pendingVideoRevert = false
	-- UE4SS supports a 3rd post-hook callback for native UFunctions; Types.lua only declares 2 args.
	---@param Context RemoteUnrealParam<UBPMV_ConfigView2_C>|UBPMV_ConfigView2_C
	RegisterHook(fnPath, function(Context)
		local configView = unwrapParam(Context)
		if not configView or not configView:IsValid() then
			pendingVideoRevert = false
			return
		end
		local switcher = configView.CT_Contents
		if not switcher or not switcher:IsValid() then
			pendingVideoRevert = false
			return
		end
		local activeIndex = switcher:GetActiveWidgetIndex()
		---@cast activeIndex integer
		pendingVideoRevert = activeIndex == VIDEO_TAB_INDEX
		---@diagnostic disable-next-line: redundant-parameter
	end, function()
		if not pendingVideoRevert then
			return
		end
		pendingVideoRevert = false
		local ok, err = pcall(resetCustomVideoSettings)
		if not ok then
			log("Revert hook error: " .. tostring(err))
		end
	end)

	revertHookRegistered = true
	return true
end

---@return boolean
local function ensureHooksRegistered()
	ensureLangHookRegistered()
	ensureRevertHookRegistered()

	if hooksRegistered then
		return true
	end

	local constructFn = StaticFindObject(VIDEO_VIEW_CONSTRUCT_FN)
	local selectionFn = StaticFindObject(VIDEO_ITEM_SELECTION_FN)
	if not constructFn or not constructFn:IsValid() or not selectionFn or not selectionFn:IsValid() then
		return false
	end

	---@param Context RemoteUnrealParam<UBPMV_JHConfigVideo_C>|UBPMV_JHConfigVideo_C
	RegisterHook(VIDEO_VIEW_CONSTRUCT_FN, function(Context)
		local videoView = unwrapParam(Context)
		local ok, err = pcall(injectOrSync, videoView)
		if not ok then
			log("Construct hook error: " .. tostring(err))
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
		local row = findRowDefForItem(item)
		if not row then
			return
		end

		local selectionType = unwrapParam(SelectionType)
		if selectionType == ESelectInfo.Direct then
			return
		end

		local selectedLabel = toLuaString(unwrapParam(SelectedItem))
		local presetKey = row.labelToKey and row.labelToKey[selectedLabel] or nil
		if not presetKey then
			return
		end

		local ok, err = pcall(row.apply, presetKey)
		if not ok then
			log("Selection hook error (" .. row.name .. "): " .. tostring(err))
			return
		end

		local parentBox = item:GetParent()
		---@cast parentBox UVerticalBox?
		syncParentRows(parentBox)
	end)

	hooksRegistered = true
	log("Registered Graphics settings hooks.")
	return true
end

local function start()
	log("Initializing...")

	-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
	---@param obj UBPMV_JHConfigVideo_C
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject("/Script/JH.JHNeoUIConfig_VideoView", function(obj)
		ExecuteInGameThread(function()
			ensureHooksRegistered()
			local ok, err = pcall(injectOrSync, obj)
			if not ok then
				log("NotifyOnNewObject error: " .. tostring(err))
			end
		end)
	end)

	ExecuteInGameThread(function()
		applyShadowDistanceCVars()
		if ensureHooksRegistered() then
			injectExistingViews()
		end
	end)

	-- WorldContext may not exist yet at script load; apply once when the first player spawns.
	if not shadowDistanceApplied then
		local restartFn = "/Script/Engine.PlayerController:ClientRestart"
		local restartObj = StaticFindObject(restartFn)
		if restartObj and restartObj:IsValid() then
			local preId, postId
			preId, postId = RegisterHook(restartFn, function()
				applyShadowDistanceCVars()
				if shadowDistanceApplied and preId and postId then
					UnregisterHook(restartFn, preId, postId)
				end
			end)
		end
	end
end

start()
