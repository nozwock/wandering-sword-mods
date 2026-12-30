local Config = require("config")

-- DataTable asset paths
local Tables = {
	Gathers = "/Game/JH/Tables/Gathers.Gathers",
	Fishing = "/Game/JH/Tables/Fishing.Fishing",
	Items = "/Game/JH/Tables/Items.Items",
}

---@param message string
local function log(message)
	print("[HarvestMastery] " .. tostring(message) .. "\n")
end

---@param value number
local function clampMultiplier(value)
	return math.max(1.0, tonumber(value) or 1.0)
end

local function normalizeConfig()
	Config.Gather = Config.Gather or {}
	Config.Gather.Multiplier = clampMultiplier(Config.Gather.Multiplier)
	Config.Gather.Types = Config.Gather.Types or {}

	Config.Fishing = Config.Fishing or {}
	Config.Fishing.ExpMultiplier = clampMultiplier(Config.Fishing.ExpMultiplier)
	Config.Fishing.YieldMultipliers = Config.Fishing.YieldMultipliers or {}

	for quality, multiplier in pairs(Config.Fishing.YieldMultipliers) do
		Config.Fishing.YieldMultipliers[quality] = clampMultiplier(multiplier)
	end
end

normalizeConfig()

local function modifyGatherTable(dataTable)
	if not dataTable:IsValid() then
		return false
	end

	local modifiedCount = 0

	dataTable:ForEachRow(function(rowName, row)
		if not Config.Gather.Types[row.GatherType] then
			return
		end

		for i = 1, #row.Actions do
			local action = row.Actions[i].Action
			if action then
				action.Num = action.Num * Config.Gather.Multiplier
				modifiedCount = modifiedCount + 1
			end
		end
	end)

	log("Gathers: modified " .. modifiedCount .. " rows.")
	return true
end

local function modifyFishingTable(dataTable)
	if not dataTable:IsValid() then
		return false
	end

	local modifiedCount = 0

	dataTable:ForEachRow(function(rowName, row)
		row.Exp = row.Exp * Config.Fishing.ExpMultiplier
		modifiedCount = modifiedCount + 1
	end)

	log("Fishing: modified " .. modifiedCount .. " rows.")
	return true
end

local function registerFishingHooks(itemsTable)
	local pendingFishYield = false

	RegisterHook("/Script/JH.JHNeoUIOpenFishingAction:HandleUIConfirm", function(self, PoolId, AdditionalParam)
		pendingFishYield = true
	end)

	RegisterHook("/Script/JH.JHNeoUIOpenFishingAction:HandleUIClose", function(self, PoolId, AdditionalParam)
		pendingFishYield = false
	end)

	-- Fishing yield isn't in the Fishing DataTable; it's hardcoded (1.0 or 2.0) in the fishing spot Blueprints
	-- (BP_InteractStaticMesh_DiaoYu, _CloseByQuest, _WithSecretItem):
	--
	-- /Script/JH.JHNeoUIOpenFishingAction:HandleUIConfirm
	--   -> broadcasts OnFishingConfirm(ItemId)
	--   -> BP_InteractStaticMesh_DiaoYu*:OnFishingConfirm_<GUID> -> Event_Play (Ubergraph)
	--      -> 装备武器的钓鱼概率() -> float double-yield chance (omitted in _CloseByQuest)
	--      -> /Script/JH.QuestFuncLib:ApplyAction({ Type = 1, Id = ItemId, Num = 1.0 | 2.0 }, ..., true)
	--      -> /Script/JH.QuestFuncLib:ApplyAction({ Type = 4, Id = 62, Num = Exp }, ..., true)
	--
	-- (FActionSetting Setting, FActionStateSetting InStateObject, bool bShowMsg) -> bool
	RegisterHook("/Script/JH.QuestFuncLib:ApplyAction", function(self, Setting, InStateObject, bShowMsg)
		if not pendingFishYield then
			return
		end

		local s = Setting:get()
		if s.Type == 1 then
			local oldNum = s.Num
			local row = itemsTable:IsValid() and itemsTable:FindRow(tostring(s.Id)) or nil
			local quality = row and tonumber(row.Quality) or nil
			local multiplier = (quality and Config.Fishing.YieldMultipliers[quality]) or 1.0
			s.Num = oldNum * multiplier
			-- log(string.format("Item %d (quality %s): %.0f -> %.0f", s.Id, tostring(quality), oldNum, s.Num))
			pendingFishYield = false
		end
	end)

	log("Registered fish yield multiplier hooks.")
end

local function getDataTable(path)
	local ok, asset = pcall(function()
		return LoadAsset(path)
	end)

	if ok and asset and asset:IsValid() then
		return asset
	end

	return nil
end

local function applyChanges()
	local gathers = getDataTable(Tables.Gathers)
	local fishing = getDataTable(Tables.Fishing)
	local items = getDataTable(Tables.Items)

	if not gathers or not fishing or not items then
		log("DataTables not available yet.")
		return false
	end

	log("Found DataTables.")

	-- TODO: Persist the original values in a serialized file temporarily to make the script idempotent across
	-- hot-reloads.
	local ok, err = pcall(function()
		modifyGatherTable(gathers)
		modifyFishingTable(fishing)
		registerFishingHooks(items)
	end)

	if not ok then
		log("Modification error: " .. tostring(err))
		return false
	end

	log("DataTable modifications completed.")
	return true
end

local function start()
	log("Initializing...")

	-- NOTE: LoadAsset must execute on the game thread.
	ExecuteInGameThread(function()
		if not applyChanges() then
			log("Could not apply changes. Check asset paths.")
		end
	end)
end

start()
