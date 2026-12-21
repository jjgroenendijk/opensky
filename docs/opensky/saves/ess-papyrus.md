---
type: Subsystem
title: Skyrim save Papyrus table in OpenSky
description: How OpenSky reads and writes global data table 1001.
tags: [format, save, ess, papyrus]
---

# Skyrim save Papyrus table in OpenSky

The table layout is on [the Skyrim page](../../skyrim/formats/ess-papyrus.md).

The table has two sets of field widths. An early save has a 2-byte string count, 2-byte string
indices, and 4-byte ids. A save with VM version 6 has a 4-byte string count, 4-byte string
indices, and 8-byte ids. OpenSky tries the widths that fit the VM version first, then the others
(also 2-byte indices with 8-byte ids), and keeps the first that reads cleanly. It names
the values of an instance by member order, and drops an instance whose count fits neither the
script's own members nor the whole parent chain.

The string in an instance's data block is the name of its script state, and an empty string is the
empty state. UESP calls the field a type. In a real save it holds names such as "waiting" and
"inactive", and is empty for most instances.

OpenSky reads the stack data only to count the stacks and name the script each one runs. The
numbers of a `QuestStage` stack owner and of the lists after the stacks keep their width in
both sets.

After the stacks come the queued unbinds and the table's second part, 21 lists of timers and
event registrations. OpenSky skips them to the last byte of the table, to prove that the read
stayed in step. List 4a has no known layout; it was empty in all 22 real saves.

Where UESP leaves the layout open, the stack read stops and the table records
`partial(blockedBy:)` for the data after the variables only. Scripts, instances, and variables
read before it stay complete.

## Writing

The writer writes VM version 4 with 4-byte ids. Strings go in the string table in the
order first used. It writes the scripts and instances it is given, no references, arrays,
or active scripts, and next active id 1. Each instance's two unknown words are 0 and its
last byte is 0. The data block holds the instance's state name. After the data blocks come six
zero words (function messages, the two suspended stack lists, an unknown word, unknown ids, and
queued unbinds), the `int16` save file version 1, and 21 zero array counts. The save file version
is not confirmed.
