---
type: Subsystem
title: Locations (LCTN, LCRT, CELL XLCN)
description: How OpenSky reads location records, finds a cell's location, and sets an editor location.
tags: [format, plugin, records, locations, formid, quests]
---

# Locations (LCTN, LCRT, CELL XLCN)

The record layouts are on [the Skyrim page](../../skyrim/formats/locations.md). This page holds
what OpenSky does when it reads them.

## Single fields

The world marker and the horse marker are FormIDs of the plugin that wrote the location, so
`LocationStore` resolves them with that plugin's masters. The radius of the world marker has no
reader.

## Packed arrays

OpenSky reads whole elements only and ignores a partial tail.

### Persistent references

OpenSky reads every persistent reference of the load order once, at load
([Find Matching Reference](../../skyrim/quests/alias-search.md#find-matching-reference)). It finds a
reference's cell there, so it does not use these lists.

## Cell link

The location of the cell's encounter zone counts first
([the title rule](../../skyrim/ui/local-map.md#title)). A cell without its own `XEZN` takes the
worldspace's. `CellLocationResolver` holds the order for the map title, conditions, and music.

Then OpenSky reads `XLCN`, and then the cell lists. When two locations list one cell, the one
deeper in the `PNAM` chain wins, so a town wins over its hold. [WARNING] That tie rule is
inferred, not taken from an open spec.

A cell that no location claims takes its worldspace's location, and has no location when the
worldspace names none. Without this step no story manager scene under `RiftenCityScenes` can
start.

## Editor location

OpenSky takes the location named in a unique actor's `LCUN` or `ACUN` entry as the actor's
editor location. [WARNING] This is inferred from the data, not taken from an open spec. Any
other reference takes the location of the cell that holds its record.

OpenSky reads both `ACUN` and `LCUN`.

Story-manager branches depend on this. Without an editor location no Riverwood conversation can
start.

## Cleared state

The game's rules are on [the Skyrim page](../../skyrim/quests/cleared-locations.md). The cleared and
ever cleared flags are script state on the location's key. The hour of a death is script state on
the actor, `deathHour`. The bridge runs the boss check at a boss's death, after a resurrect, and for
each boss that a cell reset brought back. The last case runs after the scripts attached.

A quest's location fill calls `isClearedThisHour`. The bridge remembers the game hour of each
location's last such check, and does not save it. So the first fill after a load checks again.

## Quest aliases

OpenSky fills an alias that names one `LCTN` directly with that location. The save file stores
these fills in the `QLOC` chunk, separate from the `QALS` chunk for reference aliases. Older
readers can then skip `QLOC`. See [OpenSky save](../formats/save-world-chunks.md).
