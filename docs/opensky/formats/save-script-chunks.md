---
type: Save Format
title: OpenSky save chunks — script variables and quest starts
description: Payload layouts of the PVAR, PFRG, PQSC, SMNS, SMST, QSEV, SPLV, and QJRN chunks in an
  .osav save.
tags: [format, save, papyrus, quests]
---

# OpenSky save chunks: script variables and quest starts

The container, the key and cell encodings, and the error rules are on [OpenSky save](save.md). The
other script and quest chunks are on [save chunks: world and scripts](save-world-chunks.md).

## PVAR: script variables

`PSCR` keeps numbers, strings, and the state of each script. `PVAR` adds what it cannot hold:

- for a script on an object, each variable that holds an object or an array;
- for a script of a running magic effect, every variable and the state.

One entry per script:

| type | field | notes |
| --- | --- | --- |
| key | target | the object, or the actor under the effect |
| uint8 | hasEffect | 1 when the next field follows |
| uint64 | effect | the effect's `AEFF` number on the actor |
| string | script | |
| string | state | empty for a script on an object |
| uint32 | variableCount | |
| bytes | variables | per variable: declaring script, name, then a value as in [`PCAL`](save-world-chunks.md#pcal-script-calls) |

An array value is an index into the array list of `PCAL`. So an array that two variables hold, or a
variable and a waiting call, is still one array after the load. An object that is not found becomes
`None`. Minimum sizes: 16 bytes per script, 5 per variable.

## PFRG: quest fragments that wait

A quest start and a quest stop
[wait for their stage fragments](../../skyrim/quests/start-and-stop.md). Each fragment has a number,
its ticket. A call waits for the tickets of its own fragments. The chunk is left out when no
fragment waits and no call waits for one.

A uint32 count of marked calls, then per call:

| type | field | notes |
| --- | --- | --- |
| uint32 | index | the call's place in `PCAL`; a mark of a missing call is dropped |
| uint8 | flags | bit 0: the call runs a fragment. Bit 1: it waits for fragments. Bit 2: the fragment's stage is flagged start-up or shut-down |
| uint64 | ticket | only with bit 0 |
| 2 times uint64 | tickets | only with bit 1: the first ticket, and the one after the last |

Then a uint32 count of fragments whose turn has not come yet, and per fragment: the script instance,
the string function name, the uint64 ticket, and a uint8 with bit 2 as above. Minimum sizes: 5 bytes
per call, 14 per fragment.

## PQSC: scripts of quests

One entry per script instance of a quest or of a quest alias. The next start of a stopped quest
[makes these scripts new](../../skyrim/scripting/script-lifetime.md), so a load must know them.

| type | field | notes |
| --- | --- | --- |
| instance | key | the script |
| key | quest | |
| uint8 | flags | bit 0: the script is on an alias. Bit 1: its quest has stopped |
| uint32 | alias | only with bit 0: the alias ID |

An entry whose script does not exist is dropped. Minimum size: 9 bytes per entry.

## SMNS: story-manager starts per node

One entry per quest the [story manager](../quests/story-manager.md) started: the QUST key, the cell,
a uint32 count, then per node of the story-manager tree its key and a float64 game-seconds time of
the last start. Reset times and "do all before repeating" read them. A time that is not finite is
rejected. Minimum sizes: 12 bytes per entry, 15 per node.

## SMST: waiting story events

What the [story manager](../quests/story-manager.md) keeps for the whole game: the player's key, the
cell, uint8 1 when the start-game pass of the new game is done, and the uint64 number of the newest
event. Then two lists: the events that go first (`AFAV`), and the others. Each is a uint32 count,
and per event its uint64 number and the event as in `QSEV`. A script that waits for an event names
it by that number. Minimum size: 40 bytes per event.

## QSEV: story events of waiting quests

One entry per quest that has a story event and whose start-up has not run yet: the QUST key, then
the event.

| type | field |
| --- | --- |
| uint32 | event code |
| 4 times: uint8, then a key when it is 1 | actor 1, actor 2, location 1, location 2 |
| 4 times: uint32 load-order FormID, 0 for none | created object, form, keyword, quest |
| 2 times: float32 | value 1, value 2 |

An entry for a quest that `QSTS` does not name is dropped. Minimum size: 39 bytes per entry.

## SPLV: difficulty of spawned actors

One entry per spawned actor that a quest alias made with a level setting: its key, then the int32
[level modifier](../../skyrim/formats/quest-records.md). It joins the `SPWN` entry with the same
key. Minimum size: 11 bytes per entry.

## QJRN: journal list

One entry on the player, with the list the journal's rows come from
([journal](../ui/journal.md#runs-of-a-quest)):

1. A uint32 count, then per objective entry, oldest first: the QUST key, a uint32 run, a uint16
   objective index, and the flag byte of a `QSTS` objective.
2. A uint32 count, then per older run: the QUST key, a uint32 run, a uint16 stage, and three lists
   with a uint32 count each. The lists hold the uint16 item indexes of the log entry, the global
   copies, and the stored alias objects, in the shape of `QSTS`. A run without items has no log
   entry.

A save without the chunk lists the present run of each quest, in editor ID order. Minimum sizes: 16
bytes per entry, 14 per objective entry, 25 per run.
