local M = {}

-- ExtraDifficultyBuff row ID for Blessed Craftsmanship (ActingBuffId 105009).
local BLESSED_CRAFTSMANSHIP_ID = 5
-- EActionType::CAttr (4), 5 (float attr), CBAttr (9)
local ACTION_TYPE_CATTR = 4
local ACTION_TYPE_ATTR5 = 5
local ACTION_TYPE_CBATTR = 9
-- EItemRandPoolType::Normal (1) / Fusion (2)
local RAND_POOL_NORMAL = 1
-- Base-action bonus scale used when ActingBuffId 105009 is active (0x144062260 = 0.1).
local MAX_BASE_BONUS_SCALE = 0.1
-- Rand-action multiplier used when ActingBuffId 105009 is active or bDrop=false (0x144240720 = 1.1).
local MAX_RAND_ACTION_SCALE = 1.1
-- Equipment EItemSubType values accepted by native check 0x1412533e0 (with !bCantUse).
local EQUIPMENT_SUBTYPES = {
	[1] = true, -- Sword
	[2] = true, -- Sabre
	[3] = true, -- Spear
	[4] = true, -- Fist
	[5] = true, -- HiddenWeapon
	[6] = true, -- OtherWeapons
	[10] = true, -- Clothing
	[11] = true, -- Hat
	[12] = true, -- Shoes
	[13] = true, -- Ornament
}
-- Attribute IDs for which native helper 0x140fa1b60 skips integer rounding (float/percent stats).
local FLOAT_ATTR_IDS = {
	[10] = true,
	[12] = true,
	[13] = true,
	[15] = true,
	[17] = true,
	[19] = true,
	[21] = true,
	[23] = true,
	[25] = true,
	[40] = true,
	[41] = true,
	[50] = true,
	[53] = true,
	[56] = true,
	[57] = true,
	[60] = true,
}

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

---@param base FActionSetting
---@return { Type: EActionType, ID: int32, Num: float }?
local function scaleMaxRandAction(base)
	local t = base.Type
	local num = base.Num
	-- Mirror 0x141236a91..0x141236af6 + ScaleAction (0x140f983c0): only Types 4, 5, 9 are scaled.
	if t == ACTION_TYPE_CATTR or t == ACTION_TYPE_CBATTR then
		if FLOAT_ATTR_IDS[base.ID] then
			num = num * MAX_RAND_ACTION_SCALE
		else
			num = math.floor(num * MAX_RAND_ACTION_SCALE + 0.5)
			if num < 1 then
				return nil
			end
		end
	elseif t == ACTION_TYPE_ATTR5 then
		num = num * MAX_RAND_ACTION_SCALE
	end
	if num == 0 then
		return nil
	end
	return { Type = t, ID = base.ID, Num = num }
end

---@param spec UItemInfoSpec
---@param def FItemInfoSetting
---@param poolTable UDataTable?
---@param poolType int32?
---@return boolean
local function maximizeCraftedRandActions(spec, def, poolTable, poolType)
	if not poolTable or not poolTable:IsValid() then
		return false
	end
	---@param arr TArray<int32>?
	---@return int32[]
	local function readIntArray(arr)
		---@type int32[]
		local out = {}
		if arr then
			arr:ForEach(function(_, entryParam)
				out[#out + 1] = entryParam:get() --[[@as int32]]
			end)
		end
		return out
	end

	local ids = readIntArray(poolType == RAND_POOL_NORMAL and def.NormalRandActionPools or def.RandActionPools)
	local rangeVals = readIntArray(poolType == RAND_POOL_NORMAL and def.NormalRandRange or def.RandRange)
	if #ids == 0 then
		ids = readIntArray(poolType == RAND_POOL_NORMAL and def.RandActionPools or def.NormalRandActionPools)
		rangeVals = readIntArray(poolType == RAND_POOL_NORMAL and def.RandRange or def.NormalRandRange)
	end
	if #ids == 0 or #rangeVals < 2 or rangeVals[2] < rangeVals[1] or rangeVals[2] <= 0 then
		return false
	end
	local maxCount = rangeVals[2]

	-- Mirror RollRandActionPools (0x14125a6f3..0x14125a960) with ActingBuffId 105009 active:
	-- for each pool, uniformly pick min(RandRange[1], pool.Num) distinct entries (ignoring weights).
	local targetTotal = 0
	---@type { Type: EActionType, ID: int32, Num: float }[]
	local picked = {}
	for _, poolId in ipairs(ids) do
		local pool = poolTable:FindRow(tostring(poolId)) --[[@as FRandActionPoolSetting?]]
		if pool and pool.ActionWeights then
			---@type FActionSetting[]
			local candidates = {}
			pool.ActionWeights:ForEach(function(_, entryParam)
				local w = entryParam:get() --[[@as FActionWeight]]
				if w and w.Action then
					candidates[#candidates + 1] = {
						Type = w.Action.Type,
						ID = w.Action.ID,
						Num = w.Action.Num,
					}
				end
			end)
			local take = math.min(maxCount, #candidates)
			targetTotal = targetTotal + take
			-- Fisher-Yates partial shuffle for uniform draw without replacement.
			for i = 1, take do
				local j = math.random(i, #candidates)
				candidates[i], candidates[j] = candidates[j], candidates[i]
				local scaled = scaleMaxRandAction(candidates[i])
				if scaled then
					picked[#picked + 1] = scaled
				end
			end
		end
	end

	if targetTotal == 0 then
		return false
	end

	local specRand = spec.RandActions
	local existingCount = 0
	specRand:ForEach(function()
		existingCount = existingCount + 1
	end)
	if existingCount >= targetTotal then
		return false
	end

	specRand:Empty()
	for i = 1, #picked do
		specRand[i] = picked[i]
	end
	return true
end

---@type UJHExtraDifficultyManager?
local cachedExtraDifficultyMgr = nil
---@type UItemResManager?
local cachedItemResMgr = nil

---@return UJHExtraDifficultyManager?
local function getExtraDifficultyManager()
	if cachedExtraDifficultyMgr and cachedExtraDifficultyMgr:IsValid() then
		return cachedExtraDifficultyMgr
	end
	local mgr = FindFirstOf("JHExtraDifficultyManager") --[[@as UJHExtraDifficultyManager]]
	if mgr and mgr:IsValid() then
		cachedExtraDifficultyMgr = mgr
		return mgr
	end
	cachedExtraDifficultyMgr = nil
	return nil
end

---@return UItemResManager?
local function getItemResManager()
	if cachedItemResMgr and cachedItemResMgr:IsValid() then
		return cachedItemResMgr
	end
	local mgr = FindFirstOf("ItemResManager") --[[@as UItemResManager]]
	if mgr and mgr:IsValid() then
		cachedItemResMgr = mgr
		return mgr
	end
	cachedItemResMgr = nil
	return nil
end

---@return boolean
local function isBlessedCraftsmanshipActive()
	local mgr = getExtraDifficultyManager()
	if not mgr then
		return false
	end
	local ok, active = pcall(function()
		return mgr.CurrentExtraDifficultyBuffIds:Contains(BLESSED_CRAFTSMANSHIP_ID)
	end)
	return ok and active == true
end

---@param spec UItemInfoSpec
---@param log ToyBoxLog
---@param poolType int32?
---@return boolean
local function maximizeItemStats(spec, log, poolType)
	if not spec or not spec:IsValid() then
		return false
	end
	local itemResMgr = getItemResManager()
	if not itemResMgr then
		return false
	end
	local itemTable = itemResMgr.ItemDataTable
	if not itemTable or not itemTable:IsValid() then
		return false
	end
	local ok, updated = pcall(function()
		local def = itemTable:FindRow(tostring(spec.ItemDefId)) --[[@as FItemInfoSetting?]]
		if not def or not EQUIPMENT_SUBTYPES[def.ItemType] or def.bCantUse then
			return false
		end
		-- Mirror CreateItemInfoSpec (0x141236930..0x141236a35) with ActingBuffId 105009 active:
		-- for each Type 4/9 base action, use the exact max multiplier (0.1) instead of rand(0, 0.1).
		local baseUpdated = false
		---@type { Type: EActionType, ID: int32, Num: float }[]
		local maxActions = {}
		def.Actions:ForEach(function(_, entryParam)
			local base = entryParam:get() --[[@as FActionSetting]]
			if base and (base.Type == ACTION_TYPE_CATTR or base.Type == ACTION_TYPE_CBATTR) then
				local val = base.Num * MAX_BASE_BONUS_SCALE
				if not FLOAT_ATTR_IDS[base.ID] then
					val = math.floor(val + 0.5)
				end
				if val ~= 0 then
					maxActions[#maxActions + 1] = {
						Type = base.Type,
						ID = base.ID,
						Num = val,
					}
				end
			end
		end)
		if #maxActions > 0 then
			local specActions = spec.Actions
			local existingCount = 0
			specActions:ForEach(function()
				existingCount = existingCount + 1
			end)
			local skipRewrite = false
			if existingCount == #maxActions then
				local idx = 0
				local changed = false
				local allMatched = true
				specActions:ForEach(function(_, entryParam)
					idx = idx + 1
					local target = maxActions[idx]
					local cur = entryParam:get() --[[@as FActionSetting]]
					if cur and cur.Type == target.Type and cur.ID == target.ID then
						if cur.Num < target.Num then
							cur.Num = target.Num
							changed = true
						end
					else
						allMatched = false
					end
				end)
				if allMatched then
					baseUpdated = changed
					skipRewrite = true
				end
			end
			if not skipRewrite then
				-- Some base actions may have rolled 0 (omitted by 0x1412369f3), so write the full set.
				specActions:Empty()
				for i = 1, #maxActions do
					specActions[i] = maxActions[i]
				end
				baseUpdated = true
			end
		end

		local randUpdated = maximizeCraftedRandActions(spec, def, itemResMgr.RandActionPoolDataTable, poolType)
		return baseUpdated or randUpdated
	end)
	if not ok then
		log("Warning: failed to maximize crafted item stats:", updated)
		return false
	end
	return updated == true
end

---@param log ToyBoxLog
function M.enable(log)
	---@type int32?
	local pendingItemDefId = nil
	---@type int32?
	local pendingPoolType = nil
	---@type integer?
	local prevTopAddr = nil

	-- Positive effect of Blessed Craftsmanship (ExtraDifficultyBuff ID 5, ActingBuffId 105009)
	-- without applying the enemy rebound-injury buff (GE_Event_PostBeAttack_ReboundInjury).
	-- Covers crafted equipment (via HandleFusionSussAchievement) and ProcessEvent AddItem calls
	-- (e.g. addranditem / quests / cheats), matching CreateItemInfoSpec (0x1412369be, 0x141236ac4)
	-- and RollRandActionPools (0x14125a6f3).
	-- Note: JHNeouiReddotCenter:HandleItemAdd is bound as a native C++ delegate (never fires via
	-- ProcessEvent), and Fusion calls UItemManager::AddItem directly in C++ (0x141227fd5), which
	-- is why both hooks are needed.
	safeRegisterHook(
		"/Script/JH.AchievementManager:HandleFusionSussAchievement",
		---@param specParam RemoteUnrealParam<UItemInfoSpec>
		function(_, specParam)
			if not specParam or isBlessedCraftsmanshipActive() then
				return
			end
			pcall(function()
				local spec = specParam:get()
				if spec and spec:IsValid() and maximizeItemStats(spec, log, nil) then
					log("maxCraftRolls: maximized stats on crafted item", spec.ItemDefId)
				end
			end)
		end,
		nil,
		log
	)

	-- UItemManager::AddItem inserts every new UItemInfoSpec at BackpackItems[1] (0x141217acc),
	-- so comparing just the head pointer avoids snapshotting the entire backpack.
	safeRegisterHook(
		"/Script/JH.ItemManager:AddItem",
		---@param selfParam RemoteUnrealParam<UItemManager>
		---@param itemDefIdParam RemoteUnrealParam<int32>
		---@param poolTypeParam RemoteUnrealParam<int32>
		function(selfParam, itemDefIdParam, _, poolTypeParam)
			pendingItemDefId = nil
			pendingPoolType = nil
			prevTopAddr = nil
			if isBlessedCraftsmanshipActive() then
				return
			end
			pcall(function()
				if itemDefIdParam then
					pendingItemDefId = itemDefIdParam:get()
				end
				if poolTypeParam then
					pendingPoolType = poolTypeParam:get()
				end
				local itemMgr = selfParam and selfParam:get()
				if itemMgr and itemMgr:IsValid() and #itemMgr.BackpackItems > 0 then
					local top = itemMgr.BackpackItems[1]
					if top and top:IsValid() then
						prevTopAddr = top:GetAddress()
					end
				end
			end)
		end,
		---@param selfParam RemoteUnrealParam<UItemManager>
		function(selfParam)
			local itemDefId = pendingItemDefId
			local poolType = pendingPoolType
			local oldAddr = prevTopAddr
			pendingItemDefId = nil
			pendingPoolType = nil
			prevTopAddr = nil
			if not itemDefId then
				return
			end
			pcall(function()
				local itemMgr = selfParam and selfParam:get()
				if not itemMgr or not itemMgr:IsValid() or #itemMgr.BackpackItems == 0 then
					return
				end
				local top = itemMgr.BackpackItems[1]
				if
					top
					and top:IsValid()
					and top:GetAddress() ~= oldAddr
					and top.ItemDefId == itemDefId
					and top.bIsNew
					and not top.bApplied
				then
					if maximizeItemStats(top, log, poolType) then
						log("maxCraftRolls: maximized stats on added item", itemDefId)
					end
				end
			end)
		end,
		log
	)

	log("Initialized max craft rolls tweak.")
end

return M
