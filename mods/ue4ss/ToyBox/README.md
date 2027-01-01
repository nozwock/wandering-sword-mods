# ToyBox

> AI-Generated.

A UE4SS mod with configurable tweaks and cheats.

## Configuration

Edit [`config.toml`](assets/config.toml) to toggle each option:

- `zeroInheritanceCosts`: (default `false`) Sets all Inheritance Library costs to `0` so you can unlock anything.
- `multiLegacy`: (default `true`) Allows selecting multiple Legacies at once in the Inheritance Library.
- `selectAllInherit`: (default `true`) Adds a **Select All** button next to **Reset** in the Inheritance Library to select/max out all unlocked options in the current tab (in UI order).
- `noStaminaCost`: (default `true`) Prevents Stamina from being consumed by gathering, fishing, consulting, sparring, or quest/event actions.
- `sparLootAll`: (default `true`) Winning a spar with an NPC gives all items from their inventory instead of 1–3 random items.
- `maxCraftRolls`: (default `true`) Newly crafted or granted equipment gets maximum stat rolls and extra effects (similar to Blessed Craftsmanship).
- `guaranteedDrops`: (default `true`) Defeated enemies are guaranteed to drop items (similar to Fated Spoils).
- `noLifeSkillCosts`: (default `false`) Reduces Alchemy, Cooking, and Fusion costs to `1` coin and Disassemble to `0` (similar to Boundless Abundance). Kept at `1` due to a game bug that would overcomplicate the tweak to work around.
- `noCraftMaterials`: (default `false`) Removes material requirements from Alchemy, Cooking, and Fusion recipes.
- `noConsultCost`: (default `false`) Consulting costs `0` Martial Points (similar to Effortless Mastery).
- `battleAutoMode`: (default `"manualOnStory"`) Controls how battle **Auto** mode is handled before a battle starts:
    - `"none"` - Keep vanilla behavior (persist Auto/Manual across battles).
    - `"manualOnStory"` - Reset to **Manual** before story battles that ask you to choose between Turn-based and Real-time mode.
    - `"manualOnAll"` - Reset to **Manual** before every battle.
- `noSaveNameLimit`: (default `true`) Removes the `10`-character limit when renaming manual saves. Long names are ellipsized in the save list and show the full name in a tooltip on hover.
- `difficultySwitcher`: (default `true`) Adds a **Difficulty** dropdown to the top of **Settings -> Others** when a save is loaded. (Use Editable Difficulty Quirks to change active quriks when switching difficulty to Extreme mid-save.)
- `skipPillWarning`: (default `true`) Skips the confirmation prompt when using pills on a character.
- `alwaysShowDialogHistory`: (default `true`) Keeps the **Memories** (dialog history) button visible during every dialogue line, not only when choices are shown. Also hides upcoming lines you haven't reached yet (the game adds a whole dialogue section to Memories at once). Does not apply to the gamepad shortcut.
- `upgradeAllSkills`: (default `true`) Adds an **Upgrade All** button in the Martial Art pane to max out learned skills in order until you run out of Martial Points.
- `sparShareMP`: (default `0.3`) Fraction of the protagonist's Martial Points earned from winning a spar that is also granted to other party members (`0.3` = `30%`, matching the benched share in normal battles).
- `meridianRefineCost`: (default `50`) Meridian Points required per stack when using **Refine Pills** in the Meridian Map pane to convert Meridian Points into transferable pills.
- `aiFirstCultivation`: (default `false`) Party members in Auto mode pick the first usable equipped cultivation skill in slot order instead of vanilla's priority order.
- `clearNotifications`: (default `true`) Clears item and message notifications when returning to the main menu or loading another save.
- `stackNotifications`: (default `true`) Merges duplicate queued left-side notifications (items, materials, coins, etc.) into a single stacked notification instead of one per unit, and drops zero-quantity ones.
- `fastNotifications`: (default `true`) Speeds up central notification banners (e.g. Mastery, Meridian Points) when many are queued so the backlog clears faster.
