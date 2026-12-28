local M = {}

-- Temporary remaining-points floor used only during HandleSkinItemClick so any
-- cached Skin/Cloth cost passes the native check without integer overflow.
local TEMP_SKIN_POINTS = 10000000

---@param rowName string|FName
---@return string
local function getRowKey(rowName)
	if type(rowName) == "string" then
		return rowName
	end
	return rowName:ToString()
end

---@param mapObj TMap<FName, FJHNeoUINGP_InheritanceDataConfigItem>?
---@param savedMap table<string, table<integer, int32>>
---@param log ToyBoxLog
---@return integer
local function zeroItemMap(mapObj, savedMap, log)
	if not mapObj then
		return 0
	end
	local count = 0
	local ok, err = pcall(function()
		mapObj:ForEach(function(keyParam, valParam)
			---@type FName
			local keyObj = keyParam:get()
			local key = keyObj:ToString()
			---@type FJHNeoUINGP_InheritanceDataConfigItem
			local item = valParam:get()
			if not savedMap[key] then
				savedMap[key] = {}
			end
			local costArr = item.CostArray
			if costArr then
				costArr:ForEach(function(idx, costParam)
					---@type FJHNeoUINGP_InheritanceDataConfigItemCost
					local costStruct = costParam:get()
					if savedMap[key][idx] == nil then
						savedMap[key][idx] = costStruct.Cost
					end
					costStruct.Cost = 0
				end)
			end
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to zero item map:", err)
	end
	return count
end

---@param arrObj TArray<int32>?
---@param savedArr table<integer, int32>
---@param log ToyBoxLog
---@return integer
local function zeroIntArray(arrObj, savedArr, log)
	if not arrObj then
		return 0
	end
	local count = 0
	local ok, err = pcall(function()
		arrObj:ForEach(function(idx, elemParam)
			if savedArr[idx] == nil then
				savedArr[idx] = elemParam:get()
			end
			elemParam:set(0)
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to zero int array:", err)
	end
	return count
end

---@param tb UNeoUITextBlockBase?
local function zeroTextBlock(tb)
	if tb and tb:IsValid() then
		pcall(function()
			tb:SetText(FText("0"))
		end)
	end
end

local function zeroSkinItemCostTexts()
	---@type UJHNeoUINGP_SkinItem[]?
	local items = FindAllOf("JHNeoUINGP_SkinItem")
	if not items then
		return
	end
	for _, item in ipairs(items) do
		if item and item:IsValid() then
			zeroTextBlock(item.TXT_Cost)
		end
	end
end

local function zeroDepartureItemCostTexts()
	---@type UJHNeoUINGP_DepartureItem[]?
	local items = FindAllOf("JHNeoUINGP_DepartureItem")
	if not items then
		return
	end
	for _, item in ipairs(items) do
		if item and item:IsValid() then
			local veCost = item.VE_Cost
			if veCost and veCost:IsValid() then
				zeroTextBlock(veCost.TXT_Cost)
			end
		end
	end
end

local function zeroDisplayedCostTexts()
	zeroSkinItemCostTexts()
	zeroDepartureItemCostTexts()
end

---@param delayMs integer?
local function scheduleZeroDisplayedCosts(delayMs)
	if delayMs and delayMs > 0 then
		ExecuteWithDelay(delayMs, function()
			ExecuteInGameThread(function()
				zeroDisplayedCostTexts()
			end)
		end)
	else
		ExecuteInGameThread(function()
			zeroDisplayedCostTexts()
		end)
	end
end

---@param funcPath string
---@param preFn fun(...: RemoteUnrealParam): any
---@param postFn (fun(...: RemoteUnrealParam): any)?
---@param log ToyBoxLog
---@return boolean
local function safeRegisterHook(funcPath, preFn, postFn, log)
	local ok, err = pcall(function()
		if postFn then
			-- ue4ss/Mods/shared/Types.lua omits RegisterHook's optional 3rd post-hook parameter.
			---@diagnostic disable-next-line: redundant-parameter
			RegisterHook(funcPath, preFn, postFn)
		else
			RegisterHook(funcPath, preFn)
		end
	end)
	if not ok then
		log("Warning: failed to register hook for", funcPath, "-", err)
	end
	return ok
end

---@param log ToyBoxLog
function M.enable(log)
	-- Expose UDomainUtil_NGP's unreflected field IData.RemainingPoints (0x68 + 0x20 = 0x88)
	-- as a custom property so Lua can read/write it during HandleSkinItemClick (Skins/Cloths
	-- cache their costs into Skin_All before NotifyOnNewObject runs).
	local hasRemainingPointsProp = false
	do
		local ok, err = pcall(function()
			RegisterCustomProperty({
				["Name"] = "ToyBox_RemainingPoints",
				["Type"] = PropertyTypes.IntProperty,
				["BelongsToClass"] = "/Script/JH.DomainUtil_NGP",
				["OffsetInternal"] = 0x88,
			})
		end)
		if ok then
			hasRemainingPointsProp = true
		else
			log("Warning: failed to register ToyBox_RemainingPoints property:", err)
		end
	end

	-- Snapshots keyed by stable object full name / item key / index / row name
	-- so we never retain RemoteUnrealParam userdata across calls.
	---@type table<string, { items: table<string, table<integer, int32>>, intermediateItems: table<string, table<integer, int32>>, skillCost: table<integer, int32>, skillBookCost: table<integer, int32> }>
	local savedMetadataCosts = {}
	---@type table<string, int32>
	local savedInheritPoints = {}
	---@type table<string, float>
	local savedSkinPoints = {}
	---@type { points: int32, totalText: string? }?
	local skinClickState = nil
	local visualShowHooked = false

	---@type ToyBox_DomainUtil_NGP?
	local cachedNgpUtil = nil
	---@type UJHNeoUINGP_DepartureView?
	local cachedView = nil
	---@type USkinResManager?
	local cachedSkinMgr = nil
	---@type UInheritResManager?
	local cachedInheritMgr = nil
	---@type UJHNeoUIMetadataConfig[]?
	local cachedMetas = nil

	---@return ToyBox_DomainUtil_NGP?
	local function getNgpUtil()
		if cachedNgpUtil and cachedNgpUtil:IsValid() then
			return cachedNgpUtil
		end
		local obj = FindFirstOf("DomainUtil_NGP") --[[@as ToyBox_DomainUtil_NGP]]
		if obj and obj:IsValid() then
			cachedNgpUtil = obj
			return obj
		end
		cachedNgpUtil = nil
		return nil
	end

	---@return UJHNeoUINGP_DepartureView?
	local function getDepartureView()
		if cachedView and cachedView:IsValid() then
			return cachedView
		end
		local obj = FindFirstOf("JHNeoUINGP_DepartureView") --[[@as UJHNeoUINGP_DepartureView]]
		if obj and obj:IsValid() then
			cachedView = obj
			return obj
		end
		cachedView = nil
		return nil
	end

	---@return USkinResManager?
	local function getSkinMgr()
		if cachedSkinMgr and cachedSkinMgr:IsValid() then
			return cachedSkinMgr
		end
		local obj = FindFirstOf("SkinResManager") --[[@as USkinResManager]]
		if obj and obj:IsValid() then
			cachedSkinMgr = obj
			return obj
		end
		cachedSkinMgr = nil
		return nil
	end

	---@return UInheritResManager?
	local function getInheritMgr()
		if cachedInheritMgr and cachedInheritMgr:IsValid() then
			return cachedInheritMgr
		end
		local obj = FindFirstOf("InheritResManager") --[[@as UInheritResManager]]
		if obj and obj:IsValid() then
			cachedInheritMgr = obj
			return obj
		end
		cachedInheritMgr = nil
		return nil
	end

	---@return integer
	local function applySkinTableCosts()
		local skinMgr = getSkinMgr()
		if not skinMgr or not skinMgr:IsValid() then
			return 0
		end

		local dt = skinMgr.SkinSettingTable
		if not dt or not dt:IsValid() then
			return 0
		end

		local count = 0
		local ok, err = pcall(function()
			---@param rowName string
			---@param rowData FSkinResTypes
			dt:ForEachRow(function(rowName, rowData)
				local key = getRowKey(rowName)
				if savedSkinPoints[key] == nil then
					savedSkinPoints[key] = rowData.Point
				end
				rowData.Point = 0.0
				count = count + 1
			end)
		end)
		if not ok then
			log("Warning: failed to zero SkinSettingTable:", err)
			return 0
		end
		return count
	end

	---@return UJHNeoUIMetadataConfig[]?
	local function getMetadataConfigs()
		if cachedMetas then
			local allValid = true
			for _, meta in ipairs(cachedMetas) do
				if not meta or not meta:IsValid() then
					allValid = false
					break
				end
			end
			if allValid then
				return cachedMetas
			end
			cachedMetas = nil
		end
		---@type UJHNeoUIMetadataConfig[]?
		local metas = FindAllOf("JHNeoUIMetadataConfig")
		if metas and #metas > 0 then
			cachedMetas = metas
			return metas
		end
		return nil
	end

	---@param logSummary boolean
	local function applyZeroCosts(logSummary)
		local metaCount = 0
		local itemsCount = 0
		local intermediateCount = 0
		local skillCount = 0
		local skillBookCount = 0
		local inheritCount = 0
		local skinCount = applySkinTableCosts()

		local metas = getMetadataConfigs()
		if metas then
			for _, meta in ipairs(metas) do
				if meta and meta:IsValid() then
					metaCount = metaCount + 1
					local id = meta:GetFullName()
					local saved = savedMetadataCosts[id]
					if not saved then
						saved = {
							items = {},
							intermediateItems = {},
							skillCost = {},
							skillBookCost = {},
						}
						savedMetadataCosts[id] = saved
					end

					local cfg = meta.NGPInheritanceConfig
					if cfg then
						itemsCount = itemsCount + zeroItemMap(cfg.Items, saved.items, log)
						intermediateCount = intermediateCount
							+ zeroItemMap(cfg.IntermediateItems, saved.intermediateItems, log)
						skillCount = skillCount + zeroIntArray(cfg.SkillCost, saved.skillCost, log)
						skillBookCount = skillBookCount + zeroIntArray(cfg.SkillBookCost, saved.skillBookCost, log)
					end
				end
			end
		end

		local inheritMgr = getInheritMgr()
		if inheritMgr and inheritMgr:IsValid() then
			local dt = inheritMgr.InheritResourceTable
			if dt and dt:IsValid() then
				local ok, err = pcall(function()
					---@param rowName string
					---@param rowData FInheritInfoSetting
					dt:ForEachRow(function(rowName, rowData)
						local key = getRowKey(rowName)
						if savedInheritPoints[key] == nil then
							savedInheritPoints[key] = rowData.NeedPoint
						end
						rowData.NeedPoint = 0
						inheritCount = inheritCount + 1
					end)
				end)
				if not ok then
					log("Warning: failed to zero InheritResourceTable:", err)
				end
			end
		end

		if logSummary then
			log(
				string.format(
					"Applied zero inheritance costs (metas=%d, items=%d, intermediate=%d, skills=%d, skillBooks=%d, inherits=%d, skins=%d).",
					metaCount,
					itemsCount,
					intermediateCount,
					skillCount,
					skillBookCount,
					inheritCount,
					skinCount
				)
			)
		end

		return metaCount, inheritCount, skinCount
	end

	local function tryHookDepartureView()
		if visualShowHooked then
			return
		end
		local path = "/Game/JH/JHNeoUI/Modules/NGP_Departure/BPMV_NGP_Departure.BPMV_NGP_Departure_C:EVT_VisualShow"
		if
			safeRegisterHook(path, function()
				applyZeroCosts(false)
			end, function()
				zeroDisplayedCostTexts()
				scheduleZeroDisplayedCosts(50)
			end, log)
		then
			visualShowHooked = true
		end
	end

	-- Apply as early as possible so even pre-built UI data sees 0 costs.
	local initMetaCount, _, initSkinCount = applyZeroCosts(false)

	if initSkinCount == 0 then
		NotifyOnNewObject("/Script/JH.SkinResManager", function()
			local _, _, skinCount = applyZeroCosts(false)
			return skinCount > 0
		end)
	end

	NotifyOnNewObject("/Script/JH.DomainUtil_NGP", function()
		applyZeroCosts(false)
		return true
	end)

	if initMetaCount == 0 then
		NotifyOnNewObject("/Script/JH.JHNeoUIMetadataConfig", function()
			local metaCount = applyZeroCosts(false)
			return metaCount > 0
		end)
	end

	NotifyOnNewObject("/Script/JH.JHNeoUINGP_DepartureView", function()
		tryHookDepartureView()
		scheduleZeroDisplayedCosts(50)
	end)

	NotifyOnNewObject("/Script/JH.JHNeoUINGP_SkinItem", function()
		scheduleZeroDisplayedCosts(20)
	end)

	NotifyOnNewObject("/Script/JH.JHNeoUINGP_DepartureItem", function()
		scheduleZeroDisplayedCosts(20)
	end)

	-- Zero costs and update displayed labels when the NGP Departure UI opens.
	safeRegisterHook("/Script/JH.DomainUtil_NGP:OpenNGPModule", function()
		applyZeroCosts(true)
	end, function()
		zeroDisplayedCostTexts()
		scheduleZeroDisplayedCosts(50)
		scheduleZeroDisplayedCosts(200)
	end, log)

	-- Keep cost labels displayed as 0 when switching tabs or focusing items.
	-- Left-column tab buttons call HandleMainBtn rather than HandleNaviBtnClick.
	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureBtn:HandleMainBtn", function() end, function()
		zeroDisplayedCostTexts()
		scheduleZeroDisplayedCosts(50)
	end, log)

	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureView:HandleNaviBtnClick", function() end, function()
		zeroDisplayedCostTexts()
		scheduleZeroDisplayedCosts(50)
	end, log)

	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureVM:HandleItemReceiveFocus", function() end, function()
		zeroDisplayedCostTexts()
	end, log)

	-- Handle Cloth/Skin selection even when Skin_All cached non-zero Point values
	-- before Lua callbacks ran.
	safeRegisterHook("/Script/JH.JHNeoUINGP_DepartureVM:HandleSkinItemClick", function()
		applyZeroCosts(false)
		if not hasRemainingPointsProp then
			return
		end

		local ngpUtil = getNgpUtil()
		if not ngpUtil then
			return
		end

		local ok, curPoints = pcall(function()
			return ngpUtil.ToyBox_RemainingPoints
		end)
		if not ok or type(curPoints) ~= "number" then
			return
		end

		---@type string?
		local totalText = nil
		local view = getDepartureView()
		if view then
			local txtTotal = view.TXT_TotalPoint
			if txtTotal and txtTotal:IsValid() then
				local okTxt, txt = pcall(function()
					local textVal = txtTotal:GetText() --[[@as FText]]
					return textVal:ToString()
				end)
				if okTxt then
					totalText = txt
				end
			end
		end

		skinClickState = {
			points = curPoints,
			totalText = totalText,
		}

		if curPoints < TEMP_SKIN_POINTS then
			pcall(function()
				ngpUtil.ToyBox_RemainingPoints = TEMP_SKIN_POINTS
			end)
		end
	end, function()
		if skinClickState then
			local saved = skinClickState
			skinClickState = nil

			local ngpUtil = getNgpUtil()
			if ngpUtil then
				pcall(function()
					ngpUtil.ToyBox_RemainingPoints = saved.points
				end)
			end

			if saved.totalText ~= nil then
				local view = getDepartureView()
				if view then
					local txtTotal = view.TXT_TotalPoint
					if txtTotal and txtTotal:IsValid() then
						pcall(function()
							txtTotal:SetText(FText(saved.totalText))
						end)
					end
				end
			end
		end

		zeroDisplayedCostTexts()
	end, log)

	-- Safety guards for remaining NGP actions.
	-- Only item +/- actions refresh DepartureItem/SkinItem cost text labels;
	-- skipping zeroDisplayedCostTexts on skill/inheritance clicks avoids redundant
	-- FindAllOf scans during bulk Select All.
	local itemActionHooks = {
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleItemPlus",
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleItemMinus",
	}

	for _, funcPath in ipairs(itemActionHooks) do
		safeRegisterHook(funcPath, function()
			applyZeroCosts(false)
		end, function()
			zeroDisplayedCostTexts()
		end, log)
	end

	local otherActionHooks = {
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleSkillItemClick",
		"/Script/JH.JHNeoUINGP_DepartureVM:HandleInheritanceItemClick",
		"/Script/JH.JHNeoUINGP_DepartureVM:RevertCurrentGroup",
	}

	for _, funcPath in ipairs(otherActionHooks) do
		safeRegisterHook(funcPath, function()
			applyZeroCosts(false)
		end, nil, log)
	end

	log("Registered zero inheritance costs hooks.")
end

return M
