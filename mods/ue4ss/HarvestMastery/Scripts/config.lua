local M = require("model")

return {
	-- Multipliers (minimum 1.0)
	Gather = {
		Multiplier = 3.0,
		Types = {
			[M.EGatherType.Mineral] = true,
			[M.EGatherType.Wood] = true,
			[M.EGatherType.Grass] = true,
		},
	},
	Fishing = {
		ExpMultiplier = 5.0,
		YieldMultipliers = {
			[M.EItemQuality.White] = 16.0,
			[M.EItemQuality.Green] = 12.0,
			[M.EItemQuality.Blue] = 8.0,
			[M.EItemQuality.Gold] = 6.0,
			[M.EItemQuality.DarkGold] = 4.0,
			[M.EItemQuality.Red] = 2.0,
		},
	},
}
