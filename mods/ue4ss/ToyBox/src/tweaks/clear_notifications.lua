local ObjectCache = require("object_cache")
local safeRegisterHook = require("utils").safeRegisterHook

local M = {}

local CLIENT_RESTART_FN = "/Script/Engine.PlayerController:ClientRestart"
local LOADING_WIDGET_CLASS = "/Script/JH.FightMapLoadingWidget"
local VIS_COLLAPSED = 1
local VIS_HIDDEN = 2
local QUEUE_VM_CLASSES = {
	"JHNeoUIMicroPopupMsgVM",
	"GlobalMessageModuleVM",
}
local POPUP_VIEW_CLASSES = {
	"JHNeoUIMicroPopupMsgView",
	"GlobalMessageModuleView",
}

---@return boolean
local function hasPendingLoadSave()
	local saveMgr = ObjectCache.get("SaveManager") --[[@as USaveManager?]]
	if not saveMgr or not saveMgr:IsValid() then
		return false
	end
	local ok, saveObj = pcall(function()
		return saveMgr.LastLoadSaveData
	end)
	return ok and saveObj ~= nil and saveObj:IsValid()
end

---@param log ToyBoxLog
function M.enable(log)
	local hookedLoadingAnim = false

	---@param reason string
	local function clearAllNotifications(reason)
		local totalCleared = 0
		local totalActive = 0
		---@type string[]
		local details = {}

		for i = 1, #QUEUE_VM_CLASSES do
			local className = QUEUE_VM_CLASSES[i]
			local okFind, vms = pcall(function()
				return FindAllOf(className)
			end)
			if okFind and vms then
				for j = 1, #vms do
					local vm = vms[j] --[[@as (UJHNeoUIMicroPopupMsgVM|UGlobalMessageModuleVM)?]]
					if vm and vm:IsValid() then
						pcall(function()
							local queue = vm.MsgQueue
							if not queue then
								return
							end
							local before = queue:GetArrayNum()
							if before > 0 then
								queue:Empty()
								local after = queue:GetArrayNum()
								totalCleared = totalCleared + before
								details[#details + 1] = string.format("%s:%d->%d", className, before, after)
							end
						end)
					end
				end
			end
		end

		for i = 1, #POPUP_VIEW_CLASSES do
			local className = POPUP_VIEW_CLASSES[i]
			local okFind, views = pcall(function()
				return FindAllOf(className)
			end)
			if okFind and views then
				for j = 1, #views do
					local view = views[j] --[[@as (UJHNeoUIMicroPopupMsgView|UGlobalMessageModuleView)?]]
					if view and view:IsValid() then
						local clearedHere = 0
						pcall(function()
							local root = view.RootCanvas
							if not root or not root:IsValid() then
								return
							end
							local count = root:GetChildrenCount()
							for k = 0, count - 1 do
								local child = root:GetChildAt(k) --[[@as UUserWidget?]]
								if child and child:IsValid() then
									local okVis, vis = pcall(function()
										return child:GetVisibility()
									end)
									if okVis and vis ~= VIS_COLLAPSED and vis ~= VIS_HIDDEN then
										pcall(function()
											child:StopAllAnimations()
										end)
										pcall(function()
											---@diagnostic disable-next-line: param-type-mismatch
											view:HandleVEAnimStatusChanged(child, 0)
										end)
										clearedHere = clearedHere + 1
									end
								end
							end
						end)
						if clearedHere > 0 then
							totalActive = totalActive + clearedHere
							details[#details + 1] = string.format("%s:active=%d", className, clearedHere)
						end
					end
				end
			end
		end

		if totalCleared > 0 or totalActive > 0 then
			log(
				string.format(
					"Cleared %d queued and %d active notification(s) (%s) [%s].",
					totalCleared,
					totalActive,
					reason,
					table.concat(details, ", ")
				)
			)
		end
	end

	safeRegisterHook(CLIENT_RESTART_FN, function() end, function(selfParam)
		local okPc, pc = pcall(function()
			return selfParam:get()
		end)
		if not okPc or not pc or not pc:IsValid() then
			return
		end
		local okCls, clsName = pcall(function()
			return pc:GetClass():GetFullName()
		end)
		if
			okCls
			and type(clsName) == "string"
			and (clsName:find("Portal", 1, true) or clsName:find("BP_MainPlayerController", 1, true))
		then
			clearAllNotifications("main menu")
		end
	end, log)

	---@param obj UObject?
	local function tryHookLoadingWidget(obj)
		if hookedLoadingAnim or not obj or not obj:IsValid() then
			return
		end
		local okCls, clsFullName = pcall(function()
			return obj:GetClass():GetFullName()
		end)
		if not okCls or type(clsFullName) ~= "string" then
			return
		end
		local animFnPath = clsFullName:gsub("^[^ ]+ ", "") .. ":PlayIntoSceneMapAnimal"
		local animFn = StaticFindObject(animFnPath)
		if animFn and animFn:IsValid() then
			hookedLoadingAnim = safeRegisterHook(animFnPath, function()
				if hasPendingLoadSave() then
					clearAllNotifications("load save")
				end
			end, nil, log)
		end
	end

	-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
	---@param obj UFightMapLoadingWidget
	---@diagnostic disable-next-line: redundant-parameter
	NotifyOnNewObject(LOADING_WIDGET_CLASS, function(obj)
		ExecuteInGameThread(function()
			tryHookLoadingWidget(obj)
		end)
	end)

	log("Initialized clear notifications tweak.")
end

return M
