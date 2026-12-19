---
type: File Format
title: Start-game quest lists
description: The Data/Seq/<plugin>.seq files that list the quests whose dialogue a plugin loads at once.
tags: [format, quest]
---

# Start-game quest lists

A `.seq` file lists start-game-enabled quests of one plugin. The game reads it while it loads
that plugin's records. When it reads the response group under a `DIAL` topic, it reads the
responses at once if the topic's quest is in the list, and skips the group for now otherwise.
The skipped responses are read later; when is not confirmed. Nothing else reads the list: a
start-game quest missing from it still starts, because the Start Game Enabled flag alone
decides that ([start-game pass](../engine/story-manager.md#start-game-pass)). The Creation Kit
writes the file.

Sources: UESP, "Skyrim Mod:Mod File Format/QUST" (flag 0x0001, Start Game Enabled), and the
Creation Kit wiki, "Generate SEQ File". The layout below was confirmed on the install.

## Location

The file sits in the virtual file system at `seq\<plugin stem>.seq`, such as
`seq\Skyrim.seq` for `Skyrim.esm`. It is a loose file or an archive entry, like any other
data file. A plugin without the file has no list.

## Layout

The file is a bare array of little-endian `uint32` FormIDs. There is no header and no count.
A byte count that is not a multiple of 4 is reported as a truncated list, and OpenSky's parser
rejects the whole file.

Each FormID uses the master indexes of the plugin that owns the file, the same way the
plugin's records do. `Dawnguard.esm` has masters `Skyrim.esm` and `Update.esm`, so a FormID
with the top byte `02` names a Dawnguard record.

`HearthFires.seq` breaks this rule. Its 7 quests are `HearthFires.esm` records with the top
byte `02`, but the file writes them with `01`, which the master list maps to `Update.esm`.
The file seems to have been written when `HearthFires.esm` had one master. How the game reads
it is not confirmed. OpenSky parses the files, but no part of the engine uses the lists.

## Observed on the install

| Plugin | Quests |
| --- | ---: |
| `Skyrim.esm` | 330 |
| `Update.esm` | 3 |
| `Dawnguard.esm` | 51 |
| `HearthFires.esm` | 7 |
| `Dragonborn.esm` | 30 |
| `ccBGSSSE001-Fish.esm` | 10 |
| `ccBGSSSE025-AdvDSGS.esm` | 5 |

`ccQDRSSE001-SurvivalMode.esl` and `ccBGSSSE037-Curios.esl` have no file. Every file
decodes with no bytes left over. The runtime use is on the
[story manager](../engine/story-manager.md) page.
