local M = {}

---@type table<string, UObject>
local _cache = {}

---@param name string
---@return UObject?
function M.get(name)
	local cached = _cache[name]
	if cached and cached:IsValid() then
		return cached
	end
	local obj = FindFirstOf(name)
	if obj and obj:IsValid() then
		_cache[name] = obj
		return obj
	end
	_cache[name] = nil
	return nil
end

---@param path string
---@return UObject?
function M.getStatic(path)
	local cached = _cache[path]
	if cached and cached:IsValid() then
		return cached
	end
	local obj = StaticFindObject(path)
	if obj and obj:IsValid() then
		_cache[path] = obj
		return obj
	end
	_cache[path] = nil
	return nil
end

---@param key string
---@return UObject?
function M.peek(key)
	local cached = _cache[key]
	if cached and cached:IsValid() then
		return cached
	end
	_cache[key] = nil
	return nil
end

---@param key string
---@param obj UObject?
function M.set(key, obj)
	if obj and obj:IsValid() then
		_cache[key] = obj
	else
		_cache[key] = nil
	end
end

return M
