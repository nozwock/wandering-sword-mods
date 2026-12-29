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

return M
