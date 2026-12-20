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
cell.

The departures are saved in the `CRST` chunk
([save chunks](../formats/save-world-chunks.md#crst-cell-resets)).

## A script reset

OpenSky
finds an exterior cell's grid square in its `CELL` record (`XCLC`), so the cell need not be
loaded.

## Scripts

OpenSky queues `OnReset` after the attach events.
