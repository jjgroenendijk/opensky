---
type: Save Format
title: OpenSky save chunks — world
description: Payload layouts of the world, inventory, quest, story, and running-state
  chunks in an .osav save, such as GVAR, INVN, QSTS, IDLP, TRNS, GSEQ, and SOCL.
tags: [format, save, world-state, papyrus, inventory, quests]
---

# OpenSky save chunks: world

These chunks hold world, inventory, and quest state in an `.osav` file. The
container, the key and cell encodings, and the error rules are on
[OpenSky save](save.md). Actor chunks are on
[save chunks: actors](save-actor-chunks.md). Scripts and quest starts are on
[save chunks: scripts](save-script-chunks.md).

Rules for every chunk on this page:

- A list chunk starts with a uint32 entry count.
- "key" and "cell" are the tagged encodings from `RDLT`.
- A session with nothing to write for a chunk writes no chunk. A file without the chunk
  restores the plugin state.
- Entries are sorted, so the same state gives the same bytes.
- Each count is checked against a minimum entry size before memory is reserved.

## GVAR: globals

One entry per changed global: the GLOB record's key, then uint8 type (0 short, 1 long, 2
float) and float32 value, already fitted to the type. The type is stored, not read from the
plugin, so the save can be read without the game. An unknown type is `invalidValue`.

## CLOK: game clock

8 or 12 bytes: float64 `totalGameSeconds`, game seconds since the calendar start, then a uint32 of
the days carried over from earlier games, when there are any ([game
clock](../world/game-clock.md)). A value that is not finite, or is negative, is
`invalidValue`. Without `CLOK`, the clock starts at the vanilla start date.

## PLOC: player place

The cell, then float32 feet x, y, and z, and the float32 yaw in radians. The feet are the
bottom of the player's capsule; in fly mode they are the camera position. Interior feet are
local to their cell. An exterior place then has a string: the worldspace editor ID, such as
`DLC2SolstheimWorld`. A chunk that ends after the yaw has no worldspace, and the load keeps
the worldspace loaded at the time. An empty string means the same. Two float32 values may follow the
string: the third-person target zoom, and the zoom saved for a tap of the Toggle POV key. Three
more may follow them: the camera's target offset right, forward, and up. The last two are the
camera's free turn around the player, yaw to the left and pitch up in radians. A chunk without
the zoom or the offset leaves it as it is, and one without the free turn has none. A missing cell,
or a value that is not finite, is `invalidValue`. A load enters the worldspace and the cell, and
stands the player there again, behind the loading screen and in walk mode. Without `PLOC`, a load
leaves the player where they stand.

## WTHR: weather

Six forms: the weather, the one it changes from, the chosen one, the override, the region that
picked the weather, and the worldspace. Each is a uint8 mark, 0 or 1, and after a set mark the
key. Then float32 `age`, the game hours of the weather so far, float32 `progress` of the transition,
0 to 1, and a uint8 mark for a sped-up one. A float that is not finite is `invalidValue`.

The weather loads before the player's place. The region there keeps it when it is the saved region,
and else picks its own. A form that the load order no longer has counts as empty.

## INVN: inventories

One entry per owner whose items differ from the plugins:

| type | field | notes |
| --- | --- | --- |
| key | key | the owner |
| cell | cell | where the owner was when it changed |
| uint32 | stackCount | stacks that follow |
| bytes | stacks | per stack: uint32 item FormID, int32 count |
| uint32 | equippedCount | equipped items that follow |
| bytes | equipped | uint32 FormID each |
| uint32 | outfit | the default outfit a script set with `SetOutfit`, 0 for none |
| uint32 | sleepOutfit | the sleep outfit a script set, 0 for none |
| uint32 | leftHand | the equipped weapon in the left hand, 0 for none |
| uint8 | paired | 1 when a second copy of `leftHand` is in the right hand |

One row per item. Stolen and honest copies are added together here; the stolen part is in
`STOL` ([actor chunks](save-actor-chunks.md)). A flag cannot be added to
these rows, because the rows have no length and an older build would misread the whole
chunk.

Stacks are sorted by FormID and equipped items ascend. A stack with a count of zero or less
is dropped. Two stacks of one item are added together, stopping at the maximum instead of
overflowing. Minimum sizes: 29 bytes per entry, 8 per stack, 4 per equipped item.

## SPWN: spawned references

One entry per object the game placed, such as a dropped item:

| type | field | notes |
| --- | --- | --- |
| key | key | the generated key |
| uint32 | base | FormID of the base record |
| cell | cell | where the object is |
| float32 x 3 | position | game units |
| float32 x 3 | rotation | radians |
| float32 | scale | as `XSCL` |
| int32 | count | stack size |

The cell is where the object is, not where it last changed. An absent cell is
`invalidValue`, because an object with no cell is not in the world. A count below 1, or a
scale that is not a positive finite number, becomes 1. Minimum entry size: 48 bytes.

After the last entry comes one string for each entry, in the same order: the editor ID of its
worldspace, empty for an interior or an unknown world. Two worldspaces share grid coordinates, so
the cell alone does not name the place. A chunk that ends after its entries still loads. Its
objects then appear in that cell of any worldspace.

A second list of strings follows, one for each entry: the model the object shows instead of the one
of its base, empty for none. An arrow that hit something keeps the model it flew with. A chunk
without this list loads too, and its arrows then show their ground model.

Last comes one byte for each entry, 1 when a container dropped the object by itself. The key of that
container follows a 1. A `Reset` of the container deletes the object. A chunk without this part
loads.

## QSTS: quest state

One entry per quest whose state differs from the plugins:

| type | field | notes |
| --- | --- | --- |
| key | key | the QUST record |
| uint8 | flags | bit 0 running, bit 1 completed, bit 2 failed, bit 3 has run before, bit 4 a start request follows |
| uint32 | stageCount | stages reached |
| uint16 | stage | one per `stageCount`, ascending |
| uint32 | objectiveCount | objectives that follow |
| bytes | objectives | per objective: uint16 index, uint8 flags (bit 0 displayed, bit 1 completed, bit 2 failed) |
| bytes | start request | only with flag bit 4: uint8 phase, uint32 order, the stages set before the start as a uint32 count and that many uint16 indices, then a uint32 0 where older builds wrote objectives |
| uint32 + bytes | globalCopies | a count, then per copy of a text global ([journal](../ui/journal.md#text-replacement)): uint32 load-order FormID of the `GLOB`, float32 value; ascending FormID |
| uint32 + bytes | storedObjects | a count, then per base object of a "stores text" alias ([alias flags](../../skyrim/quests/flags.md#alias-flags)): uint32 alias ID, uint32 load-order FormID; ascending alias ID |
| uint32 | run | the number of the quest's current run; each start adds one |

These flags are OpenSky's own, not the QUST `DNAM`. A quest has no cell field. Stages are
sorted, and unknown objective flag bits are ignored. Minimum sizes: 28 bytes per entry, 2 per
stage, 3 per objective, 8 per global copy, 8 per stored object.

## QJLG: journal log entries

One entry per quest whose journal shows a log entry from a stage item: the QUST key, a uint16 stage,
a uint32 item count, then one uint16 item index per item. The items are the passing log entries of
that stage, in file order. A save with no such quest writes no chunk. An entry for a quest that
`QSTS` does not name is dropped, and a build that does not know the tag loses only the log entries.
Minimum size: 13 bytes per entry.

## QALS: reference aliases

One entry per quest with filled aliases: the QUST key, a uint32 fill count, then per fill a
uint32 alias ID (`ALST`/`ALLS` number) and the key of the filled reference. A key is stored,
not a FormID, because a FormID changes with the load order. Repeated or unsorted alias IDs
are sorted. A quest that is not in the chunk has empty aliases, which is the state of a
quest that has not started. Minimum sizes: 11 bytes per entry, 11 per fill.

## QLOC: location aliases

The same shape as `QALS`, for location aliases. It is a separate chunk because `QALS` rows
have no length, and an older reader would take location fills for the next quest. The key
must be a plugin key, because an LCTN is always a plugin record; a generated key is
rejected.

## SCNS: playing scenes

One entry per playing [scene](../dialogue/scenes.md). A scene that is not in the chunk is not
playing.

| type | field | notes |
| --- | --- | --- |
| key | key | the SCEN record |
| cell | cell | always "no cell" today |
| uint32 | phase | 0-based phase index |
| uint8 | entered | 1 when the phase was entered |
| uint32 | runningCount | running actions that follow |
| bytes | running | per action: uint32 index, float64 start in scene seconds, uint8 timed, float32 duration |
| uint32 | completedCount | completed actions that follow |
| uint32 | completed | one action index per `completedCount` |

A start time that is not finite is rejected. When `timed` is 0 the action has no end time and
the duration is ignored. Minimum sizes: 21 bytes per entry, 17 per running action.

## SCNP: paused scenes

One entry per paused scene: the SCEN key, the cell, and the float64 scene-seconds time the
pause began. The decoder lays it onto the matching `SCNS` entry; a pause with no scene is
dropped. It is a separate chunk because `SCNS` entries have no length, so an older reader
skips `SCNP` and loads the scene unpaused. A time that is not finite is rejected. Size: 16
bytes per entry.

## SCNG: scene steps

One entry per playing scene. The decoder lays it onto the matching `SCNS` entry, and an entry
with no scene is dropped. Without it, the step follows from the `SCNS` fields.

| type | field | notes |
| --- | --- | --- |
| key | key | the SCEN record |
| cell | cell | always "no cell" today |
| uint8 | stage | 0 waiting, 1 held, 2 conditions, 3 entering, 4 entered, 5 running, 6 leaving, 7 ending |
| uint8 | pauses | bits: 0x01 combat, 0x02 dialogue, 0x04 watching a fight, 0x08 walking to a partner |
| uint8 | hasClock | 1 when the next field is set |
| float64 | clock | the scene seconds at the save |

A load moves every start time by the difference between this clock and the clock of the running
session. A stage above 7 or a clock that is not finite is rejected. Size: 19 bytes per entry.

## SMQS: story-manager starts

The start times of a save made before [`SMNS`](save-script-chunks.md): the QUST key, the cell, a
float64 game-seconds time of the last start with no node, and a uint32 start count that nothing
reads. A time that is not finite is rejected. Minimum size: 20 bytes per entry.

## DLBS: exclusive dialogue branches

One entry per speaker in an exclusive [dialogue](../../skyrim/dialogue/runtime.md#branches) branch:
the speaker's key, the cell, and the uint32 FormID of the `DLBR`. The FormID is in the space of the
base plugin the dialogue store reads, which does not depend on the load order. Minimum size: 12
bytes per entry.

## HELP: help messages

One entry for the player: the player's key, the cell, a uint32 record count, then one record
per input event, sorted by event name. A record is the event name as a string, a uint32
count of times the [help message](../ui/messages.md#help-messages) showed, and a done
byte: 1 once the player did the event. Minimum size: 12 bytes per entry, 7 per record.

## IDLP: playing idles

One entry per actor that plays an idle: the actor's key, the cell, the `IDLE` record as its plugin
name (a string) and a uint32 object ID, then a byte, 1 when the idle's target key follows. The name
keeps the record found when the load order changes. A load plays the idle again once the actor is
loaded ([idle runtime](../../skyrim/animation/idle-runtime.md#what-a-save-keeps)). Minimum size: 15
bytes per entry.

## TRNS: scripted moves

One entry per running scripted move: the key of the reference and the cell, then:

| Field | Type |
| --- | --- |
| Start position, tangent, and rotation in radians | 3 float32 vectors |
| Target position, tangent, and rotation in radians | 3 float32 vectors |
| Speed, units per second | float32 |
| Rotation cap, radians per second, 0 for none | float32 |
| Progress on the curve, 0 to 1 | float32 |
| Turning: 0 along the move, 1 faces the path | uint8 |
| Present rotation in radians | float32 vector |

An unknown turning is rejected. A load goes on with the move at the same progress
([translation](../../skyrim/scripting/papyrus-translation.md#a-move-in-a-save)). Minimum size: 105
bytes per entry.

## GSEQ: sequences that scripts play

One entry per placed mesh on which a script plays a sequence, loaded or not: the key of the
reference, the cell, the name of the sequence as a string, and the float32 seconds since it started.
A load goes on from that time
([PlayGamebryoAnimation](../../skyrim/scripting/papyrus-world-reads.md#playgamebryoanimation)).
Minimum size: 14 bytes per entry.

## SOCL: social state

One entry per actor with [social](../../skyrim/dialogue/random-conversations.md#what-a-save-keeps)
state: the key, the cell, and a flag byte. Bits 0, 1, and 2 mark the social timer, the
recent-partner timer, and the time since a finder last reacted to the actor's body; each set bit
adds one float64 of seconds, in that order. Bit 3 marks a conversation the actor started: the
partner's key, a phase byte (0 waiting for an answer, 1 approaching, 2 talking), a float64 age in
seconds, a float64 answer time, and a byte, 1 when a float32 vector of the speaker's goal follows.
An unknown phase is rejected; a time that is not finite is dropped. Minimum size: 9 bytes per entry.

## PRUL: player rules

One entry for the player: the player's key, the cell, a god mode byte, and a crime-report
byte, each 1 for on. Scripts set them with `Debug.SetGodMode` and `Game.SetPlayerReportCrime`
([session natives](../scripting/papyrus-session-natives.md)). No entry means god mode is off and
the player's crimes are reported. Size: 10 bytes per entry.

## MSTS: misc stats

One entry for the player: the key, the cell, a uint32 stat count, then per stat its name as a string
and an int32 value, sorted by name. The names are the [journal's stats](../ui/journal-stats.md).
Three use lists follow, for the weapons, the spells, and the shouts the player used last: each a
uint32 count, then that many keys, oldest first, at most 100
([favourites](../../skyrim/progression/statistics.md#favourites)). Minimum size: 24 bytes per entry,
6 per stat.

## QTRK: quest tracking

One entry per quest the journal has shown: the QUST key, the cell, and a byte, 1 when the
player tracks the quest. A quest with no entry was never shown. Size: 9 bytes per entry.

## SCRS: script state

One entry per form a script changed through a native that has no other home, such as
`SetGhost` or `FormList.AddForm` ([script state](../scripting/papyrus-script-state.md)): the key,
the cell, then four lists. Flags: a uint32 count, then per flag its name as a string and a
byte, 1 for true. Values: a uint32 count, then a name and a float32. Form links: a uint32
count, then a name and a key. Added forms: a uint32 count, then per form, in the order the script
added them, a byte and a key. The byte is 1, or 0 with no key for a reference that was erased.
Names are lowercased and sorted. Minimum size: 24 bytes per entry.

Names that start with `engine:` hold engine state with no component of its own, on the player:
the shout cooldown and a jail stay ([jail](../crime/jail.md#saving)).

## CRST: cell resets

Three lists for the player ([cell reset](../world/cell-reset.md)). Each starts with a uint32 count,
and each hour is a float64:

1. Per cell the player has left: the cell, then the game hour it left, in the cell order of `RDLT`.
   An exterior cell is written like an interior one, with the FormID of its `CELL` record. A cell
   that a script flagged for a reset has an hour of minus infinity.
2. Per encounter zone the player has left: its key, then the game hour it left, in key order.
3. Per encounter zone that was reset: its key, then the game hour of the last reset, in key order.

A cell with no entry has no reset pending. A cell entry that reads as absent, or any other hour that
is not finite, is dropped. Minimum size: 13 bytes per cell and 15 bytes per zone.

## VRST: vendor restocks

One list for the player: per merchant chest, its key, then the game hour it was last stocked
as a float64, in key order. A chest with no entry counts as stocked at the next barter
([vendor factions](../items/vendor-factions.md)). An hour that is not finite is dropped.
Minimum size: 15 bytes per entry.

## GDCR: crimes of guards

Per guard with a list of [crimes](../../skyrim/crime/reports.md#the-crimes-a-guard-takes): its key,
the cell, a uint32 count, and a uint8 code per crime, the newest first. The codes are 0 theft, 1
pickpocket, 2 assault, 3 murder, 4 trespass, 5 escape, and 6 werewolf. A load turns each list round,
as the game does. An unknown code is dropped. Minimum size: 12 bytes per entry.

`SCNS`, `SCNP`, `SCNG`, `SMQS`, `SMNS`, `SMST`, `DLBS`, `HELP`, `PRUL`, `MSTS`, `QTRK`, `QJRN`,
`SCRS`, `CRST`, `VRST`, and `GDCR` merge into the `RDLT` deltas by key, like the other component
chunks.
