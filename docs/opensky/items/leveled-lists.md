---
type: Subsystem
title: Leveled lists
description: How OpenSky feeds a leveled roll - one roll per placed reference, frozen levels, and script
  edits.
tags: [engine, actors, inventory, leveling]
---

# Leveled lists

The game's rules are on [the Skyrim page](../../skyrim/items/leveled-lists.md). This page gives how
the engine feeds a roll.

The page raises the draw itself,
not its size. For the even vanilla weighting both give the same result; the size keeps a
fractional weighting defined.

An `LVLN` with no entry low enough gives its lowest entries. No source says what the game
does then; dropping the actor would leave the reference empty.

## One roll per placed reference

OpenSky gives each placed actor and container its own
`LeveledRoll`: a seed from its reference key, the player level, the encounter level,
and the difficulty.

- `ActorTemplateResolver`, `ActorVisualResolver`, `InventoryBaselineResolver`, the spell,
  perk, faction, and package baselines, and the identity records all read an actor by its
  base. A caller that holds a placed reference passes its roll (`rolling(_:)`), so the
  template walk, the drawn outfit, the inventory, the spells, the name, and the voice agree.
  A call with no reference rolls for the base, seeded by the base.
- A cell build records each actor's zone and difficulty by its reference key, and each
  cell's zone for its containers, before anything rolls.
- When a cell first joins the live world, each actor and container whose records name a
  leveled list freezes the player level of that moment (`LeveledRollState`). Its rolls use
  that level until a cell reset clears it; the next attach then freezes the new level and
  rebuilds the cell. A No Respawn reference never resets, so it keeps its roll.
- A save keeps the frozen levels in the `LVRL` chunk
  ([OpenSky save](../formats/save.md)).
- Memos of derived baselines key on the base and the roll, so a new level or placement
  derives again.

`openskycli game state player` gives `level`. `state actors` gives each actor's `leveled`
hops: the list, the chosen entry, the player level it rolls at, whether that level is frozen,
the encounter level, and the difficulty.

## Script changes

`LeveledScriptEdits` holds both for the one shared roller, so every resolver sees them. The Papyrus
bridge fills it after each `AddForm`, `Revert`, and global write, and after a load. Each change
raises a revision that `LeveledRoll` carries, so memos derive again. See [Papyrus script
state](../scripting/papyrus-script-state.md).
