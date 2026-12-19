local VIDEO_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPMV_JHConfigVideo.BPMV_JHConfigVideo_C"
local VIDEO_ITEM_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPVE_JHConfigVideoItem2.BPVE_JHConfigVideoItem2_C"
local VIDEO_VIEW_CONSTRUCT_FN = VIDEO_VIEW_CLASS_PATH .. ":Construct"
local VIDEO_ITEM_SELECTION_FN = VIDEO_ITEM_CLASS_PATH
	.. ":BndEvt__BPVE_JHConfigVideoItem2_CB_Main_K2Node_ComponentBoundEvent_0_OnSelectionChangedEvent__DelegateSignature"

local CUSTOM_CATEGORY_ID = 99

local QUALITY_PRESET_HIGH = "High"
local QUALITY_PRESET_LOW = "Low"
local QUALITY_PRESET_CUSTOM = "Custom"

local SCALE_PRESET_50 = "50"
local SCALE_PRESET_75 = "75"
local SCALE_PRESET_100 = "100"

local SHADOW_PRESET_LOW = "Low"
local SHADOW_PRESET_MEDIUM = "Medium"
local SHADOW_PRESET_HIGH = "High"
local SHADOW_PRESET_EPIC = "Epic"

local AA_PRESET_OFF = "Off"
local AA_PRESET_LOW = "Low"
local AA_PRESET_MEDIUM = "Medium"
local AA_PRESET_HIGH = "High"

local FPS_PRESET_30 = "30"
local FPS_PRESET_60 = "60"
local FPS_PRESET_NONE = "None"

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
		ShadowQuality = 3,
		PostProcessQuality = 1,
		TextureQuality = 1,
		EffectsQuality = 1,
		FoliageQuality = 1,
		ShadingQuality = 1,
	},
}

local SCALE_VALUES = {
	[SCALE_PRESET_50] = 50.0,
	[SCALE_PRESET_75] = 75.0,
	[SCALE_PRESET_100] = 100.0,
}

local SHADOW_VALUES = {
	[SHADOW_PRESET_LOW] = 0,
	[SHADOW_PRESET_MEDIUM] = 1,
	[SHADOW_PRESET_HIGH] = 2,
	[SHADOW_PRESET_EPIC] = 3,
}

local AA_VALUES = {
	[AA_PRESET_OFF] = 0,
	[AA_PRESET_LOW] = 1,
	[AA_PRESET_MEDIUM] = 2,
	[AA_PRESET_HIGH] = 3,
}

local FPS_PRESETS = {
	[FPS_PRESET_30] = 30.0,
	[FPS_PRESET_60] = 60.0,
	[FPS_PRESET_NONE] = 0.0,
}

local hooksRegistered = false
local langHookRegistered = false
local isSyncing = false

---@param message string
local function log(message)
	print("[GraphicsOptions] " .. tostring(message) .. "\n")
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

local function getGameUserSettings()
	local cdo = StaticFindObject("/Script/Engine.Default__GameUserSettings")
	if not cdo or not cdo:IsValid() then
		return nil
	end
	local gus = cdo:GetGameUserSettings()
	if not gus or not gus:IsValid() then
		return nil
	end
	return gus
end

local function commitSettings(gus, message)
	gus:ApplyNonResolutionSettings()
	gus:SaveSettings()
	log(message)
end

local function getResolutionScaleValue(gus)
	if not gus then
		return nil
	end
	local norm, val, minV, maxV = {}, {}, {}, {}
	local ok = pcall(function()
		gus:GetResolutionScaleInformationEx(norm, val, minV, maxV)
	end)
	if ok and type(val.CurrentScaleValue) == "number" then
		return val.CurrentScaleValue
	end
	return nil
end

local function getCurrentLangCode()
	local l10n = StaticFindObject("/Script/NeoUI.Default__NeoUIL10NCenter")
	if l10n and l10n:IsValid() then
		local ok, code = pcall(function()
			return l10n:L10N_CurLanCode()
		end)
		if ok and code ~= nil then
			return code
		end
	end
	return ENeoL10NCode.EN
end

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

	gus:SetResolutionScaleValueEx(preset.ResolutionQuality)
	gus:SetViewDistanceQuality(preset.ViewDistanceQuality)
	gus:SetAntiAliasingQuality(preset.AntiAliasingQuality)
	gus:SetShadowQuality(preset.ShadowQuality)
	gus:SetPostProcessingQuality(preset.PostProcessQuality)
	gus:SetTextureQuality(preset.TextureQuality)
	gus:SetVisualEffectQuality(preset.EffectsQuality)
	gus:SetFoliageQuality(preset.FoliageQuality)
	gus:SetShadingQuality(preset.ShadingQuality)

	commitSettings(gus, "Applied quality preset: " .. presetKey)
end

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

local function detectLevelPreset(value, keyByValue, fallback)
	return keyByValue[value] or fallback
end

local SHADOW_KEYS_BY_VALUE = {}
for k, v in pairs(SHADOW_VALUES) do
	SHADOW_KEYS_BY_VALUE[v] = k
end

local AA_KEYS_BY_VALUE = {}
for k, v in pairs(AA_VALUES) do
	AA_KEYS_BY_VALUE[v] = k
end

local function detectShadowPreset(gus)
	if not gus then
		return SHADOW_PRESET_EPIC
	end
	return detectLevelPreset(gus:GetShadowQuality(), SHADOW_KEYS_BY_VALUE, SHADOW_PRESET_EPIC)
end

local function applyShadowPreset(presetKey)
	local level = SHADOW_VALUES[presetKey]
	if level == nil then
		log("Unknown shadow quality preset: " .. tostring(presetKey))
		return
	end

	local gus = getGameUserSettings()
	if not gus then
		log("UGameUserSettings is not available.")
		return
	end

	gus:SetShadowQuality(level)
	commitSettings(gus, "Applied shadow quality: " .. presetKey .. " (" .. tostring(level) .. ")")
end

local function detectAntiAliasingPreset(gus)
	if not gus then
		return AA_PRESET_HIGH
	end
	return detectLevelPreset(gus:GetAntiAliasingQuality(), AA_KEYS_BY_VALUE, AA_PRESET_HIGH)
end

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

local function detectFpsPreset(gus)
	if not gus then
		return FPS_PRESET_NONE
	end

	local limit = gus:GetFrameRateLimit()
	if limit > 0 and math.abs(limit - 30.0) < 0.5 then
		return FPS_PRESET_30
	elseif limit > 0 and math.abs(limit - 60.0) < 0.5 then
		return FPS_PRESET_60
	end

	return FPS_PRESET_NONE
end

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

local ZH_QUALITY_LABELS = {
	Title = "画质",
	[QUALITY_PRESET_HIGH] = "高",
	[QUALITY_PRESET_LOW] = "低",
	[QUALITY_PRESET_CUSTOM] = "自定义",
}

local ZH_SCALE_LABELS = {
	Title = "分辨率缩放",
	[SCALE_PRESET_50] = "50%",
	[SCALE_PRESET_75] = "75%",
	[SCALE_PRESET_100] = "100%",
}

local ZH_SHADOW_LABELS = {
	Title = "阴影质量",
	[SHADOW_PRESET_LOW] = "低",
	[SHADOW_PRESET_MEDIUM] = "中",
	[SHADOW_PRESET_HIGH] = "高",
	[SHADOW_PRESET_EPIC] = "极高",
}

local ZH_AA_LABELS = {
	Title = "抗锯齿",
	[AA_PRESET_OFF] = "关",
	[AA_PRESET_LOW] = "低",
	[AA_PRESET_MEDIUM] = "中",
	[AA_PRESET_HIGH] = "高",
}

local ZH_FPS_LABELS = {
	Title = "帧率上限",
	[FPS_PRESET_30] = "30",
	[FPS_PRESET_60] = "60",
	[FPS_PRESET_NONE] = "无",
}

local CUSTOM_ROWS = {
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
		name = "ShadowQuality",
		lineId = 102,
		order = { SHADOW_PRESET_LOW, SHADOW_PRESET_MEDIUM, SHADOW_PRESET_HIGH, SHADOW_PRESET_EPIC },
		labelsByLang = {
			[ENeoL10NCode.ZH_Hans] = ZH_SHADOW_LABELS,
			[ENeoL10NCode.ZH_Hant] = ZH_SHADOW_LABELS,
			[ENeoL10NCode.EN] = {
				Title = "Shadow Quality",
				[SHADOW_PRESET_LOW] = "Low",
				[SHADOW_PRESET_MEDIUM] = "Medium",
				[SHADOW_PRESET_HIGH] = "High",
				[SHADOW_PRESET_EPIC] = "Epic",
			},
		},
		detect = detectShadowPreset,
		apply = applyShadowPreset,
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
}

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

local function getRowLabels(row)
	local langCode = getCurrentLangCode()
	return row.labelsByLang[langCode] or row.labelsByLang[ENeoL10NCode.EN]
end

local function findCustomItem(verticalBox, lineId)
	local count = verticalBox:GetChildrenCount()
	for i = 0, count - 1 do
		local child = verticalBox:GetChildAt(i)
		if child and child:IsValid() then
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
		item.TXT_Title:SetText(textLib:Conv_StringToText(labels.Title))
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
				cb:AddOption(labels[key])
			end
		end

		cb:SetSelectedOption(labels[currentKey])
	end)
	isSyncing = false

	if not ok then
		log("Failed to sync " .. row.name .. " dropdown: " .. tostring(err))
	end
end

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

local function injectOrSync(videoView)
	if not videoView or not videoView:IsValid() then
		return
	end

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

	local itemClass = StaticFindObject(VIDEO_ITEM_CLASS_PATH)
	local widgetLib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
	local owningPlayer = videoView:GetOwningPlayer()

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

			item = widgetLib:Create(videoView, itemClass, owningPlayer)
			if not item or not item:IsValid() then
				log("Failed to create " .. row.name .. " item widget.")
				return
			end

			item.CategoryId = CUSTOM_CATEGORY_ID
			item.LineId = row.lineId

			local slot = parentBox:AddChildToVerticalBox(item)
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

local function ensureLangHookRegistered()
	if langHookRegistered then
		return true
	end

	local fnPath = "/Script/NeoUI.NeoUIL10NCenter:UpdateLanAndLocal"
	local fn = StaticFindObject(fnPath)
	if not fn or not fn:IsValid() then
		return false
	end

	RegisterHook(fnPath, function() end, function()
		ExecuteInGameThread(injectExistingViews)
	end)

	langHookRegistered = true
	return true
end

local function ensureHooksRegistered()
	ensureLangHookRegistered()

	if hooksRegistered then
		return true
	end

	local constructFn = StaticFindObject(VIDEO_VIEW_CONSTRUCT_FN)
	local selectionFn = StaticFindObject(VIDEO_ITEM_SELECTION_FN)
	if not constructFn or not constructFn:IsValid() or not selectionFn or not selectionFn:IsValid() then
		return false
	end

	RegisterHook(VIDEO_VIEW_CONSTRUCT_FN, function(Context)
		local videoView = unwrapParam(Context)
		local ok, err = pcall(injectOrSync, videoView)
		if not ok then
			log("Construct hook error: " .. tostring(err))
		end
	end)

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
		local presetKey = row.labelToKey[selectedLabel]
		if not presetKey then
			return
		end

		local ok, err = pcall(row.apply, presetKey)
		if not ok then
			log("Selection hook error (" .. row.name .. "): " .. tostring(err))
			return
		end

		syncParentRows(item:GetParent())
	end)

	hooksRegistered = true
	log("Registered Graphics settings hooks.")
	return true
end

local function start()
	log("Initializing...")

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
		if ensureHooksRegistered() then
			injectExistingViews()
		end
	end)
end

start()
