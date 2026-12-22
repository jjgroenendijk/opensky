---
type: Subsystem
title: Condition functions on world state
description: How OpenSky fills the condition functions that read fights, references, packages, crime, relationships, equipment, motion, spells, and locations.
tags: [engine, conditions, runtime]
---

# Condition functions on world state

What each function answers is on [the Skyrim
page](../../skyrim/scripting/condition-functions-world.md). This page continues [condition
functions](condition-functions.md). A function whose snapshot is missing fails with a reason; it
never guesses.

## Combat actions

The combat loop fills the combat functions for NPCs, and the melee state for the player.

- The player's bow shot gives 9 while nocking and drawing, 10 at full draw, and 12 on the release
  frame. A shield or weapon bash gives 6 for its whole length. After the contact frame, the swing's
  combo window gives 4 (next attack) ([melee combat](../combat/melee.md#combos)).
- The player's draw follows its own clips. An NPC draws when it starts to fight or search, and
  sheathes when that ends. Each takes 0.5 seconds, in which the NPC is drawing or sheathing
  ([unverified values](../unverified-values.md)). A draw also waits while the NPC's graph reports
  `IsEquipping`, its own output while the equip clip plays, for at most 2 more seconds. The NPC
  starts no attack or cast before the draw ends, nor while its graph reports `IsAttackReady` false
  ([when an attack may start](../../skyrim/animation/actor-graphs.md#when-an-attack-may-start)).
  OpenSky holds the draw on `IsEquipping` because the node that writes `IsAttackReady` does not run
  during the draw. The weapon counts as out while drawn or sheathing, as for the player. The script
  read `IsWeaponDrawn` gives the same answer, and `openskycli game state actors` shows the state as
  `weapon`.

## Reference state

- `GetIsObjectType` (432) takes xEdit's `wbFormTypeEnum` (0 `ACTI`, 3 `CONT`, 4 `DOOR`,
  13 `NPC_`, 22 `FURN`, and more) and tests the record type of the base form. A base type
  that the record index does not hold, such as `STAT`, fails as unavailable.
- The record index does not hold the light carry flag, so a `LIGH` base fails
  as unavailable for `IsCarryable`.

## Packages

- `GetCurrentAIProcedure` (143): every other procedure answers -1, OpenSky's choice.

## Used items

`GetIsUsedItemType` (247) answers for the food an actor eats while OpenSky picks its idle
([sandbox](../ai/sandbox.md#eating)). `UsedItemResolution` maps the food's record type to the kind.
For an actor that uses no item it answers 0.

## Script-set actor state

These read what a native or the dialogue stored in the actor's
[script state](papyrus-script-state.md).

## Relationships

Combat answers `ShouldAttackKill` only while it weighs a kill move ([paired
animations](../../skyrim/animation/paired-animations.md#kill-moves)); anywhere else it fails as
unavailable.

## Motion

For an AI actor the move is the direction its movement asks
for, or else its root motion; for the player it is the stick or key input.

## Spells

- OpenSky checks the caster's health
  each frame of a dual cast: any drop sets the cast's answer to 0, and the cast itself goes on.
- `EffectWasDualCast` is answered at apply time and in the per-second check of the effect's entry
  conditions.
- Outside a brew, the alchemy functions fail as unavailable.

## Recorded events

The engine records these on the form
when they happen, in the [script state](papyrus-script-state.md), and the function
reads them back. The ragdoll step records the killer when an actor dies.

## Dialogue lines

The coordinator
sets the line when the speaker greets the player or answers a topic, and clears it when the
response ends. An actor that is not the speaker reads 0.

## Interface and player

xEdit does not list the
codes for single menu types, so any other `MenuMode` parameter fails as unresolved.
