local M = {}

-- Player NPCId (matches native global at .rdata VA 0x1442847ac).
local PLAYER_NPC_ID = 0
-- Safety cap per item stack when transferring stackable items via SwapNPCItemSpec.
local MAX_STACK_TRANSFER = 999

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

---@param npcId int32
---@return UTeamInfo?
local function getNPCTeamInfo(npcId)
	local npcMgr = FindFirstOf("NPCManager") --[[@as UNPCManager]]
	if npcMgr and npcMgr:IsValid() then
		local ok, info = pcall(function()
			local param = npcMgr.NPCInfos:Find(npcId) --[[@as RemoteUnrealParam<UTeamInfo>?]]
			return param and param:get() or nil
		end)
		if ok and info and info:IsValid() then
			return info
		end
	end
	local questFuncLib = StaticFindObject("/Script/JH.Default__QuestFuncLib") --[[@as UQuestFuncLib]]
	if questFuncLib and questFuncLib:IsValid() then
		local ok, info = pcall(function()
			return questFuncLib:GetTeamInfoById(npcId) --[[@as UTeamInfo?]]
		end)
		if ok and info and info:IsValid() then
			return info
		end
	end
	return nil
end

---@param spec UItemInfoSpec
---@return boolean canTake, boolean canStack
local function getItemCompareFlags(spec)
	local ok, canTake, canStack = pcall(function()
		local def = spec:GetDef() --[[@as FItemInfoSetting?]]
		if not def then
			return false, false
		end
		return not def.bCantTakeFromCompare, def.bCanStack == true
	end)
	if ok then
		return canTake, canStack
	end
	return false, false
end

---@param npcId int32
---@param log ToyBoxLog
---@return UItemInfoSpec[]?
local function transferRemainingNPCItems(npcId, log)
	local itemMgr = FindFirstOf("ItemManager") --[[@as UItemManager]]
	if not itemMgr or not itemMgr:IsValid() then
		log("Warning: ItemManager unavailable during spar loot transfer.")
		return nil
	end

	local npcInfo = getNPCTeamInfo(npcId)
	if not npcInfo or not npcInfo:IsValid() then
		return nil
	end

	-- Snapshot eligible items before calling SwapNPCItemSpec so removing entries from the NPC's
	-- ItemSpecs array never invalidates iteration.
	---@type { spec: UItemInfoSpec, defId: int32, count: integer, canStack: boolean }[]
	local toTake = {}
	local okScan, errScan = pcall(function()
		npcInfo.ItemSpecs:ForEach(function(_, entryParam)
			local spec = entryParam:get() --[[@as UItemInfoSpec?]]
			if spec and spec:IsValid() then
				local canTake, canStack = getItemCompareFlags(spec)
				if canTake then
					local count = canStack and math.max(1, math.min(spec.Num, MAX_STACK_TRANSFER)) or 1
					toTake[#toTake + 1] = {
						spec = spec,
						defId = spec.ItemDefId,
						count = count,
						canStack = canStack,
					}
				end
			end
		end)
	end)
	if not okScan then
		log("Warning: failed to scan NPC inventory for spar loot:", errScan)
		return nil
	end

	local uiSubsystem = FindFirstOf("JHNeoUISubsystem") --[[@as UJHNeoUISubsystem]]
	local hasUISubsystem = uiSubsystem and uiSubsystem:IsValid()

	---@type UItemInfoSpec[]
	local transferredSpecs = {}
	for _, entry in ipairs(toTake) do
		local steps = entry.canStack and entry.count or 1
		local taken = 0
		for _ = 1, steps do
			if not entry.spec or not entry.spec:IsValid() then
				break
			end
			local okSwap, errSwap = pcall(function()
				itemMgr:SwapNPCItemSpec(npcId, PLAYER_NPC_ID, entry.spec)
			end)
			if not okSwap then
				log("Warning: SwapNPCItemSpec failed for item", entry.defId, "from NPC", npcId, "-", errSwap)
				break
			end
			taken = taken + 1
			transferredSpecs[#transferredSpecs + 1] = entry.spec
		end
		if taken > 0 and hasUISubsystem then
			pcall(function()
				uiSubsystem:ShowItemAcquirementMsg(entry.defId, taken)
			end)
		end
	end

	if #transferredSpecs > 0 then
		log(string.format("sparLootAll: transferred %d additional item(s) from NPC %d.", #transferredSpecs, npcId))
		return transferredSpecs
	end
	return nil
end

---@param log ToyBoxLog
function M.enable(log)
	---@type int32?
	local pendingNpcId = nil
	---@type UItemInfoSpec[]?
	local pendingExtraSpecs = nil

	-- RollItemAndDlgs runs native random selection (1-3 eligible items, skipping
	-- bCantTakeFromCompare and handling special quest items). Transfer everything eligible that
	-- remains in the NPC's inventory right after it finishes.
	safeRegisterHook(
		"/Script/JH.CompareSystem:RollItemAndDlgs",
		---@param npcIdParam RemoteUnrealParam<int32>
		function(_, npcIdParam)
			pendingNpcId = nil
			pendingExtraSpecs = nil
			if not npcIdParam then
				return
			end
			local ok, npcId = pcall(function()
				return npcIdParam:get()
			end)
			if ok and type(npcId) == "number" and npcId ~= PLAYER_NPC_ID then
				pendingNpcId = npcId
			end
		end,
		function()
			local npcId = pendingNpcId
			pendingNpcId = nil
			if npcId == nil then
				return
			end
			pendingExtraSpecs = transferRemainingNPCItems(npcId, log)
		end,
		log
	)

	-- Replace InItems in OpenGatherResult PreHook so the native post-spar reward popup displays
	-- every item won instead of only the 1-3 rolled.  (BP_CompareSystem_Base calls OpenGatherResult
	-- via ProcessEvent, then Activate() which invokes StartOpenGatherResult directly in C++.)
	safeRegisterHook(
		"/Script/JH.AsyncTaskOpenGatherResult:OpenGatherResult",
		---@param inItemsParam RemoteUnrealParam<TArray<UItemInfoSpec>>
		function(_, _, inItemsParam)
			if not pendingExtraSpecs then
				return
			end
			local extras = pendingExtraSpecs
			pendingExtraSpecs = nil

			if not inItemsParam then
				return
			end

			local ok, err = pcall(function()
				local inItems = inItemsParam:get()
				---@type UItemInfoSpec[]
				local combined = {}
				if inItems then
					inItems:ForEach(function(_, entryParam)
						local spec = entryParam:get() --[[@as UItemInfoSpec?]]
						if spec and spec:IsValid() then
							combined[#combined + 1] = spec
						end
					end)
				end
				for _, spec in ipairs(extras) do
					if spec and spec:IsValid() then
						combined[#combined + 1] = spec
					end
				end
				inItemsParam:set(combined)
				log(string.format("Spar loot all: updated reward popup to %d item(s).", #combined))
			end)
			if not ok then
				log("Warning: failed to append extra spar loot to reward popup:", err)
			end
		end,
		nil,
		log
	)

	log("Registered spar loot all hooks.")
end

return M
