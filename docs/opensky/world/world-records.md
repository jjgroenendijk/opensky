---
type: Subsystem
title: World records in OpenSky
description: How OpenSky builds a cell from WRLD, CELL, and STAT, follows parent worldspaces, and
  draws a city world from its parent.
tags: [format, plugin, records, worldspace, cell, reference]
---

# World records

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/world-records.md).
How a cell becomes a scene is on [cell scene](cell-scene.md).

## WRLD

OpenSky draws no terrain in a world with `DATA` flag `0x10`. A cell's `LAND` there only
collides ([walk mode](walk-mode.md#terrain-collision)).

OpenSky walks up the parents while the `PNAM` flag is set, and stops at a cycle.

The cells of the `0x7F` cities (and `RiftenWorld`) have no `LAND` record, observed with
`openskycli cell` on the install. OpenSky draws the parent's `LAND` at the same grid cell when
a cell has none.

## CELL

OpenSky looks for an interior cell in its block and sub-block first, then in all other type-2
and type-3 groups.

## STAT

The decoder reads `OBND`, the `MODT` and `MODS` that follow `MODL`, `DNAM`, and `MNAM`.

## How the game uses the worldspace extras

OpenSky centres the loaded grid on `WCTR`. A `coc` to a cell outside the area ends at the area's
corner, on the ground there.

A save whose interior cell is gone or does not build, or whose worldspace no plugin has any more,
puts the player at the game's fallback spot: `RiverwoodInnCenterMarker`, else cell 0, 0 of
`Tamriel`. Neither a saved place nor the fallback spot is moved into the `WCTR` area. A saved place
in a square without a `CELL` record is not treated as missing.
