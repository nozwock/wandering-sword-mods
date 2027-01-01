local ObjectCache = require("object_cache")
local safeRegisterHook = require("utils").safeRegisterHook
local toLuaString = require("utils").toLuaString

local M = {}

local MICRO_POPUP_TICK_FN = "/Script/JH.JHNeoUIMicroPopupMsgVM:UpdateTick"

-- We intentionally do not merge UGlobalMessageModuleVM (central banners like Mastery / Meridian
-- Points). Unlike FJHNeoUIMicroPopupMsgItem, FJHGlobalMessageItem only stores a pre-formatted FText
-- with no separate quantity field, so merging would require fragile localization-specific parsing
-- or heuristic number-diffing prone to false positives (e.g. save slot / requirement /
-- current-total messages).

---@class ToyBoxMergedPopup
---@field content string
---@field num integer
---@field colorIndex integer
---@field iconTexture UTexture2D?
---@field merged boolean

---@class ToyBoxQueueState
---@field total integer
---@field tailId integer?

---@param log ToyBoxLog
function M.enable(log)
	local isMerging = false
	---@type ToyBoxQueueState
	local state = { total = 0, tailId = nil }

	---@param queue TArray
	---@return integer total
	---@return integer? tailId
	---@return boolean unchanged
	local function checkQueueChanged(queue)
		local total = queue:GetArrayNum()
		if total <= 0 then
			state.total = 0
			state.tailId = nil
			return 0, nil, true
		end
		local tailItem = queue[total]
		local tailId = tailItem and tonumber(tailItem.MsgId) or nil
		if total == state.total and tailId ~= nil and tailId == state.tailId then
			return total, tailId, true
		end
		return total, tailId, false
	end

	---@param queue TArray
	local function recordQueueState(queue)
		local newTotal = queue:GetArrayNum()
		state.total = newTotal
		if newTotal > 0 then
			local tailItem = queue[newTotal]
			state.tailId = tailItem and tonumber(tailItem.MsgId) or nil
		else
			state.tailId = nil
		end
	end

	---@param vm UJHNeoUIMicroPopupMsgVM
	local function mergeMicroPopupQueue(vm)
		if isMerging then
			return
		end
		local queue = vm.MsgQueue
		if not queue then
			return
		end

		local total, tailId, unchanged = checkQueueChanged(queue)
		if unchanged then
			return
		end

		---@type ToyBoxMergedPopup[]
		local merged = {}
		---@type table<string, ToyBoxMergedPopup>
		local byKey = {}
		local didMerge = false
		local hasZero = false
		local okWalk = pcall(function()
			queue:ForEach(function(_, elemParam)
				local elem = elemParam:get() --[[@as FJHNeoUIMicroPopupMsgItem]]
				local msgNum = tonumber(elem.MsgNum) or 0
				if msgNum == 0 then
					hasZero = true
					return
				end
				local content = toLuaString(elem.MsgContent)
				local colorIndex = tonumber(elem.ColorIndex) or 0
				local iconTex = nil
				local okTex, tex = pcall(function()
					return elem.MsgIconTexture
				end)
				if okTex and tex and tex:IsValid() then
					iconTex = tex
				end

				local sign = msgNum < 0 and "-" or "+"
				local key = content .. "\0" .. tostring(colorIndex) .. "\0" .. sign
				local existing = byKey[key]
				if existing then
					existing.num = existing.num + msgNum
					existing.merged = true
					if not existing.iconTexture and iconTex then
						existing.iconTexture = iconTex
					end
					didMerge = true
				else
					local entry = {
						content = content,
						num = msgNum,
						colorIndex = colorIndex,
						iconTexture = iconTex,
						merged = false,
					}
					byKey[key] = entry
					merged[#merged + 1] = entry
				end
			end)
		end)

		if not okWalk then
			return
		end
		if not didMerge and not hasZero then
			state.total = total
			state.tailId = tailId
			return
		end

		if #merged > 0 then
			local uiSubsys = ObjectCache.get("JHNeoUISubsystem") --[[@as UJHNeoUISubsystem?]]
			if not uiSubsys or not uiSubsys:IsValid() then
				return
			end

			isMerging = true
			local okRebuild, err = pcall(function()
				queue:Empty()
				for i = 1, #merged do
					local entry = merged[i]
					---@diagnostic disable-next-line: missing-fields
					uiSubsys:ShowItemAcquirementMsgCommon({
						MsgId = 0,
						LayerOrder = 0,
						MsgIconTexture = entry.iconTexture,
						MsgContent = FText(entry.content),
						MsgNum = entry.num,
						ColorIndex = entry.colorIndex,
					})
				end
				recordQueueState(queue)
				log(string.format("%s MicroPopup queue: %d -> %d", didMerge and "Merged" or "Filtered", total, #merged))
			end)
			isMerging = false

			if not okRebuild then
				log("Warning: failed to rebuild MicroPopup queue -", err)
			end
		else
			isMerging = true
			local okClear, err = pcall(function()
				queue:Empty()
				recordQueueState(queue)
				log(string.format("%s MicroPopup queue: %d -> 0", didMerge and "Merged" or "Filtered", total))
			end)
			isMerging = false

			if not okClear then
				log("Warning: failed to clear MicroPopup queue -", err)
			end
		end
	end

	safeRegisterHook(MICRO_POPUP_TICK_FN, function(selfParam)
		local vm = selfParam:get() --[[@as UJHNeoUIMicroPopupMsgVM]]
		if vm and vm:IsValid() then
			mergeMicroPopupQueue(vm)
		end
	end, nil, log)

	log("Initialized stack notifications tweak.")
end

return M
