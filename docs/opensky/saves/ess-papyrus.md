---
type: Subsystem
title: Skyrim save Papyrus table in OpenSky
description: How OpenSky reads and writes global data table 1001.
tags: [format, save, ess, papyrus]
---

# Skyrim save Papyrus table in OpenSky

The table layout is on [the Skyrim page](../../skyrim/formats/ess-papyrus.md).

OpenSky reads the table with 4-byte ids first and, only if that fails, with 8-byte ids. It names
the values of an instance by member order, and drops an instance whose count fits neither the
script's own members nor the whole parent chain.

OpenSky reads the stack data only to count the stacks and name the script each one runs.

Where UESP leaves the layout open, the stack read stops and the table records
`partial(blockedBy:)` for the stacks only. Scripts, instances, and variables read before
it stay complete.

## Writing

The writer writes VM version 4 with 4-byte ids. Strings go in the string table in the
order first used. It writes the scripts and instances it is given, no references, arrays,
or active scripts, and next active id 1. Each instance's two unknown words are 0 and its
last byte is 0. After the data blocks come six zero words (function messages, the two
suspended stack lists, an unknown word, unknown ids, and queued unbinds), the `int16` save
file version 1, and 21 zero array counts. The save file version is not confirmed.
