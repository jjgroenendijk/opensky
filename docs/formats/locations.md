---
type: File Format
title: Locations (LCTN, LCRT, CELL XLCN)
description: Location records, reference types, parent and keyword lookup, and cell links.
tags: [format, plugin, records, locations, formid, quests]
---

# Locations (LCTN, LCRT, CELL XLCN)

An `LCTN` record names a place, for example `WhiterunLocation`. It links to a parent
location, keywords, cells, actors, and references with a role. It has no geometry. `WRLD`
and `CELL` still hold the physical world. An `LCRT` record names a reference role used
inside a location, for example `BossContainer`.

References: UESP [LCTN](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/LCTN),
[LCRT](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/LCRT), and
[CELL](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CELL); xEdit `dev-4.1.6`,
`Core/wbDefinitionsTES5.pas`, `wbRecord(LCTN, ...)` and `wbRecord(LCRT, ...)`.

## Single fields

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `FULL` | lstring | Display name |
| `KSIZ` / `KWDA` | uint32 + FormID list | Keywords |
| `PNAM` | `LCTN` FormID | Parent location |
| `NAM1` | `MUSC` FormID | Music |
| `FNAM` | `FACT` FormID | Faction for unreported crime |
| `MNAM` / `RNAM` | reference FormID + float32 | World marker and its radius |
| `NAM0` | `REFR` FormID | Horse marker |
| `CNAM` | 4 x uint8 RGBA | Creation Kit color |

The game resolves `MNAM` and `NAM0` to references at load. When `NAM0` does not resolve, the
game clears the world marker instead, and `NAM0` keeps its raw FormID. Where the game uses the
world marker, its radius, and the horse marker while it runs is not known, so OpenSky reads
them and does nothing with them.

`LCRT` has the same shape as `KYWD`: an optional `EDID` and an editor-only `CNAM`. See
[keywords](keywords.md).

## Packed arrays

These fields are lists of fixed-size elements. The field size divided by the stride gives
the count.

| Fields | Stride (bytes) | Element |
| --- | --- | --- |
| `ACPR` / `LCPR` | 12 | Reference, world or cell, int16 grid Y, int16 grid X |
| `RCPR` | 4 | Removed reference |
| `ACUN` / `LCUN` | 12 | `NPC_`, `ACHR`, and `LCTN` FormIDs |
| `RCUN` | 4 | Removed actor |
| `ACSR` / `LCSR` | 16 | `LCRT`, reference, world or cell, int16 grid Y, int16 grid X |
| `RCSR` | 4 | Removed special reference |
| `ACEC` / `LCEC` / `RCEC` | 4 + 4n | `WRLD`, then int16 grid Y and X pairs |
| `ACID` / `LCID` | 4 | Reference that starts disabled |
| `ACEP` / `LCEP` | 12 | Reference, enable parent, flags byte, 3 unused bytes |

OpenSky reads whole elements only and ignores a partial tail. On the vanilla load order no
field has a partial tail.

An `L` list is the list of the plugin that defines the location. An `A` list adds entries and
an `R` list removes them, and both build up over every plugin that overrides the location.

### Persistent references

`LCPR`, minus `RCPR`, plus every `ACPR`, lists the persistent references of a location with the
cell each sits in. The game uses the list in two places:

- The first time any cell of a location loads, every listed reference of that location is
  queued to load into memory. The loaded cells are counted per location and up the parent
  chain.
- At a quest start, the list gives the cell of each persistent reference the quest's aliases
  need, so the game can load them.

OpenSky reads every persistent reference of the load order once, at load
([Find Matching Reference](../engine/quest-state.md#find-matching-reference)). It finds a
reference's cell there, so it does not use these lists.

### Enable state of a reference that is not loaded

`LCID` and `ACID` of all locations form one set of references that start disabled. `LCEP` and
`ACEP` form one table from a reference to its enable parent. An entry whose parent does not
resolve to a reference is dropped. Any flags byte other than 0 means "opposite to the parent".

The lists change no reference. The game asks them whether a reference that is not in memory is
disabled:

```mermaid
flowchart TD
    A[Reference not in memory] --> B{Has an enable parent entry?}
    B -- yes --> C{Parent in memory?}
    C -- no --> D[Not disabled]
    C -- yes --> E[The parent's disabled state,<br/>inverted when the flags byte is not 0]
    B -- no --> F{Saved enable state?}
    F -- yes --> G[The saved state]
    F -- no --> H[Disabled when it is in the<br/>initially disabled set]
```

The reference's own record is not read here. The answer is used by quest alias fills, which
skip a disabled reference unless the alias allows it, by Unique Actor fills, by the alive and
dead counts per ref type, and by the cleared check.

Example: a bandit chief is listed in `LCID`, has no enable parent, and no save has changed it.
A quest that starts while its cell is not loaded sees it as disabled, and an alias without
"Allow Disabled" does not take it.

## Parents and keywords

A location is inside itself and inside every location up its `PNAM` chain. The chain can
loop in a broken plugin, so the walk stops at a location it has already seen.

A keyword question also looks at the parents. Real data shows why this matters:
`WhiterunLocation` does not carry `LocTypeHold`, but its parent `WhiterunHoldLocation`
does. So "is `WhiterunLocation` a hold?" is true. The full chain is
`WhiterunLocation -> WhiterunHoldLocation -> TamrielLocation`.

## Cell link

`CELL XLCN` is a 4-byte `LCTN` FormID. It says which location a cell belongs to.

Most exterior cells have no `XLCN`. For those, the location lists the cell itself: its
`LCEC` and `ACEC` lists name a worldspace and grid cells, and `RCEC` removes cells again.
On the install, `HelgenLocation` lists its 8 town cells in `LCEC`, and
`FalkreathHoldLocation` lists none. So OpenSky reads `XLCN` first, then the cell lists.
When two locations list one cell, the one deeper in the `PNAM` chain wins, so a town wins
over its hold. [WARNING] That tie rule is inferred, not taken from an open spec.

A worldspace can name a location too, in `WRLD XLCN`. The Creation Kit calls it the
location "for the entire worldspace"
([World Spaces](https://ck.uesp.net/wiki/World_Spaces)). On the install the city
worldspaces do: `RiftenWorld` names `RiftenLocation`, and its cells carry no `XLCN` and
sit in no cell list. `Tamriel` names none. So a cell that no location claims takes its
worldspace's location, and has no location when the worldspace names none. A story
manager branch such as `RiftenCityScenes` tests `GetInCurrentLoc` on an actor in the
city, so without this step no scene under it can start.

## Editor location

A reference's editor location is the location of the cell it was placed in. The
reference keeps it after it walks away. `GetIsEditorLocation` and `GetEditorLocation`
read it ([GetEditorLocation](https://ck.uesp.net/wiki/GetEditorLocation_-_ObjectReference)).

A unique actor's `LCUN` or `ACUN` entry names its reference and a location. On the
install, `RiverwoodLocation` lists Gerdur in `RiverwoodGerdursHouseLocation` and Alvor in
`RiverwoodAlvorsHouseLocation`, the houses they start in. OpenSky takes that location as
the actor's editor location. [WARNING] This is inferred from the data, not taken from an
open spec. Any other reference takes the location of the cell that holds its record.

`ACUN` and `LCUN` hold the same triples. The shipped masters keep most unique actors in
`ACUN`: the winning `RiverwoodLocation` record has no `LCUN` at all. So OpenSky reads both.

Story-manager branches depend on this. `RiverwoodConvoScenes` asks
`GetIsEditorLocation RiverwoodLocation` of both actors of an `ADIA` event, so without an
editor location no Riverwood conversation can start.

## Quest aliases

A quest alias (`ALLS`) with an `ALFL` field names one `LCTN` directly. OpenSky fills the
alias with that location. The save file stores these fills in the `QLOC` chunk, separate
from the `QALS` chunk for reference aliases. Older readers can then skip `QLOC`. See
[OpenSky save](opensky-save-world-chunks.md).

## Cleared locations

A boss's death clears a location when every reference its `LCSR` and `ACSR` lists name under
the boss ref type (`DOBJ` `LRTB`, vanilla `Boss`) is dead or disabled. Disabling a boss does not
start the check by itself: the location clears only when the next boss dies. A location that
lists no boss never clears this way; a script can still clear it with `Location.SetCleared()`.
Clearing sets the flag `IsCleared` reads and shows the "cleared" notice. Only a location with the
clearable keyword (`DOBJ` `KWDO`, vanilla `LocTypeClearable`), on itself or a parent, also plays
the dungeon-cleared music ([music](../engine/music.md#special-music)).

The death rule is from a clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-11-06. The disabled
case was seen in the Windows reference game on 2026-11-06, through the bridge's `cleared` flag:

- Bleakcoast Cave, one boss: disabling it left the location not cleared.
- Graywinter Watch, two bosses: one disabled, then the other killed: cleared.
- Gallows Rock, where one boss starts disabled: the other killed: cleared.
- Halldirs Cairn, two bosses, both enabled: one killed: not cleared.

A clear by script always plays the music in OpenSky. A second clean-room read of
`SkyrimSE.exe` (2026-11-06) found that the script call only sets the cleared flag and an "ever
cleared" flag that stays set; it checks no keyword and plays no music itself. Where the game
starts the cleared music, and whether that place checks the clearable keyword, is not known.
