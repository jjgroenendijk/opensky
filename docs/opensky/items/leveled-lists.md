---
type: Subsystem
title: Leveled lists
description: How OpenSky feeds a leveled roll - one roll per placed reference, frozen picks, and script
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
- When a cell joins the live world, each actor and container whose records name a
  leveled list freezes its roll (`LeveledRollState`): the player level of that moment and what
  each of its lists gave (`KeptLeveledPicks`). That covers the hops of the template chain, the
  outfits, the carried items, the spells, and every nested list. A kept pick answers before a new
  roll, until a cell reset clears it; the next attach then freezes a new roll and rebuilds the
  cell. A No Respawn reference never resets, so it keeps its roll. An actor that a script places in
  a loaded cell freezes its roll when that cell rebuilds.
- A roll during play keeps nothing: a script that adds a leveled item, a new outfit, or a death
  item draws anew.
- A save keeps the frozen levels in the `LVRL` chunk and the picks in the `LVPK` chunk
  ([OpenSky save](../formats/save.md)). So a record that a later plugin changes does not change
  what a reference already rolled.
- Memos of derived baselines key on the base and the roll, so a new level or placement
  derives again.

## The base of a leveled actor

- `GetLeveledActorBase` gives a leveled actor a form key of its own (`TemporaryActorBase`) at the
  first call. The key stays until the actor rolls again, and a save keeps it in the `TABS` chunk.
- The key holds no copied record. `ActorBase.GetSex`, `GetRace`, and `GetName` on it read the
  template chain of the placed record with the actor's roll, so each field follows its template
  flag. `IsUnique` is false, and `GetGiftFilter` reads the placed record.
- `SetEssential`, `SetProtected`, and `SetInvulnerable` on it change only that actor.
- `PlaceAtMe` and `PlaceActorAtMe` with it spawn the placed record, so the new actor rolls for
  itself. It gets a key of its own at once, with a copy of the script flags of the old one. The
  `PlacedTemporaryBase` component keeps the old key: `GetBaseObject` answers it, and
  `GetDeadCount` on it counts the deaths of these actors.
- After a reset the old key names no actor, and a native called on it logs a failure.

## Reading a roll

`openskycli game state player` gives `level`. `state actors` gives each actor's `leveled`
hops: the list, the chosen entry, the player level it rolls at, whether that level is frozen,
the encounter level, and the difficulty.

## Script changes

`LeveledScriptEdits` holds both for the one shared roller, so every resolver sees them. The Papyrus
bridge fills it after each `AddForm`, `Revert`, and global write, and after a load. Each change
raises a revision that `LeveledRoll` carries, so memos derive again. A reference with a frozen
roll keeps its picks, and a list changes for it after the next reset. See [Papyrus script
state](../scripting/papyrus-script-state.md).
