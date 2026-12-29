local objectCache = require("object_cache")

local M = {}

local ON_SELECTED_TURN_MODE_FN = "/Script/JH.AsyncTaskChangeFightMap:OnSelectedTurnMode"
local BATTLE_VIEW_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Battle/BPMV_JHBattleModule.BPMV_JHBattleModule_C"
local BATTLE_VIEW_VISUAL_SHOW_FN = BATTLE_VIEW_CLASS_PATH .. ":EVT_VisualShow"
local BATTLE_VIEW_UPDATE_AUTO_FN = BATTLE_VIEW_CLASS_PATH .. ":EVT_UpdateAutoBattleBtnStatus"

---@param funcPath string
---@param preFn fun(...: any): any
---@param log ToyBoxLog
---@return boolean
local function safeRegisterHook(funcPath, preFn, log)
	local ok, err = pcall(function()
		RegisterHook(funcPath, preFn)
	end)
	if not ok then
		log(string.format("Failed to hook %s: %s", funcPath, tostring(err)))
		return false
	end
	return true
end

---@param log ToyBoxLog
---@param mode ToyBoxBattleAutoMode
function M.enable(log, mode)
	if mode == "none" then
		return
	end
	if mode ~= "manualOnStory" and mode ~= "manualOnAll" then
		log(string.format("Warning: unknown battleAutoMode '%s'; skipping.", tostring(mode)))
		return
	end

	local pendingManual = false
	local hookedBattleView = false

	---@param view UJHNeoUIBattleModuleView
	---@return boolean
	local function applyManualMode(view)
		if not pendingManual or not view or not view:IsValid() then
			return false
		end
		-- Clear before calling DisableAutoBattle because it invokes EVT_UpdateAutoBattleBtnStatus.
		pendingManual = false
		local ok, err = pcall(function()
			view:DisableAutoBattle()
		end)
		if not ok then
			pendingManual = true
			log("Failed to disable Auto battle mode:", tostring(err))
			return false
		end
		-- log(string.format("Forced battle Auto mode to Manual (%s).", mode))
		return true
	end

	---@return boolean
	local function tryHookBattleView()
		if hookedBattleView then
			return true
		end
		local showFn = StaticFindObject(BATTLE_VIEW_VISUAL_SHOW_FN)
		local updateFn = StaticFindObject(BATTLE_VIEW_UPDATE_AUTO_FN)
		if not showFn or not showFn:IsValid() or not updateFn or not updateFn:IsValid() then
			return false
		end

		---@param Context RemoteUnrealParam<UJHNeoUIBattleModuleView>
		local function onBattleViewEvent(Context)
			local view = Context:get()
			if view and view:IsValid() then
				objectCache.set("BPMV_JHBattleModule_C", view)
				applyManualMode(view)
			end
		end

		local okShow = safeRegisterHook(BATTLE_VIEW_VISUAL_SHOW_FN, onBattleViewEvent, log)
		local okUpdate = safeRegisterHook(BATTLE_VIEW_UPDATE_AUTO_FN, onBattleViewEvent, log)
		if okShow or okUpdate then
			hookedBattleView = true
			return true
		end
		return false
	end

	local function onBeforeBattle()
		pendingManual = true
		local view = objectCache.get("BPMV_JHBattleModule_C") --[[@as UJHNeoUIBattleModuleView?]]
		if view then
			applyManualMode(view)
		end
	end

	-- Got the idea from: https://clipback.tv/clip/UpOG5pbB (https://youtu.be/alR93RfwHxk?t=7568)
	if mode == "manualOnStory" then
		-- OnSelectedTurnMode is bound via AddDynamic when the Turn-based / Real-time story battle
		-- prompt is shown, regardless of which option (0 = Turn-based, 1 = Real-time) the player picks.
		safeRegisterHook(ON_SELECTED_TURN_MODE_FN, onBeforeBattle, log)
	else
		-- AFightManager is the base class for every battle manager (story, encounter, spar, arena, tower).
		NotifyOnNewObject("/Script/JH.FightManager", onBeforeBattle)
	end

	if not tryHookBattleView() then
		-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
		---@param Obj UJHNeoUIBattleModuleView
		---@diagnostic disable-next-line: redundant-parameter
		NotifyOnNewObject("/Script/JH.JHNeoUIBattleModuleView", function(Obj)
			objectCache.set("BPMV_JHBattleModule_C", Obj)
			---@diagnostic disable-next-line: redundant-return-value
			return tryHookBattleView()
		end)
	end

	log(string.format("Initialized battle auto mode tweak (%s).", mode))
end

return M
