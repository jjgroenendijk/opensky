---
type: File Format
title: Quest records (QUST)
description: QUST layout — the grouped stage, objective, and alias runs, alias fill types,
  and what the vanilla quests contain.
tags: [format, plugin, records, quests]
---

# Quest records

A QUST holds a quest's journal stages, its objectives, and the aliases that point at world
objects. The stage scripts are not here. They are in the QUST part of `VMAD`
([VMAD](vmad.md)). Quest state at runtime is on
[runtime state](../engine/runtime-state.md). Shared decode rules are on
[record decoders](records.md).

Sources: UESP [`/QUST`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/QUST), and xEdit
`dev-4.1.6` `wbDefinitionsTES5.pas` `wbRecord(QUST, 'Quest', ...)` at line 8759: `DNAM`
8763, stages 8797, objectives 8840, reference aliases 8869, location aliases 8971.

## Field order

QUST depends on field order more than any other record. A marker field opens a group, and
every field after it belongs to that group until the next marker.

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `VMAD` | struct | scripts, with the quest fragment table |
| `FULL` | lstring | name |
| `DNAM` | 12 bytes | uint16 [flags](../engine/quest-flags.md#quest-flags), uint8 priority, uint8 form version, a uint32 the game keeps, uint32 type |
| `ENAM` | char[4] | story manager event |
| `QTGL` | FormID | global for text display; repeated |
| `FLTR` | zstring | Creation Kit folder |
| `CTDA` | 32 bytes | dialogue conditions before `NEXT`, story manager conditions after |
| `NEXT` | empty | separates the two condition runs |
| `INDX` | 4 bytes | opens a stage: uint16 index, uint8 [flags](../engine/quest-flags.md#stage-flags), 1 unused |
| `QSDT` | uint8 | opens a log entry in the stage; flags `0x01` complete, `0x02` fail |
| `CNAM` | lstring | the log entry's journal text |
| `NAM0` | FormID | the log entry's [next quest](../engine/quest-flags.md#next-quest) |
| `QOBJ` | uint16 | opens an objective and ends the stages |
| `FNAM` | uint32 | the objective's flags (`0x01` ORed with previous) |
| `NNAM` | lstring | the objective's display text |
| `QSTA` | 8 bytes | opens an objective target: int32 alias, uint8 [ignores locks](#objective-targets), 3 unused |
| `ANAM` | uint32 | next alias ID; ends the objectives and starts the aliases |
| `ALST` / `ALLS` | uint32 | opens a reference alias / location alias |
| `ALED` | empty | closes the alias |

A quest with `DNAM` type 0 does not appear in the journal. Vanilla runs many type-0
controller quests.

The game reads only the low byte of the `DNAM` type.

Inside an alias, some names mean something else: `FNAM` is
[alias flags](../engine/quest-flags.md#alias-flags), `CTDA` is the
alias's match conditions, and `KSIZ`/`KWDA` and `COCT`/`CNTO` are keywords and items given to
the alias target while the quest runs. So a field goes to the open alias first.

`NNAM` has two meanings. Inside the objectives, it is an lstring with the objective text.
After `ANAM`, it is a plain zstring with the quest description. `QSTA` after `ANAM` is an old
record-level target whose word is a reference FormID, not an alias ID. `Skyrim.esm` has none.

The journal text tables: quest `FULL` and objective `NNAM` come from `.strings`, and the
stage `CNAM` text comes from `.dlstrings` ([strings](strings.md)).

## Alias fill types

The Creation Kit shows one "fill type" per alias. On disk, the type follows from which
fields are present. The table uses the Creation Kit's order:

| fill type | fields | alias kind |
| --- | --- | --- |
| specific reference | `ALFR` | reference |
| unique actor | `ALUA` | reference |
| specific location | `ALFL` | location |
| location alias reference | `ALFA` + `ALRT` | reference |
| reference alias location | `ALFA` + `KNAM` | location |
| external alias | `ALEQ` + `ALEA` | both |
| create reference to object | `ALCO` + `ALCA` + `ALCL` | reference |
| near alias | `ALNA` + `ALNT` | reference |
| from event | `ALFE` + `ALFD` | both |
| none | none | filled by script, by `ALFI`, or by conditions |

## Decode rules

A field of the wrong size is dropped. A field that arrives with no open group is dropped.
An alias without `ALED` is kept. `SCHR`, `SCTX`, and `QNAM` inside a log entry are old
fields that xEdit marks unused (`wbUnused(SCHR/SCTX/QNAM)`); the log entry keeps them as raw
bytes.

## Vanilla quests

In `Skyrim.esm`:

| measure | value |
| --- | --- |
| quests | 1,811 |
| stages / with journal text | 5,220 / 726 |
| log entries / with `CNAM` text | 5,294 / 771 |
| objectives / objective targets | 1,452 / 1,808 |
| aliases (reference / location) | 12,891 (11,999 / 892) |
| fragment tables / stage fragments / alias script sections | 856 / 5,108 / 2,149 |
| legacy log entry fields | 53, all `SCHR`, `SCTX`, or `QNAM` |
| conditions / different function indices | 11,427 / 90 |

No quest repeats an alias ID. Every objective target names an alias of its own quest, every
fragment names a stage of its own quest, and every alias script section names its own quest.
This confirms that the groups are read correctly.

Fill types used: unique actor 2,900, specific reference 2,687, from event 2,065, none 2,062,
location alias reference 2,036, create reference to object 630, near alias 218, specific
location 162, external alias 83, reference alias location 48. Vanilla uses every fill type.

Simple quests with journal text and stage fragments include `MGRArniel01` (`0006A086`: 2
stages, 1 objective, 1 forced-reference alias, 2 fragments, no conditions), `DBEviction`
(`0006F9A5`), and `TGCrownMisc` (`0006D585`).

## Objective targets

The compass marker of an objective target follows a route from the player to the target
reference. The route search runs in two steps:

1. A search over the navmesh info map ([navmesh](navmesh.md#how-the-game-uses-an-entry)), not
   the full triangle navmesh. A door the player may pass costs 1 more. A door whose base `DOOR`
   has the Minimal Use flag costs `fMinimalUsePathingCost` (409,600) more. A door the player may
   not pass is always skipped here, whatever the `QSTA` bit says.
2. Only when the first search finds nothing, a search over all cell doors, through their
   teleport links. A disabled door is skipped. Bit `0x01` of the `QSTA` byte ("ignore locks")
   decides what a door the player may not pass costs: nothing more with the bit, 409,600 more
   without it. A Minimal Use door costs 409,600 more in both cases. There is no cost cap.

The player's own map marker always uses the second mode, as if the bit were clear.

The player may pass a door when the door reference is found, does not have the `REFR`
Inaccessible flag (`0x100`), and is not disabled, and one of these holds:

- The owner is the player, or a faction the player is in with at least the needed rank. The
  owner comes from the door, or else from its cell.
- The door has no lock, or its lock is not locked.
- It is locked, and the player carries the lock's key.
- It is locked, the lock does not require a key, and the player carries at least one lockpick.

A lock requires a key when its level is above `iLockLevelMaxVeryHard` (100). The other classes
end at `iLockLevelMaxVeryEasy` (1), `iLockLevelMaxEasy` (25), `iLockLevelMaxAverage` (50), and
`iLockLevelMaxHard` (75). A leveled lock's level is its base level plus the level times
`fLeveledLockMult` (1.5), at most 99, unless the base level is 255. Teleport doors are
persistent, so a destination cell that is not loaded does not matter.

The game plans the routes again at these moments, and on no timer:

- After the player is moved by a teleport, a load door, or `MoveTo`, the player's map marker
  route is planned again at once, and every tracked target's route at the next HUD update.
  Walking across exterior cell borders is not a move, so it plans nothing.
- A target that becomes valid, or whose objective becomes displayed, gets its route at once.
- When a target reference's place changes, the routes of that target are planned again.

Example: a target stands behind a door that requires a key the player lacks. When a route over
the navmesh info map avoids the door, the marker follows it whatever the bit says. When none
does, the door search runs: with the bit the marker points through the locked door, and without
it the door costs 409,600 more, so the marker leads through it only when no other door route
exists.

### Where the marker points

| Route | Compass | Marker position |
| --- | --- | --- |
| One or more doors | Quest door marker (`CompassMarkerQuestDoor`) | The first door of the route: the nearest load door the player must take |
| No doors | Quest marker (`CompassMarkerQuest`) | The target itself |
| No route | Nothing | |

- No waypoint is shown inside a cell.
- A target that is an item held in a container or by an actor is placed at the holder. A target
  that is the player is never shown.
- Take the first and the last exterior worldspace on the route, and walk each up to its top
  parent worldspace. When the two top parents differ, no marker is shown. So Tamriel to
  Solstheim shows nothing, and a city worldspace whose parent is Tamriel is fine. A route through
  interiors only passes. The map uses the same test.
- A target is drawn only while quest markers are on, its quest is active, and its objective is
  displayed. At most 16 quest targets are drawn, and 48 compass markers in total.
- A target of quest type 6 (miscellaneous) also needs the misc switch on: the journal's
  "Miscellaneous" row ([quest tracking](../engine/quest-tracking.md#the-misc-switch)). The
  check runs after the other target checks, just before the marker is added, so a skipped misc
  target does not count toward the 16. The other rules of this section are the same for misc
  targets.

The map uses the same route:

- Local map, the player in the same interior cell as the target: the first door of the route,
  or the target when the route has one space and no door.
- World map, a target in an interior: the door where the route leaves its last exterior space.
  That is the exterior entrance of the interior chain.
- World map, a target in an exterior: the target itself.
- The world map's player marker, while the player is indoors: the door where the route enters
  the map's worldspace, or else the last known exterior position.

The console command `MoveToQuestTarget` moves to the target itself, not to the door.

### Where OpenSky differs

- OpenSky runs only the door search, without the navmesh info map step. A door the player may
  pass costs nothing more, so the two steps can pick different doors when a locked door has a
  way around it inside one cell.
- The player may pass a locked door only with its key or a lockpick. The owner test is not
  built, so a locked door of the player's own house costs more without its key. A leveled
  lock uses its stored level.
- A route is planned only for a target in an unloaded cell. A loaded target counts as standing
  in the player's space, and its marker stands on the target.
- The top parent worldspace test is not built: a route from Tamriel to Solstheim still shows
  its first door.
- The map uses the compass marker: the first door of the route, or the target.
