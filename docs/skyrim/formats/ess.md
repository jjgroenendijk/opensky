---
type: File Format
title: Skyrim Save (.ess)
description: The container of a Skyrim SE save, its ref ids, and its global data tables.
tags: [format, save, ess, lz4]
---

# Skyrim save (`.ess`)

A `.ess` file is a Skyrim save.

References: UESP
[Save File Format](https://en.uesp.net/wiki/Skyrim_Mod:Save_File_Format) and
[Save File Format/Global Data](https://en.uesp.net/wiki/Skyrim_Mod:Save_File_Format/Global_Data).
All integers are little-endian unless a section says otherwise.

The change forms have their own page: [ESS change forms](ess-change-forms.md).
The Papyrus table has its own page: [ESS Papyrus](ess-papyrus.md).

## Basic types

| Name | Layout |
| --- | --- |
| `wstring` | `uint16` length, then that many bytes. Decoded by the string decoding policy |
| `vsval` | Variable size. The low two bits of the first byte give the width: 0 = 1 byte, 1 = 2 bytes, 2 = 4 bytes. The value is the whole little-endian number shifted right by 2. Width bits 3 are an error |
| `refID` | 3 bytes, big-endian. The top 2 bits are the kind, the low 22 bits the value |
| vector | 3 `float32`: x, y, z |

## Ref ids

| Kind | Meaning of the value |
| --- | --- |
| 0 | Index into the form id array, plus one. Value 0 is the null form |
| 1 | An object id in `Skyrim.esm` |
| 2 | A form the game created at run time, such as an enchanted item |
| 3 | Unknown |

The form id array holds runtime form ids. The top byte is the plugin index in the save's
plugin list. `0xFE` marks a light plugin: then the next 12 bits are the light plugin index
and the low 12 bits the object id. `0xFF` marks a created form.

## File layout

| Part | Layout |
| --- | --- |
| Magic | `TESV_SAVEGAME`, 13 bytes |
| Header size | `uint32` |
| Header | The table below |
| Screenshot | width × height pixels. RGB before header version 12, RGBA from version 12 |
| Lengths | Only for version 12 with compression: `uint32` uncompressed length, `uint32` compressed length |
| Body | The rest. Compressed when the header says so |

### Header

| Field | Type | Notes |
| --- | --- | --- |
| version | `uint32` | 7, 8, 9 Legendary Edition; 12 Special Edition |
| saveNumber | `uint32` | |
| playerName | `wstring` | |
| playerLevel | `uint32` | |
| playerLocation | `wstring` | The display name, not an editor ID |
| gameDate | `wstring` | As the load menu shows it |
| playerRaceEditorID | `wstring` | |
| playerSex | `uint16` | 0 male, 1 female |
| playerCurExp | `float32` | |
| playerLvlUpExp | `float32` | |
| filetime | `uint64` | Windows `FILETIME`, 100 ns since 1601 |
| shotWidth | `uint32` | |
| shotHeight | `uint32` | |
| compressionType | `uint16` | Version 12 only. 0 none, 1 zlib, 2 LZ4 |

The LZ4 body is one raw LZ4 block, not an LZ4 frame.

## Body

| Field | Type | Notes |
| --- | --- | --- |
| formVersion | `uint8` | 74 is SE 1.5.97. 78 adds the light plugin list. |
| pluginInfoSize | `uint32` | |
| plugins | `uint8` count, then `wstring` names | The save's load order |
| lightPlugins | `uint16` count, then `wstring` names | Version 12 and form version 78 or later |
| file location table | 100 bytes | Below |
| global data table 1 | entries | Types 0 to 8 |
| global data table 2 | entries | Types 100 to 114 |
| change forms | entries | [ESS change forms](ess-change-forms.md) |
| global data table 3 | entries | Types 1000 to 1005 |
| formIDArray | `uint32` count, then `uint32` ids | |
| visitedWorldspaceArray | `uint32` count, then `uint32` ids | |
| unknown table 3 | | Not read |

### File location table

Six `uint32` offsets, four `uint32` counts, and fifteen unused `uint32` words.

| Word | Field |
| --- | --- |
| 0 | formIDArrayCountOffset |
| 1 | unknownTable3Offset |
| 2 | globalDataTable1Offset |
| 3 | globalDataTable2Offset |
| 4 | changeFormsOffset |
| 5 | globalDataTable3Offset |
| 6 | globalDataTable1Count |
| 7 | globalDataTable2Count |
| 8 | globalDataTable3Count |
| 9 | changeFormCount |

UESP gives the offsets as file offsets. In a compressed save they count as if the file were
not compressed: the body starts right after the screenshot, and the two length words are
not counted. ReSaver reads them that way: its `ESS` reader rebuilds an uncompressed file
and then reads `FileLocationTable` at the same positions
([FallrimTools](https://github.com/mdfairch/FallrimTools), `resaver/ess/ESS.java` and
`FileLocationTable.java`, Apache-2.0, read as a format reference only).

`globalDataTable3Count` is one less than the entries present. UESP calls this a known bug.

## Global data tables

Each entry is a `uint32` type, a `uint32` length, and that many bytes.

| Type | Name | Layout |
| --- | --- | --- |
| 0 | Misc Stats | `uint32` count, then `wstring` name, `uint8` category, `int32` value |
| 1 | Player Location | `uint32` next object id, `refID` worldspace, `int32` cell x, `int32` cell y, `refID` worldspace or cell, vector position |
| 3 | Global Variables | `vsval` count, then `refID` global and `float32` value |
| 4 | Created Objects | Four lists in order: weapon enchantments, armor enchantments, potions, poisons. Each is a `vsval` count of entries: `refID` form, `uint32` times used, `vsval` count of effects. An effect is `refID` effect, `float32` magnitude, `uint32` duration, `uint32` area, `float32` price |
| 6 | Weather | The first six `refID`s (climate, weather, previous weather, two unnamed, region weather) and three `float32`s (hour, start, transition). The rest is undocumented |
| 1001 | Papyrus | [ESS Papyrus](ess-papyrus.md) |

### Story manager tables

Read from the game's save code.

Table 107 holds, in this order:

1. The priority events, the other waiting events, the starting quests, the running quests, and the
   stopping quests. Each list starts with a `uint32` count, and a quest is a `refID`.
2. The pending fragments: a `vsval` count of quests, then for each a `refID`, a `vsval` count, and
   pairs of a `uint32` stage and a `uint32` log entry number.
3. One byte: the [start-game pass](../quests/story-manager.md#start-game-pass) of the new game is
   done.

Table 111 holds a `uint32` for the next event number, a `vsval` count, and the events that have not
reached the queue.

An event is a `uint32` number, the `uint32` event code, a `uint32` count of members, and per member
a `uint32` type and a value. Types 0 (reference), 1 (form), 2 (location), and 4 (keyword) have a
`refID`; type 3 is a 4-byte number. A saved reference or form that no longer exists becomes empty.

## Confirmed on real data

22 saves of the game, all header version 12, form version 78, and LZ4, show:

- The offsets of a compressed save count from the start of the body in the file, as if the two
  length words were not there.
- The tables hold 9, 14, and 6 entries, and `globalDataTable3Count` says 5.
- Every ref id has kind 0, 1, or 2. None has kind 3.
- The Papyrus table uses 4-byte string indices and 8-byte ids
  ([Papyrus](ess-papyrus.md#confirmed-on-real-data)).

Not confirmed yet: that light plugin ids decode as `0xFE`, 12-bit index, 12-bit object id.
