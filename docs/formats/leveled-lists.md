---
type: File Format
title: Leveled lists (LVLN, LVLI, LVSP)
description: The leveled list layout, its entries and their owner data, and how the game picks
  an entry.
tags: [format, plugin, leveled, actors, items]
---

# Leveled lists

A leveled list picks one or more of its entries by the player's level. `LVLN` gives an actor,
`LVLI` an item, and `LVSP` a spell.

Leveled NPC and leveled item lists share one layout. LVSP (leveled spell) uses it too; see
[shouts and equip slots](shouts-equip-slots.md).

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `LVLD` | uint8 | chance none; UESP says always 0 on LVLN |
| `LVLF` | uint8 | flags: `0x01` all levels, `0x02` each count, `0x04` use all, `0x08` special loot (UESP `LVLI`) |
| `LVLO` | struct | one entry; repeated |

With "use all" set, every entry applies together. For example, `ArmorStormcloakSet` gives
boots, cuirass, gauntlets, and a helmet list. Without it, the game picks one entry.

UESP gives `LVLO` as 12 bytes: uint32 level, FormID, uint32 count. xEdit's
`wbLeveledListEntry` reads uint16 level, 2 padding bytes, FormID, and also accepts an 8-byte
form where the count is 1. The game reads a uint16 level, 2 skipped bytes, the FormID, a uint16
count, and 2 skipped bytes, so the count is 16 bits. OpenSky reads it the game's way, and
accepts the 8-byte form with a count of 1.

## Owner data

A `COED` owner subrecord may follow an `LVLO`: an owner (`NPC_` or `FACT`), a middle word (a
`GLOB` for an NPC owner, a rank for a faction owner), and a float condition. It belongs only to
the `LVLO` just before it. A `COED` with no owner and a condition of exactly 1.0 is dropped, as
if it were not there.

When a leveled actor list is resolved, its `COED` is ignored, on every path: a cell, a leveled
template, `PlaceAtMe`, the console, and an alias that creates a reference. It skips no entry,
it does not change which entry is picked, and the actor made gets no faction, rank, or owner
from it. The pick uses only the chance none, the level rules, the flags, and the random roll.
For example, `LCharHagravenCompanion` gives its first entry `HagravenFaction` as owner, and the
spider or skeever it makes is still a plain one. A leveled item list uses the same pick, and its
owner data counts only when the item goes into an inventory
([CONT contents](item-records.md#cont-contents)).

When an `LVLI` entry gives an item to an inventory (a container's or an actor's contents), the
entry's `COED` owner becomes the item's owner. A faction owner's rank is kept unless it is -1,
and an NPC owner's global is kept when it is not 0. The entry's condition float is most likely
not applied on that path. A `COED` condition on the container's own `CNTO` that names an `LVLI`
is copied onto every item the list gives. `PlaceAtMe` of an `LVLI` ignores `COED`, as for a
leveled actor. OpenSky gives no item an owner from
`COED` yet.

## Other fields

OpenSky also reads `OBND`, the `LLCT` entry
count (advisory; the decoded entries count), `MODL`, and `LVLG`, a `GLOB` that overrides the
chance none. The game never reads `LVLN` `MODL` or `MODT` while it runs. A leveled actor is
resolved to one of its entries before any reference is made, whether a cell, an alias, a
script, the console, or an NPC template places it. So a leveled actor is never a reference's
base, and the entry's model is drawn.
