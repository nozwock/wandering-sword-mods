---@type ToyBoxConfig
return {
	-- When true, all New Game / NG+ inheritance options cost 0 points while the
	-- inheritance screen is active, so you can select anything regardless of cost.
	zeroInheritanceCosts = false,

	-- When true, allows selecting multiple Legacies simultaneously on the Inheritance Library page.
	multiLegacy = true,

	-- When true, adds a "Select All" button next to Revert on the Inheritance Library page
	-- to select/max out all unlocked options in the current tab (in UI order).
	selectAllInherit = true,

	-- When true, prevents Stamina from being consumed by gathering, fishing, consulting, sparring,
	-- or quest/event actions.
	noStaminaCost = true,

	-- When true, winning a spar with an NPC transfers all items from their inventory instead of
	-- only 1-3 random items.
	sparLootAll = true,

	-- When true, forged, tailored, and newly granted equipment gets maximum stat rolls and the
	-- maximum number of extra effects (similar to the positive effect of Blessed Craftsmanship
	-- quirk).
	maxCraftRolls = true,

	-- When true, defeated enemies are guaranteed to drop items (similar to the positive effect of
	-- Fated Spoils quirk).
	guaranteedDrops = true,

	-- When true, reduces Alchemy, Cooking, and Fusion costs to 1 coin and Disassemble to 0 coins
	-- (similar to the positive effect of Boundless Abundance quirk).
	-- Keeping at 1 due to a game bug that would overcomplicate the tweak to work around.
	noLifeSkillCosts = false,

	-- When true, removes material requirements from Alchemy, Cooking, and Fusion recipes.
	noCraftMaterials = false,

	-- When true, consulting costs 0 Martial Points (similar to the positive effect of Effortless
	-- Mastery quirk).
	noConsultCost = false,

	-- Controls how battle Auto mode is handled before a battle starts:
	-- "none"          - Keep vanilla behavior (persist Auto/Manual across battles).
	-- "manualOnStory" - Reset to Manual before story battles that prompt for Turn-based vs Real-time.
	-- "manualOnAll"   - Reset to Manual before every battle.
	battleAutoMode = "manualOnStory",

	-- When true, removes the 10-character limit when renaming manual saves.
	-- Long names are ellipsized in the save list with a tooltip showing the full name on hover.
	noSaveNameLimit = true,

	-- When true, adds a Difficulty dropdown to the top of Settings -> Others when a save is loaded.
	difficultySwitcher = true,

	-- When true, skips the confirmation prompt when using pills on a character.
	skipPillWarning = true,

	-- Item IDs that keep the confirmation prompt even when skipPillWarning is true.
	skipPillWarningExcludeIds = {
		259, -- Shen Pearl
		307, -- Shen Pearl (Saber)
		308, -- Shen Pearl (Hidden Weapon)
		309, -- Shen Pearl (Sword)
		310, -- Shen Pearl (Fist Weapon)
		311, -- Shen Pearl (Polearm)
		312, -- Shen Pearl (Eastern Sea)
		313, -- Shen Pearl (Transcendent)
	},

	-- When true, keeps the Memories (dialog history) button visible during every dialogue line, not
	-- only when choices are shown. Also hides upcoming lines you haven't reached yet (the game adds
	-- a whole dialogue section to Memories at once). Does not apply to the gamepad shortcut.
	alwaysShowDialogHistory = true,

	-- When true, adds an "Upgrade All" button in the Martial Art pane to max out learned skills in
	-- order until you run out of Martial Points.
	upgradeAllSkills = true,

	-- Fraction of the protagonist's Martial Points earned from winning a spar that is also granted
	-- to other party members (0.3 = 30%, matching the benched share in normal battles).
	-- Set to 0 or less to disable.
	sparShareMP = 0.3,

	-- Meridian Points required per stack when using "Refine Pills" in the Meridian Map pane to
	-- convert Meridian Points into equivalent transferable pills (values > 0 snap to the nearest
	-- available pill denomination).
	-- Set to 0 or less to disable.
	meridianRefineCost = 50,

	-- When true, party members in Auto mode pick the first usable equipped cultivation skill in
	-- slot order instead of vanilla's priority order.
	aiFirstCultivation = false,

	-- When true (and aiFirstCultivation is true), still keep vanilla healing/mana-recovery picks
	-- when HP is below 50% or MP is below 30%. Set to false to always follow slot order.
	aiFirstCultivationAllowRecovery = true,
}
