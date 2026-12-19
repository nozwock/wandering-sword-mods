local VIDEO_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPMV_JHConfigVideo.BPMV_JHConfigVideo_C"
local VIDEO_ITEM_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Config2/video/BPVE_JHConfigVideoItem2.BPVE_JHConfigVideoItem2_C"
local VIDEO_VIEW_CONSTRUCT_FN = VIDEO_VIEW_CLASS_PATH .. ":Construct"
local VIDEO_ITEM_SELECTION_FN = VIDEO_ITEM_CLASS_PATH
	.. ":BndEvt__BPVE_JHConfigVideoItem2_CB_Main_K2Node_ComponentBoundEvent_0_OnSelectionChangedEvent__DelegateSignature"

local PRESET_HIGH = "High"
local PRESET_LOW = "Low"

local CUSTOM_CATEGORY_ID = 99
local CUSTOM_LINE_ID = 99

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

local ZH_LABELS = {
	Title = "画质",
	[PRESET_HIGH] = "高",
	[PRESET_LOW] = "低",
}

local EN_LABELS = {
	Title = "Quality",
	[PRESET_HIGH] = "High",
	[PRESET_LOW] = "Low",
}

local LABELS_BY_LANG = {
	[ENeoL10NCode.ZH_Hans] = ZH_LABELS,
	[ENeoL10NCode.ZH_Hant] = ZH_LABELS,
	[ENeoL10NCode.EN] = EN_LABELS,
}

local LABEL_TO_PRESET = {}
for _, labels in pairs(LABELS_BY_LANG) do
	LABEL_TO_PRESET[labels[PRESET_HIGH]] = PRESET_HIGH
	LABEL_TO_PRESET[labels[PRESET_LOW]] = PRESET_LOW
end

local PRESETS = {
	[PRESET_HIGH] = {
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
	[PRESET_LOW] = {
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

local hooksRegistered = false
local langHookRegistered = false
local isSyncing = false

---@param message string
local function log(message)
	print("[GraphicsQuality] " .. tostring(message) .. "\n")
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

local function getLocalizedLabels()
	local l10n = StaticFindObject("/Script/NeoUI.Default__NeoUIL10NCenter")
	if l10n and l10n:IsValid() then
		local ok, code = pcall(function()
			return l10n:L10N_CurLanCode()
		end)
		if ok and LABELS_BY_LANG[code] then
			return LABELS_BY_LANG[code]
		end
	end
	return EN_LABELS
end

local function detectCurrentPreset(gus)
	if not gus then
		return PRESET_HIGH
	end

	local low = PRESETS[PRESET_LOW]
	local matchesLow = gus:GetViewDistanceQuality() == low.ViewDistanceQuality
		and gus:GetAntiAliasingQuality() == low.AntiAliasingQuality
		and gus:GetShadowQuality() == low.ShadowQuality
		and gus:GetPostProcessingQuality() == low.PostProcessQuality
		and gus:GetTextureQuality() == low.TextureQuality
		and gus:GetVisualEffectQuality() == low.EffectsQuality
		and gus:GetFoliageQuality() == low.FoliageQuality
		and gus:GetShadingQuality() == low.ShadingQuality

	return matchesLow and PRESET_LOW or PRESET_HIGH
end

local function applyPreset(presetKey)
	local preset = PRESETS[presetKey]
	if not preset then
		log("Unknown preset: " .. tostring(presetKey))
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

	gus:ApplyNonResolutionSettings()
	gus:SaveSettings()

	log("Applied preset: " .. presetKey)
end

local function findQualityItem(verticalBox)
	local count = verticalBox:GetChildrenCount()
	for i = 0, count - 1 do
		local child = verticalBox:GetChildAt(i)
		if child and child:IsValid() then
			local ok, isOurs = pcall(function()
				return child.CategoryId == CUSTOM_CATEGORY_ID and child.LineId == CUSTOM_LINE_ID
			end)
			if ok and isOurs then
				return child
			end
		end
	end
	return nil
end

local function isOurQualityItem(item)
	if not item or not item:IsValid() then
		return false
	end
	local ok, matches = pcall(function()
		return item.CategoryId == CUSTOM_CATEGORY_ID and item.LineId == CUSTOM_LINE_ID
	end)
	return ok and matches
end

local function syncQualityItem(item)
	local cb = item.CB_Main
	if not cb or not cb:IsValid() then
		return
	end

	local labels = getLocalizedLabels()
	local highLabel = labels[PRESET_HIGH]
	local lowLabel = labels[PRESET_LOW]
	local currentPreset = detectCurrentPreset(getGameUserSettings())

	local textLib = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
	if textLib and textLib:IsValid() and item.TXT_Title and item.TXT_Title:IsValid() then
		item.TXT_Title:SetText(textLib:Conv_StringToText(labels.Title))
	end

	isSyncing = true
	local ok, err = pcall(function()
		local needsRebuild = cb:GetOptionCount() ~= 2
			or toLuaString(cb:GetOptionAtIndex(0)) ~= highLabel
			or toLuaString(cb:GetOptionAtIndex(1)) ~= lowLabel

		if needsRebuild then
			cb:ClearOptions()
			cb:AddOption(highLabel)
			cb:AddOption(lowLabel)
		end

		cb:SetSelectedOption(labels[currentPreset])
	end)
	isSyncing = false

	if not ok then
		log("Failed to sync Quality dropdown: " .. tostring(err))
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

	local existing = findQualityItem(parentBox)
	if existing then
		syncQualityItem(existing)
		return
	end

	local itemClass = StaticFindObject(VIDEO_ITEM_CLASS_PATH)
	local widgetLib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
	if not itemClass or not itemClass:IsValid() then
		log("BPVE_JHConfigVideoItem2_C class not loaded.")
		return
	end
	if not widgetLib or not widgetLib:IsValid() then
		log("WidgetBlueprintLibrary not available.")
		return
	end

	local owningPlayer = videoView:GetOwningPlayer()
	local item = widgetLib:Create(videoView, itemClass, owningPlayer)
	if not item or not item:IsValid() then
		log("Failed to create Quality item widget.")
		return
	end

	item.CategoryId = CUSTOM_CATEGORY_ID
	item.LineId = CUSTOM_LINE_ID

	local slot = parentBox:AddChildToVerticalBox(item)
	if slot and slot:IsValid() then
		slot:SetPadding({ Left = 0.0, Top = 0.0, Right = 0.0, Bottom = 5.0 })
	end

	syncQualityItem(item)

	pcall(function()
		lastLine:SetNavigationRuleExplicit(EUINavigation.Down, item)
		item:SetNavigationRuleExplicit(EUINavigation.Up, lastLine)
		item:SetNavigationRuleBase(EUINavigation.Down, EUINavigationRule.Stop)
		item:SetNavigationRuleBase(EUINavigation.Left, EUINavigationRule.Stop)
		item:SetNavigationRuleBase(EUINavigation.Right, EUINavigationRule.Stop)
	end)

	log("Added Quality dropdown to Graphics settings tab.")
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
		if not isOurQualityItem(item) then
			return
		end

		local selectionType = unwrapParam(SelectionType)
		if selectionType == ESelectInfo.Direct then
			return
		end

		local selectedLabel = toLuaString(unwrapParam(SelectedItem))
		local presetKey = LABEL_TO_PRESET[selectedLabel]
		if not presetKey then
			return
		end

		local ok, err = pcall(applyPreset, presetKey)
		if not ok then
			log("Selection hook error: " .. tostring(err))
		end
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
