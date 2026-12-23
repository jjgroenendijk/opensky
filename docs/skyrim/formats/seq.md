---
type: File Format
title: Start-game quest lists
description: The Data/Seq/<plugin>.seq files that list the quests whose dialogue a plugin loads at
  once.
tags: [format, quest]
---

# Start-game quest lists

A `.seq` file lists start-game-enabled quests of one plugin. The game reads it while it loads that
plugin's records. When it reads the response group under a `DIAL` topic, it reads the responses at
once if the topic's quest is in the list, and skips the group for now otherwise. The skipped
responses are [read later](#the-late-read). Nothing else reads the list: a start-game quest missing
from it still starts, because the Start Game Enabled flag alone decides that ([start-game
pass](../quests/story-manager.md#start-game-pass)). The Creation Kit writes the file.

Sources: UESP, "Skyrim Mod:Mod File Format/QUST" (flag 0x0001, Start Game Enabled), and the
Creation Kit wiki, "Generate SEQ File". The layout below was confirmed on the install.

## Location

The file sits in the virtual file system at `seq\<plugin stem>.seq`, such as
`seq\Skyrim.seq` for `Skyrim.esm`. It is a loose file or an archive entry, like any other
data file. A plugin without the file has no list.

## Layout

The file is a bare array of little-endian `uint32` FormIDs. There is no header and no count.
Each FormID uses the master indexes of the plugin that owns the file, the same way the
plugin's records do. `Dawnguard.esm` has masters `Skyrim.esm` and `Update.esm`, so a FormID
with the top byte `02` names a Dawnguard record.

`HearthFires.seq` breaks this rule. Its 7 quests are `HearthFires.esm` records with the top byte
`02`, but the file writes them with `01`, which the master list maps to `Update.esm`. The file seems
to have been written when `HearthFires.esm` had one master. The game reads the IDs through the
normal master list, so they match no topic's quest. The 7 quests count as not listed, and their
responses are read late. There is no error.

A file whose size is not a multiple of 4 is read as whole IDs, and the rest is ignored.

## The late read

The game reads the skipped responses of a quest at two moments:

- When the quest starts. A background task reads the responses of all its topics from every plugin,
  in load order. This also covers a new game, and quests that start after a load.
- While a save loads, for every quest that is starting, running, or stopping.

After a quest has stopped and nobody speaks its lines, its responses are freed. The next start reads
them again.

No lasting difference was found between a quest in the list and one that is not: both have the same
responses in the same order. For a short time after a quest starts, a topic most likely still has no
responses. This read does not explain the reports by modders of dialogue that stays dead when a
`.seq` file is missing.
