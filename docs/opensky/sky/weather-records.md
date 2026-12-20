---
type: Subsystem
title: Weather records in OpenSky
description: How OpenSky decodes WTHR, CLMT, and REGN, folds old cloud fields, and names a place
  from RDMP.
tags: [format, plugin, records, weather, climate, region]
---

# Weather records (WTHR, CLMT, REGN)

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/weather.md).

## WTHR

With fewer than four full `DALC` fields, OpenSky has no time-of-day mapping and ignores them all.

OpenSky folds the older cloud fields into the layers in the same way.

A `NAM0`, `FNAM`, or `DATA` of an unknown size is tallied.

## CLMT

OpenSky's choice for the global of a `WLST` entry is on the [weather runtime](weather.md)
page.

## REGN

OpenSky remembers the type of the last `RDAT` and gives the next fields to it.

OpenSky keeps the `RDOT` field raw.

OpenSky reads the `RDGS` list and places no grass from it either. A list whose size is not a
multiple of 8 is left unread.

OpenSky uses the `RDMP` name for a save's location and for a map marker without a name. A save
asks the player's cell, and a marker asks the regions that hold its position. The last answer is
the `sDefaultCellName` setting, "Wilderness".
