---
type: Subsystem
title: Start-game quest lists in OpenSky
description: How OpenSky parses .seq files and rejects a list whose byte count is not a multiple of
  4.
tags: [format, quest]
---

# Start-game quest lists

The `.seq` layout and the game's use of it are on [the Skyrim page](../../skyrim/formats/seq.md).

A byte count that is not a multiple of 4 is reported as a truncated list, and OpenSky's parser
rejects the whole file.

OpenSky parses the files.
