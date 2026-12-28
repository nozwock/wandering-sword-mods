# ToyBox

> AI-Generated.

A UE4SS mod with configurable tweaks and cheats.

## Configuration

Edit [`Scripts/config.lua`](Scripts/config.lua) to toggle each option:

- `zeroInheritanceCosts`: (default `false`) Sets all Inheritance Library costs to `0` so you can unlock anything.
- `multiLegacy`: (default `true`) Allows selecting multiple Legacies at once in the Inheritance Library.
- `selectAllInherit`: (default `true`) Adds a **Select All** button next to **Reset** in the Inheritance Library to select/max out all unlocked options in the current tab (in UI order).
- `noStaminaCost`: (default `true`) Prevents Stamina from being consumed by gathering, fishing, consulting, sparring, or quest/event actions.
- `sparLootAll`: (default `true`) Winning a spar with an NPC gives all items from their inventory instead of 1–3 random items.

## Notes

- **Select All** is hidden on the Legacies tab unless `multiLegacy` is `true`.
