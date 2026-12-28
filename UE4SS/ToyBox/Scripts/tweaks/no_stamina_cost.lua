local M = {}

-- EActionType::CAttr (4) / EActionType::CBAttr (9)
local ACTION_TYPE_CATTR = 4
local ACTION_TYPE_CBATTR = 9
-- EPropertyType::JingLi (44)
local PROPERTY_TYPE_JINGLI = 44
-- Player NPCId (matches native global at .rdata VA 0x1442847ac).
local PLAYER_NPC_ID = 0
-- Highest hardcoded Consult stamina check (0x144062298 = 60.0 without trait 0x19a2e).
local MIN_CONSULT_JINGLI = 60.0

---@param funcPath string
---@param preFn fun(...: RemoteUnrealParam): any
---@param postFn (fun(...: RemoteUnrealParam): any)?
---@param log ToyBoxLog
---@return boolean
local function safeRegisterHook(funcPath, preFn, postFn, log)
	local ok, err = pcall(function()
		if postFn then
			-- ue4ss/Mods/shared/Types.lua omits optional 3rd post-hook parameter.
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

---@return UTeamInfo?
local function getPlayerTeamInfo()
	local teamMgr = FindFirstOf("TeamManager") --[[@as UTeamManager]]
	if not teamMgr or not teamMgr:IsValid() then
		return nil
	end
	---@type UTeamInfo?
	local found = nil
	pcall(function()
		teamMgr.TeamInfos:ForEach(function(_, entryParam)
			local info = entryParam:get() --[[@as UTeamInfo?]]
			if info and info:IsValid() and info.NPCId == PLAYER_NPC_ID then
				found = info
				return true
			end
		end)
	end)
	return found
end

---@param attrSet UJHAttributeSet
---@return float?, float?
local function readJingLi(attrSet)
	local ok, baseVal, curVal = pcall(function()
		return attrSet.JingLi.BaseValue, attrSet.JingLi.CurrentValue
	end)
	if ok and type(baseVal) == "number" and type(curVal) == "number" then
		return baseVal, curVal
	end
	return nil, nil
end

---@param teamInfo UTeamInfo
---@param attrSet UJHAttributeSet
---@param baseVal float
---@param curVal float
local function writeJingLi(teamInfo, attrSet, baseVal, curVal)
	pcall(function()
		attrSet.JingLi.BaseValue = baseVal
		attrSet.JingLi.CurrentValue = curVal
	end)
	local hudVM = FindFirstOf("JHNeoUIHUDLowVM") --[[@as UJHNeoUIHUDLowVM]]
	if hudVM and hudVM:IsValid() then
		pcall(function()
			hudVM:HandleTeamAttributeChange(teamInfo)
		end)
	end
end

---@param log ToyBoxLog
---@return integer
local function zeroGatherTable(log)
	local gatherMgr = FindFirstOf("GatherResManager") --[[@as UGatherResManager]]
	if not gatherMgr or not gatherMgr:IsValid() then
		return 0
	end
	local dt = gatherMgr.GatherDataTable
	if not dt or not dt:IsValid() then
		return 0
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FGatherInfoSetting
		dt:ForEachRow(function(_, rowData)
			rowData.JingLiCost = 0.0
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to zero GatherDataTable:", err)
		return 0
	end
	return count
end

---@param log ToyBoxLog
---@return integer
local function zeroFishingTable(log)
	local fishingMgr = FindFirstOf("JHWMS_FishingManager") --[[@as UJHWMS_FishingManager]]
	if not fishingMgr or not fishingMgr:IsValid() then
		return 0
	end
	local dt = fishingMgr.FishingDataTable
	if not dt or not dt:IsValid() then
		return 0
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FFishingSetting
		dt:ForEachRow(function(_, rowData)
			rowData.VigourCost = 0
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to zero FishingDataTable:", err)
		return 0
	end
	return count
end

-- Note: zeroing SkillResManager.SkillSettingTable.ConsultVigorCost currently doesn't affect Consult
-- because ConsultSpell, HandleConsultConfirm, and the Consult UI all use hardcoded 30/60 costs;
-- kept just in case anything reads this column.
---@param log ToyBoxLog
---@return integer
local function zeroSkillConsultTable(log)
	local skillMgr = FindFirstOf("SkillResManager") --[[@as USkillResManager]]
	if not skillMgr or not skillMgr:IsValid() then
		return 0
	end
	local dt = skillMgr.SkillSettingTable
	if not dt or not dt:IsValid() then
		return 0
	end
	local count = 0
	local ok, err = pcall(function()
		---@param _ string
		---@param rowData FSkillSetting
		dt:ForEachRow(function(_, rowData)
			rowData.ConsultVigorCost = 0.0
			count = count + 1
		end)
	end)
	if not ok then
		log("Warning: failed to zero SkillSettingTable.ConsultVigorCost:", err)
		return 0
	end
	return count
end

---@param setting FActionSetting
---@return boolean modified
local function zeroStaminaAction(setting)
	local t = setting.Type
	if
		(t == ACTION_TYPE_CATTR or t == ACTION_TYPE_CBATTR)
		and setting.ID == PROPERTY_TYPE_JINGLI
		and setting.Num <= 0
	then
		setting.Num = 0.0
		return true
	end
	return false
end

---@param log ToyBoxLog
function M.enable(log)
	---@type { base: float, cur: float }?
	local savedJingLi = nil
	local consultDepth = 0
	local gatherZeroed = false
	local fishingZeroed = false
	local skillZeroed = false

	local function ensureGatherZeroed()
		if not gatherZeroed and zeroGatherTable(log) > 0 then
			gatherZeroed = true
			return true
		end
		return false
	end

	local function ensureFishingZeroed()
		if not fishingZeroed and zeroFishingTable(log) > 0 then
			fishingZeroed = true
			return true
		end
		return false
	end

	local function ensureSkillZeroed()
		if not skillZeroed and zeroSkillConsultTable(log) > 0 then
			skillZeroed = true
			return true
		end
		return false
	end

	-- Each DataTable stays mutated for the session, so only zero tables that haven't been processed
	-- yet (handling subsystems that were constructed before their table loaded).
	local function applyZeroStaminaTables()
		local g = ensureGatherZeroed()
		local f = ensureFishingZeroed()
		local s = ensureSkillZeroed()
		if g or f or s then
			log(
				string.format(
					"Applied zero stamina costs (gathers=%s, fishing=%s, skills=%s).",
					tostring(gatherZeroed),
					tostring(fishingZeroed),
					tostring(skillZeroed)
				)
			)
		end
	end

	local function onConsultPre()
		if consultDepth == 0 then
			savedJingLi = nil
			local teamInfo = getPlayerTeamInfo()
			if teamInfo and teamInfo:IsValid() then
				local attrSet = teamInfo.AttributeSet
				if attrSet and attrSet:IsValid() then
					local baseVal, curVal = readJingLi(attrSet)
					if baseVal ~= nil and curVal ~= nil then
						savedJingLi = { base = baseVal, cur = curVal }
						-- Ensure hardcoded Consult stamina checks (30 / 60) don't block when the
						-- player entered the action with low stamina.
						if curVal < MIN_CONSULT_JINGLI then
							local maxVal = nil
							pcall(function()
								maxVal = attrSet.MaxJingLi.CurrentValue
							end)
							local tempVal = (type(maxVal) == "number" and maxVal > MIN_CONSULT_JINGLI) and maxVal
								or MIN_CONSULT_JINGLI
							writeJingLi(teamInfo, attrSet, tempVal, tempVal)
						end
					end
				end
			end
		end
		consultDepth = consultDepth + 1
	end

	local function onConsultPost()
		if consultDepth <= 0 then
			return
		end
		consultDepth = consultDepth - 1
		if consultDepth > 0 or not savedJingLi then
			return
		end

		local saved = savedJingLi
		savedJingLi = nil

		local teamInfo = getPlayerTeamInfo()
		if not teamInfo or not teamInfo:IsValid() then
			return
		end
		local attrSet = teamInfo.AttributeSet
		if not attrSet or not attrSet:IsValid() then
			return
		end
		local baseVal, curVal = readJingLi(attrSet)
		if baseVal ~= nil and curVal ~= nil and (baseVal < saved.base or curVal < saved.cur) then
			writeJingLi(teamInfo, attrSet, math.max(baseVal, saved.base), math.max(curVal, saved.cur))
		end
	end

	applyZeroStaminaTables()

	if not gatherZeroed then
		NotifyOnNewObject("/Script/JH.GatherResManager", ensureGatherZeroed)
	end
	if not fishingZeroed then
		NotifyOnNewObject("/Script/JH.JHWMS_FishingManager", ensureFishingZeroed)
	end
	if not skillZeroed then
		NotifyOnNewObject("/Script/JH.SkillResManager", ensureSkillZeroed)
	end

	safeRegisterHook("/Script/JH.SaveManager:LoadSaveData", function() end, function()
		applyZeroStaminaTables()
	end, log)

	safeRegisterHook("/Script/JH.SaveManager:LoadSlot", function() end, function()
		applyZeroStaminaTables()
	end, log)

	-- Zero VigourCost parameter passed to the fishing UI (in case anything overrides the table).
	safeRegisterHook(
		"/Script/JH.JHNeoUIOpenFishingAction:ShowFishingUI",
		---@param vigourCostParam RemoteUnrealParam<int32>
		function(_, _, _, _, vigourCostParam)
			if not vigourCostParam then
				return
			end
			pcall(function()
				if vigourCostParam:get() > 0 then
					vigourCostParam:set(0)
				end
			end)
		end,
		nil,
		log
	)

	-- Prevent Blueprint/Quest actions from subtracting JingLi.
	-- Also clear bShowMsg when Num <= 0: ApplyAction has no Num == 0 formatting branch, so leaving
	-- bShowMsg = true displays the widget's default "Text Block" placeholder (e.g. "Stamina Text
	-- Block" when fishing passes 0 - VigourCost).
	safeRegisterHook(
		"/Script/JH.QuestFuncLib:ApplyAction",
		---@param settingParam RemoteUnrealParam<FActionSetting>
		---@param bShowMsgParam RemoteUnrealParam<boolean>
		function(_, settingParam, _, bShowMsgParam)
			if not settingParam then
				return
			end
			pcall(function()
				if zeroStaminaAction(settingParam:get()) and bShowMsgParam then
					bShowMsgParam:set(false)
				end
			end)
		end,
		nil,
		log
	)

	safeRegisterHook(
		"/Script/JH.QuestFuncLib:ApplyActions",
		---@param settingsParam RemoteUnrealParam<TArray<FActionSetting>>
		---@param bShowMsgParam RemoteUnrealParam<boolean>
		function(_, settingsParam, _, bShowMsgParam)
			if not settingsParam then
				return
			end
			pcall(function()
				local arr = settingsParam:get()
				if not arr then
					return
				end
				local total = 0
				local zeroed = 0
				arr:ForEach(function(_, entryParam)
					total = total + 1
					local entry = entryParam:get() --[[@as FActionSetting]]
					if zeroStaminaAction(entry) then
						zeroed = zeroed + 1
					end
				end)
				if total > 0 and zeroed == total and bShowMsgParam then
					bShowMsgParam:set(false)
				end
			end)
		end,
		nil,
		log
	)

	-- Prevent Blueprint AddFloatAttribute calls from subtracting player JingLi.
	safeRegisterHook(
		"/Script/JH.NPCFuncLib:AddFloatAttribute",
		---@param npcIdParam RemoteUnrealParam<int32>
		---@param attrParam RemoteUnrealParam<FGameplayAttribute>
		---@param deltaParam RemoteUnrealParam<float>
		---@param bShowMsgParam RemoteUnrealParam<boolean>
		function(_, npcIdParam, attrParam, deltaParam, bShowMsgParam)
			if not npcIdParam or not attrParam or not deltaParam then
				return
			end
			pcall(function()
				if npcIdParam:get() ~= PLAYER_NPC_ID then
					return
				end
				local attr = attrParam:get()
				local nameObj = attr and attr.AttributeName
				if not nameObj or nameObj:ToString() ~= "JingLi" then
					return
				end
				if deltaParam:get() <= 0 then
					deltaParam:set(0.0)
					if bShowMsgParam then
						bShowMsgParam:set(false)
					end
				end
			end)
		end,
		nil,
		log
	)

	-- Consult actions deduct hardcoded -30/-60 JingLi directly in C++ (bypassing ProcessEvent).
	safeRegisterHook("/Script/JH.ConsultSystem:ConsultSpell", onConsultPre, onConsultPost, log)
	safeRegisterHook("/Script/JH.JHNeoUIConsultVM:HandleConsultConfirm", onConsultPre, onConsultPost, log)

	log("Registered no stamina cost hooks.")
end

return M
