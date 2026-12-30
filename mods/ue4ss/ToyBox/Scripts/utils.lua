local M = {}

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
