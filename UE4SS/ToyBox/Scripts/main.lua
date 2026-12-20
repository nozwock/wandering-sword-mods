local MOD_NAME = "ToyBox"

local function log(...)
	local parts = table.pack(...)
	for i = 1, parts.n do
		parts[i] = tostring(parts[i])
	end
	print(string.format("[%s] %s\n", MOD_NAME, table.concat(parts, " ")))
end

local Config = require("config")
log("Initializing...")

if Config.zeroInheritanceCosts then
	require("tweaks.no_inherit_costs").enable(log)
end

if Config.multiLegacy then
	require("tweaks.multi_legacy").enable(log)
end

if Config.selectAllInherit then
	require("tweaks.select_all_inherit").enable(log, Config)
end
