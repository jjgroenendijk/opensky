---
type: Game Behaviour
title: Sky and water
description: Which worldspaces get a sky, which cells get water, and what the vanilla interior water data holds.
tags: [engine, rendering, sky, water, environment]
---

# Sky and water

## Sky

A worldspace without the "no sky" flag gets a sky.

## Water

A cell gets water only if it is an exterior, its `DATA` has the "has water" flag, it has a grid,
and its height resolves to a finite number. The cell's own height and water type override the
worldspace defaults, which come down through parent worldspaces. The special "no water" height
gives nothing.

An interior has no grid and no worldspace to inherit from. Its water height is the cell's
`XCLW` height. `DATA` has the "has water" flag and `XCLW` is a finite height, not the "no water" value.

In `Skyrim.esm`, 175 interiors set the
flag. 104 store the "no water" value, and the other 71 all store exactly 0.0, the editor
default. Their visible water is placed water activators (`ACTI` with `WNAM`) at other heights.
For example, `RiftenRaggedFlagon` has its floor near -130 and placed water at -150, so a plane
at 0 would flood the room. `RiftenFishery` has placed water at 0, so a plane there would draw it
twice.
