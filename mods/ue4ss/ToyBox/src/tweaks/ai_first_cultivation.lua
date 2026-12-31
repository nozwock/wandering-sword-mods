local ObjectCache = require("object_cache")
local safeRegisterHook = require("utils").safeRegisterHook

local M = {}

local SELECT_ABILITY_FN = "/Script/JH.JHAIController:SelectAbility"

-- Cultivation skills share the 6th cooldown slot (JH.Ability.Cooldown.TheSixth / CDType == 6).
local CULTIVATION_CD_TYPE = 6

-- ENeiGongType enum values (ue4ss/CXXHeaderDump/JH_enums.hpp).
local NEI_GONG_RECOVERY_BLOOD = 1
local NEI_GONG_RECOVERY_BLUE = 2

-- Match vanilla AJHAIController::SelectAbility thresholds (v1.24.32: 0x140fa5710).
local LOW_HP_RATIO = 0.5
local LOW_MP_RATIO = 0.3

---@class ToyBoxSkillMeta
---@field cdType integer
---@field hasRecoveryBlood boolean
---@field hasRecoveryBlue boolean

---@param log ToyBoxLog
---@param allowRecovery boolean?
function M.enable(log, allowRecovery)
	local keepLowVitalRecovery = allowRecovery ~= false
	---@type table<integer, ToyBoxSkillMeta | false>
	local skillMetaCache = {}
	---@type UDataTable?
	local cachedSkillTable = nil

	---@return UDataTable?
	local function getSkillTable()
		if cachedSkillTable and cachedSkillTable:IsValid() then
			return cachedSkillTable
		end
		local resMgr = ObjectCache.get("SkillResManager") --[[@as USkillResManager?]]
		if not resMgr then
			return nil
		end
		local ok, dt = pcall(function()
			return resMgr.SkillSettingTable
		end)
		if ok and dt and dt:IsValid() then
			-- Clear cache if the underlying DataTable object changed.
			if cachedSkillTable ~= dt then
				skillMetaCache = {}
				cachedSkillTable = dt
			end
			return dt
		end
		return nil
	end

	---@param skillId integer
	---@return ToyBoxSkillMeta?
	local function getSkillMeta(skillId)
		local cached = skillMetaCache[skillId]
		if cached ~= nil then
			return cached ~= false and cached or nil
		end
		local dt = getSkillTable()
		if not dt then
			return nil
		end
		local ok, row = pcall(function()
			return dt:FindRow(tostring(skillId)) --[[@as FSkillSetting?]]
		end)
		if not ok or not row then
			skillMetaCache[skillId] = false
			return nil
		end
		local meta = {
			cdType = tonumber(row.CDType) or 0,
			hasRecoveryBlood = false,
			hasRecoveryBlue = false,
		}
		pcall(function()
			row.NeiGongType:ForEach(function(_, entryParam)
				local t = tonumber(entryParam:get())
				if t == NEI_GONG_RECOVERY_BLOOD then
					meta.hasRecoveryBlood = true
				elseif t == NEI_GONG_RECOVERY_BLUE then
					meta.hasRecoveryBlue = true
				end
			end)
		end)
		skillMetaCache[skillId] = meta
		return meta
	end

	---@param npcId integer
	---@return boolean
	local function isPlayerPartyMember(npcId)
		local teamMgr = ObjectCache.get("TeamManager") --[[@as UTeamManager?]]
		if not teamMgr then
			return false
		end
		local inParty = false
		pcall(function()
			teamMgr.FightTeamInfos:ForEach(function(_, entryParam)
				local info = entryParam:get() --[[@as UTeamInfo?]]
				if info and info:IsValid() and info.NPCId == npcId then
					inParty = true
					return true
				end
			end)
		end)
		if inParty then
			return true
		end
		pcall(function()
			teamMgr.RingFightTeamInfos:ForEach(function(_, entryParam)
				local info = entryParam:get() --[[@as UTeamInfo?]]
				if info and info:IsValid() and info.NPCId == npcId then
					inParty = true
					return true
				end
			end)
		end)
		return inParty
	end

	---@param asc UJHAbilitySystemComponent
	---@param teamInfo UTeamInfo
	---@return number?, number?, number?, number?
	local function getVitalStats(asc, teamInfo)
		---@type UJHAttributeSet?
		local attrSet = nil
		pcall(function()
			asc.SpawnedAttributes:ForEach(function(_, entryParam)
				local set = entryParam:get() --[[@as UJHAttributeSet?]]
				if set and set:IsValid() and set.MaxHealth and set.MaxMana then
					attrSet = set
					return true
				end
			end)
		end)
		if not attrSet or not attrSet:IsValid() then
			local ok, fallback = pcall(function()
				return teamInfo.AttributeSet
			end)
			if ok and fallback and fallback:IsValid() then
				attrSet = fallback
			end
		end
		if not attrSet then
			return nil, nil, nil, nil
		end
		local ok, hp, maxHp, mp, maxMp = pcall(function()
			return attrSet.Health.CurrentValue,
				attrSet.MaxHealth.CurrentValue,
				attrSet.Mana.CurrentValue,
				attrSet.MaxMana.CurrentValue
		end)
		if not ok then
			return nil, nil, nil, nil
		end
		return hp, maxHp, mp, maxMp
	end

	---@param teamInfo UTeamInfo
	---@return integer[]
	local function getEquippedCultivationIdsByOrder(teamInfo)
		---@type { skillId: integer, order: integer }[]
		local list = {}
		pcall(function()
			teamInfo.SkillSpecs:ForEach(function(_, entryParam)
				local spec = entryParam:get() --[[@as FSkillSpec?]]
				if not spec or not spec.Checked then
					return
				end
				local skillId = tonumber(spec.ID)
				if not skillId then
					return
				end
				local meta = getSkillMeta(skillId)
				if not meta or meta.cdType ~= CULTIVATION_CD_TYPE then
					return
				end
				list[#list + 1] = {
					skillId = skillId,
					order = tonumber(spec.Order) or math.huge,
				}
			end)
		end)
		table.sort(list, function(a, b)
			return a.order < b.order
		end)
		---@type integer[]
		local ids = {}
		for i = 1, #list do
			ids[i] = list[i].skillId
		end
		return ids
	end

	---@param Context RemoteUnrealParam<AJHAIController>
	local function onSelectAbilityPost(Context)
		local controller = Context:get()
		if not controller or not controller:IsValid() then
			return
		end

		local pawn = controller.OwnerPawn
		if not pawn or not pawn:IsValid() then
			return
		end

		local teamInfo = pawn.TeamInfo
		if not teamInfo or not teamInfo:IsValid() then
			return
		end

		local npcId = tonumber(teamInfo.NPCId)
		if not npcId or not isPlayerPartyMember(npcId) then
			return
		end

		local selectedHandleVal = tonumber(controller.SelectedAbilityHandle.Handle)
		if not selectedHandleVal or selectedHandleVal == -1 then
			return
		end

		local asc = pawn.AbilitySystem
		if not asc or not asc:IsValid() then
			return
		end

		---@type integer?
		local chosenSkillId = nil
		---@type table<integer, integer>
		local handleBySkillId = {}
		local okScan = pcall(function()
			asc.ActivatableAbilities.Items:ForEach(function(_, entryParam)
				local spec = entryParam:get() --[[@as FGameplayAbilitySpec?]]
				if not spec then
					return
				end
				local ability = spec.Ability --[[@as UJHGameplayAbility?]]
				if not ability or not ability:IsValid() then
					return
				end
				local handleVal = tonumber(spec.Handle.Handle)
				local skillId = tonumber(ability.SkillId)
				if handleVal and skillId then
					handleBySkillId[skillId] = handleVal
					if handleVal == selectedHandleVal then
						chosenSkillId = skillId
					end
				end
			end)
		end)
		if not okScan or not chosenSkillId then
			return
		end

		local chosenMeta = getSkillMeta(chosenSkillId)
		if not chosenMeta or chosenMeta.cdType ~= CULTIVATION_CD_TYPE then
			return
		end

		-- Keep vanilla healing / mana-recovery picks when HP or MP is below vanilla thresholds.
		if keepLowVitalRecovery then
			local hp, maxHp, mp, maxMp = getVitalStats(asc, teamInfo)
			if hp and maxHp and maxHp > 0 and hp < maxHp * LOW_HP_RATIO and chosenMeta.hasRecoveryBlood then
				return
			end
			if mp and maxMp and maxMp > 0 and mp < maxMp * LOW_MP_RATIO and chosenMeta.hasRecoveryBlue then
				return
			end
		end

		local orderedSkillIds = getEquippedCultivationIdsByOrder(teamInfo)
		for i = 1, #orderedSkillIds do
			local skillId = orderedSkillIds[i]
			if skillId == chosenSkillId then
				return
			end
			local handleVal = handleBySkillId[skillId]
			if handleVal and handleVal ~= -1 then
				local handleArg = { Handle = handleVal }
				local okCanUse, canUse = pcall(function()
					return asc:CheckAbilityCanUse(handleArg)
				end)
				if okCanUse and canUse then
					local okSet, err = pcall(function()
						controller:SetSelectAbility(handleArg)
					end)
					if not okSet then
						log("Warning: failed to override cultivation selection:", tostring(err))
					end
					return
				end
			end
		end
	end

	safeRegisterHook(SELECT_ABILITY_FN, function() end, onSelectAbilityPost, log)
	log("Initialized AI first cultivation tweak.")
end

return M
