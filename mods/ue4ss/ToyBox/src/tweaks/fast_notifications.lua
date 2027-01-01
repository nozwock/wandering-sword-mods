local ObjectCache = require("object_cache")
local safeRegisterHook = require("utils").safeRegisterHook

local M = {}

local GLOBAL_MSG_TICK_FN = "/Script/JH.GlobalMessageModuleVM:UpdateTick"
local RAMP_THRESHOLD = 5
local MAX_SPEED = 8.0

---@param queueLen integer
---@return number
local function getSpeedMultiplier(queueLen)
	if queueLen <= RAMP_THRESHOLD then
		return 1.0
	end
	local speed = queueLen / RAMP_THRESHOLD
	if speed > MAX_SPEED then
		return MAX_SPEED
	end
	return speed
end

---@param ve UGlobalMessageModuleVE
---@return UWidgetAnimation?
local function getMoveAnim(ve)
	local typed = ve --[[@as UVE_JHMessage_C]]
	local anim = typed.TranslationAnim
	if anim and anim:IsValid() then
		return anim
	end
	return nil
end

---@param log ToyBoxLog
function M.enable(log)
	local preQueueLen = 0
	local currentSpeed = 1.0
	local lastAppliedSpeed = 1.0

	---@param speed number
	local function applySpeedToActiveVEs(speed)
		local view = ObjectCache.get("GlobalMessageModuleView") --[[@as UGlobalMessageModuleView?]]
		if not view or not view:IsValid() then
			return
		end
		pcall(function()
			local root = view.RootCanvas
			if not root or not root:IsValid() then
				return
			end
			local count = root:GetChildrenCount()
			for k = 0, count - 1 do
				local child = root:GetChildAt(k) --[[@as UGlobalMessageModuleVE?]]
				if child and child:IsValid() then
					local vis = child:GetVisibility()
					if vis ~= 1 and vis ~= 2 then
						local anim = getMoveAnim(child)
						if anim then
							child:SetPlaybackSpeed(anim, speed)
						end
					end
				end
			end
		end)
	end

	safeRegisterHook(GLOBAL_MSG_TICK_FN, function(selfParam, deltaParam)
		local vm = selfParam:get() --[[@as UGlobalMessageModuleVM?]]
		if not vm or not vm:IsValid() then
			preQueueLen = 0
			return
		end
		local queue = vm.MsgQueue
		if not queue then
			preQueueLen = 0
			return
		end
		local q = queue:GetArrayNum()
		preQueueLen = q
		local speed = getSpeedMultiplier(q)
		currentSpeed = speed

		if speed > 1.0 then
			local dt = deltaParam:get() --[[@as number]]
			if type(dt) == "number" then
				deltaParam:set(dt * speed)
			end
		end
	end, function(selfParam)
		local vm = selfParam:get() --[[@as UGlobalMessageModuleVM?]]
		if not vm or not vm:IsValid() then
			return
		end
		local queue = vm.MsgQueue
		if not queue then
			return
		end
		local popped = queue:GetArrayNum() < preQueueLen
		local speedChanged = math.abs(currentSpeed - lastAppliedSpeed) >= 0.5
			or (currentSpeed == 1.0 and lastAppliedSpeed ~= 1.0)
		if speedChanged or (popped and currentSpeed > 1.0) then
			lastAppliedSpeed = currentSpeed
			applySpeedToActiveVEs(currentSpeed)
		end
	end, log)

	log("Initialized fast notifications tweak.")
end

return M
