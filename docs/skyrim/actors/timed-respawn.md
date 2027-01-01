---
type: Game Behaviour
title: Timed respawn of dead actors
description: Which dead actors outside the loaded area come back to life after a time, how the time is counted, and what they get back.
tags: [engine, actors, world-state, streaming]
---

# Timed respawn of dead actors

A dead actor can come back in two ways. The [cell reset](../world/cell-reset.md) brings it back when
the player enters its cell again. This page describes the other way: a persistent actor whose cell
is not loaded comes back by time, without the player. The two use the same two settings, but each
has its own stored time.

## Which actors

All of these must be true:

- The actor is persistent. Any other body leaves memory with its cell and comes back only through
  the cell reset.
- Its base has the Respawn flag (`ACBS` bit 0x08).
- It is not essential or protected, by its base or by a quest alias.
- The reference comes from a plugin, was not made while the game runs, and does not have the Deleted
  flag (`0x20`) in its `ACHR` header, as the winning plugin has it. That is the last plugin in the
  load order that holds the record. A script's `Delete` does not set that flag.
- Its cell is not loaded.
- No encounter zone has the "Never Resets" flag: not its own, its cell's, or its worldspace's.
- It does not Start Dead.

Unique actors and actors that hold a quest item are not left out. The player's distance and sight do
not count. A quest alias uses
[a wider rule](../quests/alias-search.md#an-actor-that-is-due-to-respawn).

## The time

The game stores the game hour at which the actor left the High [process
level](../ai/ai-process-levels.md) or its cell unloaded. The unload writes it for an actor at any
level. This is not the hour of its death. While
the actor is High, the stored hour is 0. The save keeps it.

Each update below High compares the whole game hours since then with a setting. The actor comes back
when more hours than this have passed:

| The actor's editor location | Setting | `Skyrim.esm` value |
| --- | --- | --- |
| Not cleared | `iHoursToRespawnCell` | 240 (10 days) |
| Cleared | `iHoursToRespawnCellCleared` | 720 (30 days) |

A stored hour of 0 on an unloaded actor brings it back at once. A stored hour later than now does
not.

In a sleep or a wait the test runs too, but the actor comes back when the rest ends. In fast travel
it comes back during the travel.

Example: the player kills a bandit chief at hour 100 and stays near the body until hour 102. He goes
away, and the location is not cleared. The count starts at 102, so the chief comes back after hour
342.

## When the cell counts as loaded

An actor that lies outdoors is in the persistent cell of its worldspace. So it does not come back
while the player is in that worldspace, and also not while the player is in an interior entered from
there, however long. Once the worldspace counts as not loaded, the actor is tested at its next
update at the Low level. The worldspace counts as not loaded:

- when the player enters another worldspace with another persistent cell. A child worldspace that
  uses the sky cell of its parent shares the parent's persistent cell, so that one stays loaded;
- when all loaded cells are thrown away: at a new game, at the load of a save, when memory runs
  short, or when the player is moved to an outdoor place whose cell is not loaded. After a move
  inside one worldspace, the world loads again in the same step, so most likely nobody comes back
  then.

There is no timer for this, and the size of the cell buffer alone does not unload the persistent
cell. After the load of a save made in an interior, the worldspace is not in memory. So an actor
outdoors can most likely come back by time while the player is still inside.

## What comes back

- The actor lives again at the place where its body lies. Its package then moves it.
- Its inventory and outfit are built again, so whatever the body held is replaced.
- Only the damage to Health is healed.
- Its effects end, lost limbs return, and crimes against it are removed.
- The death count of a Unique base goes down by 1.
- `OnReset` and `OnInit` do not run, and its scripts do not start again.
- The base picked from a leveled list stays the same.
