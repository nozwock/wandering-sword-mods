local MOD_NAME = "ToyBox"

-- TODO: Consider adding a mod menu UI via https://github.com/mattdavida/ue4ss-ModMenu

---@param ... any
local function log(...)
	local parts = table.pack(...)
	for i = 1, parts.n do
		parts[i] = tostring(parts[i])
	end
	print(string.format("[%s] %s\n", MOD_NAME, table.concat(parts, " ")))
end

local function getScriptDir()
	local source = debug.getinfo(1, "S").source
	if source:sub(1, 1) == "@" then
		source = source:sub(2)
	end
	return source:match("^(.*[/\\])") or "./"
end

local inspect = require("inspect")
local tinytoml = require("tinytoml")
local configPath = getScriptDir() .. "../config.toml"
log("Initializing...")

local ok, parsed = pcall(tinytoml.parse, configPath)
if not ok then
	log(string.format("Failed to load %s: %s", configPath, tostring(parsed)))
end
---@type ToyBoxConfig
local Config = ok and parsed or {}
log("Config:", inspect(Config))

if ModRef then
	ModRef:SetSharedVariable("ToyBox_Enabled", true)
	---@diagnostic disable-next-line: duplicate-set-field
	ModRef.OnUnload = function()
		ModRef:SetSharedVariable("ToyBox_Enabled", false)
	end
end

if Config.zeroInheritanceCosts then
	require("tweaks.no_inherit_costs").enable(log)
end

if Config.multiLegacy then
	require("tweaks.multi_legacy").enable(log)
end

if Config.selectAllInherit then
	require("tweaks.select_all_inherit").enable(log, Config)
end

if Config.noStaminaCost then
	require("tweaks.no_stamina_cost").enable(log)
end

if Config.sparLootAll then
	require("tweaks.spar_loot_all").enable(log)
end

if Config.maxCraftRolls then
	require("tweaks.max_craft_rolls").enable(log)
end

if Config.guaranteedDrops then
	require("tweaks.guaranteed_drops").enable(log)
end

if Config.noLifeSkillCosts then
	require("tweaks.no_life_skill_costs").enable(log)
end

if Config.noCraftMaterials then
	require("tweaks.no_craft_materials").enable(log)
end

if Config.noConsultCost then
	require("tweaks.no_consult_cost").enable(log)
end

if Config.battleAutoMode and Config.battleAutoMode ~= "none" then
	require("tweaks.battle_auto_mode").enable(log, Config.battleAutoMode)
end

if Config.noSaveNameLimit then
	require("tweaks.save_name_length").enable(log)
end

if Config.difficultySwitcher then
	require("tweaks.difficulty_switcher").enable(log)
end

if Config.skipPillWarning then
	require("tweaks.skip_pill_warning").enable(log, Config.skipPillWarningExcludeIds)
end

if Config.alwaysShowDialogHistory then
	require("tweaks.show_dialog_history").enable(log)
end

if Config.upgradeAllSkills then
	require("tweaks.upgrade_all_skills").enable(log)
end

if type(Config.sparShareMP) == "number" and Config.sparShareMP > 0 then
	require("tweaks.spar_share_mp").enable(log, Config.sparShareMP)
end

if type(Config.meridianRefineCost) == "number" and Config.meridianRefineCost > 0 then
	require("tweaks.meridian_refine").enable(log, math.floor(Config.meridianRefineCost))
end

if Config.aiFirstCultivation then
	require("tweaks.ai_first_cultivation").enable(log, Config.aiFirstCultivationAllowRecovery)
end

if Config.clearNotifications then
	require("tweaks.clear_notifications").enable(log)
end

if Config.stackNotifications then
	require("tweaks.stack_notifications").enable(log)
end

if Config.fastNotifications then
	require("tweaks.fast_notifications").enable(log)
end
