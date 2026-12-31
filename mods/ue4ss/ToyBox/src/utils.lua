local ObjectCache = require("object_cache")

local M = {}

-- Player NPCId (matches native global at .rdata VA 0x1442847ac in v1.24.32).
M.PLAYER_NPC_ID = 0

---@param npcId integer
---@return UTeamInfo?
function M.getTeamInfoById(npcId)
	local qfl = ObjectCache.getStatic("/Script/JH.Default__QuestFuncLib") --[[@as UQuestFuncLib?]]
	if qfl then
		local ok, info = pcall(function()
			return qfl:GetTeamInfoById(npcId) --[[@as UTeamInfo?]]
		end)
		if ok and info and info:IsValid() then
			return info
		end
	end

	local teamMgr = ObjectCache.get("TeamManager") --[[@as UTeamManager?]]
	if teamMgr then
		---@type UTeamInfo?
		local found = nil
		pcall(function()
			teamMgr.TeamInfos:ForEach(function(_, entryParam)
				local info = entryParam:get() --[[@as UTeamInfo?]]
				if info and info:IsValid() and info.NPCId == npcId then
					found = info
					return true
				end
			end)
		end)
		if found and found:IsValid() then
			return found
		end
	end

	local npcMgr = ObjectCache.get("NPCManager") --[[@as UNPCManager?]]
	if npcMgr then
		local ok, info = pcall(function()
			local param = npcMgr.NPCInfos:Find(npcId) --[[@as RemoteUnrealParam<UTeamInfo>?]]
			return param and param:get() or nil
		end)
		if ok and info and info:IsValid() then
			return info
		end
	end

	return nil
end

---@param funcPath string
---@param preFn fun(...: RemoteUnrealParam): any
---@param postFn (fun(...: RemoteUnrealParam): any)?
---@param log ToyBoxLog
---@return boolean
function M.safeRegisterHook(funcPath, preFn, postFn, log)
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

---@param value string|FString|FText|any
---@return string
function M.toLuaString(value)
	if value == nil then
		return ""
	end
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

---@param s string
---@return string
function M.normalizeNewlines(s)
	return (s:gsub("\r\n", "\n"))
end

return M
