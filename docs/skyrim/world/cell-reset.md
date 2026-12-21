---
type: Game Behaviour
title: Cell reset
description: When a cell the player left returns to its plugin state, what resets, and what is kept.
tags: [engine, world-state, papyrus]
---

# Cell reset

A cell the player left long enough ago returns to its plugin state when the player enters it
again. Source: the Creation Kit wiki page "Cell Reset"
(<https://ck.uesp.net/wiki/Cell_Reset>).

## When a cell resets

When a cell stops being resident, the game stores the game hour on the player, one entry per
cell. When the cell next joins the world for the first time, the entry is used up. The cell
resets when the time away is at least:

| Case | Setting | `Skyrim.esm` value |
| --- | --- | --- |
| The cell's location is not cleared | `iHoursToRespawnCell` | 240 (10 days) |
| The cell's location is cleared | `iHoursToRespawnCellCleared` | 720 (30 days) |

A location is cleared when a script called `SetCleared` on it (the `cleared` flag of
[script state](../scripting/papyrus-script-state.md)). The location is the cell's `XLCN`. The game
also clears a location when its bosses die ([cleared locations](../quests/cleared-locations.md)).

A cell does not reset when its encounter zone (`CELL XEZN`) has the ECZN "Never Resets" flag
(`DATA` flags bit 0x01). An exterior cell with no zone of its own uses the worldspace's
`WRLD XEZN`.

## What resets

For each reference in the cell, the game drops these runtime changes: death, actor values,
combat state, inventory, open state, lock, deletion, position, relocation, harvest, and
tempered copies. So a creature respawns with full health, a container refills, a door shuts
and locks again, a taken item is back, and a harvested plant grows back
([interaction](interaction.md#grow-back)). A refilled container holds plain copies
again, so the quality of the tempered copies left in it is gone.

These are kept, as the wiki lists:

- The enable state.
- A reference created at runtime, such as one from `PlaceAtMe`.
- A reference with the REFR or ACHR header flag 0x40000000 ("No Respawn").
- An actor whose base has no ACBS "Respawn" flag (bit 0x08).
- A container whose base has no CONT "Respawns" flag (`DATA` flags bit 0x02). A plain chest
  keeps what the player put in it.

A reference with its own encounter zone, different from the cell's, follows its own zone.

## Quest items

A quest item here is one that a quest alias holds. A container or actor that holds one still
resets: its lock, state, and so on reset as normal. Only the inventory is different:

- With a quest item inside, only the items that came from leveled lists are removed and rolled
  again. Everything else stays, also the quest item.
- Without one, the whole inventory is dropped and built again from the record.

A dead actor that does not respawn, or a dropped item made at runtime, is not removed when it is a
quest object or holds a quest item. Example: a chest holds a quest letter and gold from a leveled
list. After a reset the letter is still there, and the gold is rolled again.

A reference with its own encounter zone, different from the cell's, follows its own zone.

## Quest items

A quest item here is one that a quest alias holds. A container or actor that holds one still
resets: its lock, state, and so on reset as normal. Only the inventory is different:

- With a quest item inside, only the items that came from leveled lists are removed and rolled
  again. Everything else stays, also the quest item.
- Without one, the whole inventory is dropped and built again from the record.

A dead actor that does not respawn, or a dropped item made at runtime, is not removed when it is a
quest object or holds a quest item. Example: a chest holds a quest letter and gold from a leveled
list. After a reset the letter is still there, and the gold is rolled again.

## A script reset

Papyrus `Cell.Reset` flags a cell, interior or exterior, loaded or not. The cell resets on
its next load, whatever the clock and the encounter zone say
(<https://ck.uesp.net/wiki/Reset_-_Cell>). Leaving the cell again keeps the flag.

## Scripts

A reset reference's scripts start again with fresh variables. `OnInit` runs again, then
`OnReset` (<https://ck.uesp.net/wiki/OnReset_-_ObjectReference>). The wiki says the order of
`OnReset` and `OnCellLoad` is undefined.
