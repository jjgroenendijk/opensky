---
type: Subsystem
title: Exterior water records in OpenSky
description: How OpenSky draws exterior water planes from CELL, WRLD, and WATR fields, and which
  fields it skips.
tags: [format, plugin, water, cell, worldspace]
---

# Exterior water records

The record fields and the game's rules are on [the Skyrim page](../../skyrim/formats/water.md).

OpenSky draws exterior water as one flat plane per cell. The Skyrim page lists the record
fields it reads for that plane.

## CELL

A cell without the has-water bit has no plane.

## WRLD defaults and parents

OpenSky follows parents by FormID and stops on a loop.

## Distant water

The planes cover the area of the worldspace's `lodsettings` file, less the bounding box
of the loaded cells, which draw their own water. Without these planes, the distant sea
would show bare seabed.

## WATR colors and surface

OpenSky reads only the two `DNAM` sizes of 228 and 232 bytes and skips any other. OpenSky does
not read the rest of `DNAM` that xEdit names.

The [water renderer](water.md) uses `ANAM` opacity and `NAM0` linear velocity.
A cell with a missing or unknown `WATR` gets fixed fallback colors.

OpenSky reads `NNAM` in the same way.

Real data check: `WhiterunExterior17` gives one plane.
