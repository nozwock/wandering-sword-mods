local M = require("model")

return {
	-- Multipliers (minimum 1.0)
	GatherFactor = 3.0,
	FishingFactor = 5.0,

	GatherTypes = {
		[M.EGatherType.Mineral] = true,
		[M.EGatherType.Wood] = true,
		[M.EGatherType.Grass] = true,
	},
}
