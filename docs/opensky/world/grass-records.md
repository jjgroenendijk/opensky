---
type: Subsystem
title: Grass records in OpenSky
description: How OpenSky reads GRAS records and loads their textures.
tags: [format, plugin, records, grass, terrain]
---

# Grass records in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/grass.md).

OpenSky keeps any water rule value other than 0 to 7 as unknown.

A `DATA` of any other size than 32 bytes is an error. A record with no `DATA` or no `MODL` is
kept, so a cell can count it and skip it. A `GNAM` shorter than 4 bytes is an error, not a null
reference.

OpenSky's cell warm-up asks the disk for the `MODT` textures and the grass model with the other
files of the cell.
