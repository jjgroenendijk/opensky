---
type: Subsystem
title: Leveled lists reading
description: How OpenSky reads the entries and the other fields of LVLN, LVLI and LVSP records.
tags: [format, plugin, leveled, actors, items]
---

# Leveled lists reading

The layout of the records and the pick rules are on
[the Skyrim page](../../skyrim/formats/leveled-lists.md).

OpenSky reads `LVLO` the game's way, and accepts the 8-byte form with a count of 1.

## Other fields

OpenSky also reads `OBND`, the `LLCT` entry
count (advisory; the decoded entries count), `MODL`, and `LVLG`, a `GLOB` that overrides the
chance none.
