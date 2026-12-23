---
type: Save Format
title: OpenSky save chunks — script variables and quest starts
description: Payload layouts of the PVAR, SMNS, QSEV, and SPLV chunks in an .osav save.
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

## SMNS: story-manager starts per node

One entry per quest the [story manager](../quests/story-manager.md) started: the QUST key, the cell,
a uint32 count, then per node of the story-manager tree its key and a float64 game-seconds time of
the last start. Reset times and "do all before repeating" read them. A time that is not finite is
rejected. Minimum sizes: 12 bytes per entry, 15 per node.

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
