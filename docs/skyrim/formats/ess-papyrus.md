---
type: File Format
title: Skyrim Save Papyrus Table
description: Global data table 1001 of a Skyrim SE save, the Papyrus script engine's state.
tags: [format, save, ess, papyrus]
---

# Skyrim save Papyrus table

Global data table type 1001 in the [save body](ess.md) holds the Papyrus script
engine's state: its strings, the scripts it loaded, every script instance with its
variables, arrays, and the stacks that were running.

Reference: UESP
[Save File Format/Papyrus](https://en.uesp.net/wiki/Skyrim_Mod:Save_File_Format/Papyrus).
Types are listed in [ESS](ess.md#basic-types).

## Strings and ids

| Field | Type |
| --- | --- |
| header | `uint16` |
| strCount | `uint16` in UESP, `uint32` in a save of form version 78 |
| strings | `wstring` × strCount |

After this, every string is an index into the table. UESP gives a `uint16`. In a save of form
version 78 it is a `uint32`.

Object and array ids are 4 bytes in UESP. In a save of form version 78 the ids of script instances
are 8 bytes.

## Sections in order

| Section | Layout |
| --- | --- |
| Scripts | `uint32` count. Each: name, parent name, `uint32` member count, members of name and type |
| Script instances | `uint32` count. Each: id, script name, 4 bytes, `refID` form, `uint8` |
| References | `uint32` count. Each: id, type name |
| Array info | `uint32` count. Each: id, `uint8` element type, a type name when the element type is 1, `uint32` length |
| Next active id | `uint32` |
| Active scripts | `uint32` count. Each: `uint32` id, `uint8` type |
| Script data | One block per instance, in instance order |
| Reference data | One block per reference, in reference order |
| Array data | Per array, in order: its id, then `length` values |
| Active script data | One per active script. See Stacks |
| Function messages, suspended stacks | See Stacks |

### Data blocks

An instance or reference block is: id, `uint8` flag, a string, 4 bytes (8 when flag bit
`0x04` is set), `uint32` member count, then the values. The id must match the list entry
it belongs to; a mismatch is an error.

UESP calls the string "Type". In an instance block it is the name of the script's state, and an
empty string is the empty state.

### Values

| Type | Name | Data |
| --- | --- | --- |
| 0 | Null | 4 bytes |
| 1 | Object | type name, id |
| 2 | String | string index |
| 3 | Int | `int32` |
| 4 | Float | `float32` |
| 5 | Bool | `uint32`, nonzero is true |
| 11 | Object array | type name, id |
| 12 to 15 | String, int, float, bool array | id |

Array element types in the array info are 1 object, 2 string, 3 int, 4 float, 5 bool.

A script lists its own members. An instance's values come in member order: first those of
the script itself; when the count equals the whole parent chain, the parents' members come
first.

## Stacks

An active stack is a script that was running a function when the game saved. Its data holds
frames with the function's opcodes and arguments.

A frame is read up to its opcodes. Each opcode's argument count comes from the Papyrus
opcode table; a call opcode adds a variadic count. A stack owner of type `QuestStage`,
`ScenePhaseResults`, `SceneActionResults`, or `SceneResults` has a fixed tail. The
`QuestStage` tail is 6 bytes.

## Confirmed on real data

22 saves ([ESS](ess.md#confirmed-on-real-data)) have header 6, a `uint32` string count, `uint32`
string indices, and 8-byte ids. With these widths, every name index of the script and script
instance sections is inside the string table. One save has 28,136 strings, 4,726 scripts, and
40,464 instances. The sections after the instances are not checked yet.
