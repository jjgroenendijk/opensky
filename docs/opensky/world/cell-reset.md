---
type: Subsystem
title: Cell reset
description: How OpenSky stores cell departures, saves them, and orders the reset events.
tags: [engine, world-state, papyrus]
---

# Cell reset

The game's rules are on [the Skyrim page](../../skyrim/world/cell-reset.md).

## When a cell resets

When a cell stops being resident, OpenSky stores the game hour on the player, one entry per
`CELL` record. Two worldspaces can have a cell at the same grid coordinates, such as a city and
the land around it, so the coordinates alone do not name a cell.

A cell with an encounter zone uses the hours of the zone. OpenSky counts the player as inside a zone
while at least one of its cells is resident. The hour of departure is noted when the last one goes.
The record `NoZoneZone` counts as no zone.

The departures are saved in the `CRST` chunk
([save chunks](../formats/save-world-chunks.md#crst-cell-resets)).

When a reference holds a quest item, OpenSky finds what its leveled lists gave from the player
level the reference froze ([leveled lists](../../skyrim/items/leveled-lists.md)). It takes those
items out, as far as they are still there, and rolls the lists again at the player's level now.

## A script reset

OpenSky marks the entry of the `CELL` record, so the cell need not be loaded.

## Scripts

OpenSky queues `OnReset` after the attach events.
