local ObjectCache = require("object_cache")
local Utils = require("utils")

local M = {}

local PLAYER_NPC_ID = Utils.PLAYER_NPC_ID
local safeRegisterHook = Utils.safeRegisterHook
local getTeamInfoById = Utils.getTeamInfoById

---@param log ToyBoxLog
---@param shareRatio number
function M.enable(log, shareRatio)
	---@type integer?
	local pendingBeforeMP = nil

	-- UCompareSystem::OnCompareWin (v1.24.32: 0x140fe7690) calls AddSkillExp(0, baseExp, true) for the
	-- protagonist only. Capture the delta around it and award shareRatio to other party members
	-- (default 0.3 matches the benched share in normal battles at v1.24.32: 0x1441b8514).
	safeRegisterHook("/Script/JH.CompareSystem:OnCompareWin", function()
		pendingBeforeMP = nil
		local playerInfo = getTeamInfoById(PLAYER_NPC_ID)
		if not playerInfo then
			return
		end
		local ok, mp = pcall(function()
			return playerInfo.SkillExp
		end)
		if ok and type(mp) == "number" then
			pendingBeforeMP = mp
		end
	end, function()
		local beforeMP = pendingBeforeMP
		pendingBeforeMP = nil
		if beforeMP == nil then
			return
		end

		local playerInfo = getTeamInfoById(PLAYER_NPC_ID)
		if not playerInfo then
			return
		end
		local okAfter, afterMP = pcall(function()
			return playerInfo.SkillExp
		end)
		if not okAfter or type(afterMP) ~= "number" then
			return
		end

		local gained = afterMP - beforeMP
		if gained <= 0 then
			return
		end

		local share = math.floor(gained * shareRatio)
		if share <= 0 then
			return
		end

		local teamMgr = ObjectCache.get("TeamManager") --[[@as UTeamManager?]]
		local skillFuncLib = ObjectCache.getStatic("/Script/JH.Default__SkillFuncLib") --[[@as USkillFuncLib?]]
		if not teamMgr or not skillFuncLib then
			log("Warning: TeamManager or SkillFuncLib unavailable during spar MP share.")
			return
		end

		---@type integer[]
		local memberIds = {}
		local okList, listErr = pcall(function()
			teamMgr.TeamInfos:ForEach(function(_, entryParam)
				local info = entryParam:get() --[[@as UTeamInfo?]]
				if info and info:IsValid() and info.NPCId ~= PLAYER_NPC_ID then
					memberIds[#memberIds + 1] = info.NPCId
				end
			end)
		end)
		if not okList then
			log("Warning: failed to read TeamInfos during spar MP share:", listErr)
			return
		end

		if #memberIds == 0 then
			return
		end

		local sharedCount = 0
		for i = 1, #memberIds do
			local npcId = memberIds[i]
			local okAdd, addErr = pcall(function()
				skillFuncLib:AddSkillExp(npcId, share)
			end)
			if okAdd then
				sharedCount = sharedCount + 1
			else
				log("Warning: AddSkillExp failed for NPCId", npcId, "-", addErr)
			end
		end

		log(
			string.format(
				"Spar share MP: +%d MP to %d party member(s) (%g%% of %d).",
				share,
				sharedCount,
				shareRatio * 100,
				gained
			)
		)
	end, log)

	log(string.format("Registered spar share MP hooks (ratio=%g).", shareRatio))
end

return M
