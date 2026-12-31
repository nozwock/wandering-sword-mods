local UEHelpers = require("UEHelpers.UEHelpers")
local ObjectCache = require("object_cache")
local Utils = require("utils")

local M = {}

local MAX_SKILL_LEVEL = 10
local PROTAGONIST_NPC_ID = 0
local BTN_GAP_PX = 18.0 -- matches gap between BTN_MaxUpgrading (-570) and BTN_WriteSkillBook (-340) with width 212
local GAMEPAD_TIP_DEFAULT_X = -794.386
local VISIBILITY_SELF_HIT_TEST_INVISIBLE = 4

local COMMON_BTN_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Shared/Common/Btns/JHCommon_Btn_Free.JHCommon_Btn_Free_C"
local COMMON_BTN_CLICK_FUNC = COMMON_BTN_CLASS_PATH
	.. ":BndEvt__JHCommon_Btn_BTN_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
local COMMON_BTN_GAMEPAD_FUNC = COMMON_BTN_CLASS_PATH
	.. ":BndEvt__JHCommon_Btn_JHGPCBtn_K2Node_ComponentBoundEvent_2_JHNeoUIGamepadConfirmButtonClicked__DelegateSignature"

local SKILL_CORE_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Prime/skill/core/BPMV_SkillCore.BPMV_SkillCore_C"
local SKILL_CORE_SHOW_FUNC = SKILL_CORE_CLASS_PATH .. ":EVT_VisualShow"
local SKILL_CORE_RENDER_FUNC = SKILL_CORE_CLASS_PATH .. ":EVT_RenderView"

local VIEW_CLASS_NAME = "BPMV_SkillCore_C"
local VM_CLASS_NAME = "JHNeoUISkillCoreVM"
local NPC_ID_PROP_NAME = "ToyBox_SkillCoreNPCId"
local NPC_ID_FIELD_OFFSET = 0x150 -- UJHNeoUISkillCoreVM active NPCId (v1.24.32: 0x1410cc36a, 0x1410a7651)

local safeRegisterHook = Utils.safeRegisterHook

---@param log ToyBoxLog
local function registerNpcIdProp(log)
	local ok, err = pcall(function()
		RegisterCustomProperty({
			["Name"] = NPC_ID_PROP_NAME,
			["Type"] = PropertyTypes.IntProperty,
			["BelongsToClass"] = "/Script/JH.JHNeoUISkillCoreVM",
			["OffsetInternal"] = NPC_ID_FIELD_OFFSET,
		})
	end)
	if not ok then
		log("Warning: failed to register", NPC_ID_PROP_NAME, "-", err)
	end
end

---@param vm UJHNeoUISkillCoreVM?
---@return integer
local function getActiveNpcId(vm)
	if vm and vm:IsValid() then
		local ok, npcId = pcall(function()
			return (vm --[[@as ToyBox_SkillCoreVM]]).ToyBox_SkillCoreNPCId
		end)
		if ok and type(npcId) == "number" and npcId >= 0 then
			return npcId
		end
	end
	return PROTAGONIST_NPC_ID
end

---@param npcId integer
---@return UTeamInfo?
local function getTeamInfoById(npcId)
	local qfl = ObjectCache.getStatic("/Script/JH.Default__QuestFuncLib") --[[@as UQuestFuncLib?]]
	if qfl then
		local ok, info = pcall(function()
			return qfl:GetTeamInfoById(npcId)
		end)
		if ok and info and info:IsValid() then
			return info --[[@as UTeamInfo]]
		end
	end

	local teamMgr = ObjectCache.get("TeamManager") --[[@as UTeamManager?]]
	if teamMgr then
		local ok, found = pcall(function()
			---@type UTeamInfo?
			local result = nil
			local infos = teamMgr.TeamInfos
			if infos then
				for i = 1, #infos do
					local info = infos[i]
					if info and info:IsValid() and info.NPCId == npcId then
						result = info
						break
					end
				end
			end
			return result
		end)
		if ok and found and found:IsValid() then
			return found
		end
	end

	return nil
end

---@param view ToyBox_SkillCoreView?
---@return UJHNeoUISkillCoreVM?
local function getSkillCoreVM(view)
	if view and view:IsValid() then
		local ok, foundVm = pcall(function()
			return view:GetNeoUIVM()
		end)
		if ok and foundVm and foundVm:IsValid() then
			return foundVm --[[@as UJHNeoUISkillCoreVM]]
		end
	end
	return ObjectCache.get(VM_CLASS_NAME) --[[@as UJHNeoUISkillCoreVM?]]
end

---@param vm UJHNeoUISkillCoreVM?
---@param teamInfo UTeamInfo?
---@param log ToyBoxLog
local function refreshSkillCoreUI(vm, teamInfo, log)
	if not vm or not vm:IsValid() then
		return
	end
	if teamInfo and teamInfo:IsValid() then
		pcall(function()
			vm:HandleTeamExpChange(teamInfo)
		end)
		pcall(function()
			vm:HandleTeamInfoChange(teamInfo)
		end)
	end
	local ok, err = pcall(function()
		vm:NotifyUpdateModule()
	end)
	if not ok then
		log("Warning: NotifyUpdateModule failed:", err)
	end
end

---@param view ToyBox_SkillCoreView?
---@param log ToyBoxLog
local function upgradeAllSkills(view, log)
	local vm = getSkillCoreVM(view)
	local npcId = getActiveNpcId(vm)
	local teamInfo = getTeamInfoById(npcId)
	if not teamInfo then
		log("Warning: TeamInfo not found for NPCId", npcId)
		return
	end

	local skillMgr = ObjectCache.get("SkillManager") --[[@as USkillManager?]]
	if not skillMgr then
		log("Warning: SkillManager not found.")
		return
	end

	---@type { id: integer, level: integer }[]
	local snapshot = {}
	local okSnap, snapErr = pcall(function()
		local specs = teamInfo.SkillSpecs
		if not specs then
			return
		end
		for i = 1, #specs do
			local spec = specs[i]
			if spec then
				snapshot[#snapshot + 1] = {
					id = spec.ID,
					level = spec.Level,
				}
			end
		end
	end)
	if not okSnap then
		log("Warning: failed to read SkillSpecs:", snapErr)
		return
	end

	local startMP = 0
	pcall(function()
		startMP = teamInfo.SkillExp
	end)

	local upgradedSkills = 0
	local totalLevels = 0

	-- USkillManager::SkillMaxUpgrading (v1.24.32: 0x141267490) upgrades one skill repeatedly up to its
	-- DataTable max level (or until SkillExp < cost) and returns the new level (-1 if already maxed/invalid).
	for i = 1, #snapshot do
		local entry = snapshot[i]
		if entry.level < MAX_SKILL_LEVEL then
			local okCall, newLv = pcall(function()
				return skillMgr:SkillMaxUpgrading(teamInfo, entry.id)
			end)
			if not okCall then
				log("Warning: SkillMaxUpgrading failed for skill", entry.id, "-", newLv)
				break
			end
			if type(newLv) ~= "number" then
				log("Warning: unexpected SkillMaxUpgrading return type:", type(newLv))
				break
			end
			if newLv == -1 then
				-- Already at this skill's true max level; skip without stopping.
			elseif newLv <= entry.level then
				-- Failed to gain a level (not enough Martial Points); stop on first failure.
				break
			else
				upgradedSkills = upgradedSkills + 1
				totalLevels = totalLevels + (newLv - entry.level)
			end
		end
	end

	local endMP = startMP
	pcall(function()
		endMP = teamInfo.SkillExp
	end)

	log(
		string.format(
			"Upgrade All (NPCId=%d): upgraded %d skill(s) (+%d level(s)), MP: %d -> %d.",
			npcId,
			upgradedSkills,
			totalLevels,
			startMP,
			endMP
		)
	)

	refreshSkillCoreUI(vm, teamInfo, log)
end

---@param log ToyBoxLog
function M.enable(log)
	registerNpcIdProp(log)

	---@type UJHCommon_Btn_Free_C?
	local upgradeAllBtn = nil
	local hookedBtnFuncs = false
	local hookedViewFuncs = false
	local isUpgrading = false

	---@param context RemoteUnrealParam<UJHCommon_Btn_Free_C>
	local function onUpgradeAllClicked(context)
		if isUpgrading or not upgradeAllBtn or not upgradeAllBtn:IsValid() then
			return
		end
		local clicked = context and context:get()
		if not clicked or not clicked:IsValid() or clicked:GetAddress() ~= upgradeAllBtn:GetAddress() then
			return
		end

		local view = ObjectCache.get(VIEW_CLASS_NAME) --[[@as ToyBox_SkillCoreView?]]
		isUpgrading = true
		local ok, err = pcall(function()
			upgradeAllSkills(view, log)
		end)
		isUpgrading = false
		if not ok then
			log("Warning: Upgrade All failed:", err)
		end
	end

	local function ensureButtonHooks()
		if hookedBtnFuncs then
			return
		end
		local ok1 = safeRegisterHook(COMMON_BTN_CLICK_FUNC, onUpgradeAllClicked, nil, log)
		local ok2 = safeRegisterHook(COMMON_BTN_GAMEPAD_FUNC, onUpgradeAllClicked, nil, log)
		if ok1 or ok2 then
			hookedBtnFuncs = true
		end
	end

	---@param viewArg ToyBox_SkillCoreView?
	local function ensureUpgradeAllButton(viewArg)
		local view = (viewArg and viewArg:IsValid() and viewArg or ObjectCache.get(VIEW_CLASS_NAME)) --[[@as ToyBox_SkillCoreView?]]
		if not view or not view:IsValid() then
			return
		end
		ObjectCache.set(VIEW_CLASS_NAME, view)

		local quickBtn = view.BTN_MaxUpgrading
		if not quickBtn or not quickBtn:IsValid() then
			return
		end

		local parentCanvas = quickBtn:GetParent() --[[@as UCanvasPanel?]]
		if not parentCanvas or not parentCanvas:IsValid() then
			return
		end

		if upgradeAllBtn and upgradeAllBtn:IsValid() then
			local parentOk, isSameParent = pcall(function()
				local existingParent = upgradeAllBtn:GetParent()
				return existingParent
					and existingParent:IsValid()
					and existingParent:GetAddress() == parentCanvas:GetAddress()
			end)
			if parentOk and isSameParent then
				return
			end
			upgradeAllBtn = nil
		end

		local btnClass = StaticFindObject(COMMON_BTN_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
		if not btnClass or not btnClass:IsValid() then
			pcall(function()
				btnClass = LoadAsset(COMMON_BTN_CLASS_PATH) --[[@as TSubclassOf<UUserWidget>]]
			end)
		end
		if not btnClass or not btnClass:IsValid() then
			log("Warning: could not find JHCommon_Btn_Free_C class.")
			return
		end

		local ok, err = pcall(function()
			local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") --[[@as UWidgetBlueprintLibrary]]
			if not wbl or not wbl:IsValid() then
				error("WidgetBlueprintLibrary CDO not found")
			end
			local pc = view:GetOwningPlayer() --[[@as APlayerController?]]
			if not pc or not pc:IsValid() then
				pc = UEHelpers.GetPlayerController()
			end
			local btn = wbl:Create(view, btnClass, pc) --[[@as UJHCommon_Btn_Free_C]]
			if not btn or not btn:IsValid() then
				error("WidgetBlueprintLibrary:Create returned invalid button")
			end

			local label = FText("Upgrade All")
			btn.TXT_Title = label
			btn:UpdateTitle(label)

			local slot = parentCanvas:AddChildToCanvas(btn) --[[@as UCanvasPanelSlot?]]
			local quickSlot = quickBtn.Slot --[[@as UCanvasPanelSlot?]]
			if slot and slot:IsValid() and quickSlot and quickSlot:IsValid() then
				slot:SetAutoSize(false)
				slot:SetAnchors(quickSlot:GetAnchors() --[[@as FAnchors]])
				slot:SetAlignment(quickSlot:GetAlignment() --[[@as FVector2D]])
				local pos = quickSlot:GetPosition() --[[@as FVector2D]]
				local size = quickSlot:GetSize() --[[@as FVector2D]]
				slot:SetSize({ X = size.X, Y = size.Y })
				slot:SetPosition({ X = pos.X - size.X - BTN_GAP_PX, Y = pos.Y })
				slot:SetZOrder(
					(
						quickSlot:GetZOrder() --[[@as int32]]
					) + 1
				)

				-- Shift the gamepad key tip left so it stays beside the leftmost button.
				local tip = view.IMG_GamepadKeyTip_X
				if tip and tip:IsValid() then
					local tipSlot = tip.Slot --[[@as UCanvasPanelSlot?]]
					if tipSlot and tipSlot:IsValid() then
						local tipPos = tipSlot:GetPosition() --[[@as FVector2D]]
						tipSlot:SetPosition({ X = GAMEPAD_TIP_DEFAULT_X - size.X - BTN_GAP_PX, Y = tipPos.Y })
					end
				end

				log(
					string.format(
						"Added Upgrade All button at (%.0f, %.0f) size (%.0f, %.0f), Quick Upgrade at (%.0f, %.0f).",
						pos.X - size.X - BTN_GAP_PX,
						pos.Y,
						size.X,
						size.Y,
						pos.X,
						pos.Y
					)
				)
			else
				log("Added Upgrade All button, but canvas slot was unavailable.")
			end

			-- Re-apply title after AddChildToCanvas in case Construct reset TXT_Title.
			btn.TXT_Title = label
			btn:UpdateTitle(label)
			if btn.txt and btn.txt:IsValid() then
				btn.txt:SetVisibility(VISIBILITY_SELF_HIT_TEST_INVISIBLE)
			end

			upgradeAllBtn = btn
			ensureButtonHooks()
		end)
		if not ok then
			log("Warning: failed to create Upgrade All button:", err)
		end
	end

	local function ensureViewHooks()
		if hookedViewFuncs then
			return
		end
		local showObj = StaticFindObject(SKILL_CORE_SHOW_FUNC)
		local renderObj = StaticFindObject(SKILL_CORE_RENDER_FUNC)
		if (not showObj or not showObj:IsValid()) and (not renderObj or not renderObj:IsValid()) then
			return
		end
		-- Non-/Script/ Blueprint hooks: UE4SS runs arg 2 as post-hook and ignores arg 3.
		local ok1 = showObj
			and showObj:IsValid()
			and safeRegisterHook(SKILL_CORE_SHOW_FUNC, function(context)
				local selfObj = context and context:get() --[[@as ToyBox_SkillCoreView?]]
				ExecuteInGameThread(function()
					ensureUpgradeAllButton(selfObj)
				end)
			end, nil, log)
		local ok2 = renderObj
			and renderObj:IsValid()
			and safeRegisterHook(SKILL_CORE_RENDER_FUNC, function(context)
				local selfObj = context and context:get() --[[@as ToyBox_SkillCoreView?]]
				ExecuteInGameThread(function()
					ensureUpgradeAllButton(selfObj)
				end)
			end, nil, log)
		if ok1 or ok2 then
			hookedViewFuncs = true
		end
	end

	-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
	---@param obj ToyBox_SkillCoreView
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject("/Script/JH.JHNeoUISkillCoreView", function(obj)
		ObjectCache.set(VIEW_CLASS_NAME, obj)
		ExecuteInGameThread(function()
			ensureViewHooks()
		end)
		ExecuteInGameThreadWithDelay(100, function()
			ensureViewHooks()
			ensureUpgradeAllButton(obj)
		end)
	end)

	---@param obj ToyBox_SkillCoreView
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject(SKILL_CORE_CLASS_PATH, function(obj)
		ObjectCache.set(VIEW_CLASS_NAME, obj)
		ExecuteInGameThread(function()
			ensureViewHooks()
		end)
		ExecuteInGameThreadWithDelay(100, function()
			ensureViewHooks()
			ensureUpgradeAllButton(obj)
		end)
	end)

	ensureViewHooks()
	log("Registered Upgrade All skills hooks.")
end

return M
