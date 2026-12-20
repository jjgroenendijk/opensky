---
type: Game Behaviour
title: Coordinates, units, and REFR rotation in the game
description: The game's world axes and unit, the 4096-unit cell, how a placed reference
  stores its position and euler angles, and the rotation order measured on Skyrim.esm.
tags: [coordinates, math, refr, rotation]
---

# Coordinates + units

## World space

World space is right-handed and Z-up (+X east, +Y north, +Z up), with 1 unit = 1.428 cm
(~70 units/m, exterior cell = 4096 units ~ 58.5 m).

Refs: Creation Kit wiki "Unit" (1 unit = 0.0142875 m, cell = 4096 units);
UESP Skyrim Mod:Mod File Format/REFR (DATA = 6 floats, radians).

## REFR euler rotation — order + sign

Storage (observed + UESP REFR): DATA = posX, posY, posZ (units), rotX, rotY, rotZ,
radians, world axes.

Probe observations over vanilla `Skyrim.esm` Tamriel exterior cells and their temporary
REFRs:

- Every position inside its cell's `[grid*4096, grid*4096+4096)` X/Y square ->
  confirms +X/+Y axis mapping, 4096-unit cell, grid labels.
- Every rotation component within [−2π, 2π]; none outside -> radians, not degrees.
- 35% of refs rotate about Z only; X/Y components cluster near 0 (terrain-tilt sized) ->
  Z is the yaw/up axis.
- `WhiterunExterior01` at grid (4,−3), matching UESP's documented Whiterun location.

Angles are negated in a right-handed space: Bethesda angles turn clockwise viewed from the
positive axis end (left-handed sign in a RH space). xEdit displays REFR angles as clockwise
degrees. Order X·Y·Z with Z innermost: the yaw turns the model first, then Y and X tilt it about
the world axes.

The order was measured on `Skyrim.esm`, not taken from a source. Road pieces
(`RoadChunk*`, `Landscape\Roads`) lie flat on the terrain, so a correct placement puts their
corners on the `LAND` height field. Over the 1,392 road pieces with an X or Y angle above
0.15 rad, the spread of corner height minus terrain height was:

| Order | Median | Mean |
| --- | --- | --- |
| `Rx(−x) * Ry(−y) * Rz(−z)` | 10.7 | 38.1 |
| `Rz only`, tilt ignored | 13.6 | 38.1 |
| `Rz(−z) * Ry(−y) * Rx(−x)` | 23.4 | 45.5 |
| `Rz(z) * Ry(y) * Rx(x)` | 23.8 | 48.0 |
| `Rx(x) * Ry(y) * Rz(z)` | 30.2 | 51.7 |

Only this order fits better than ignoring the tilt. OpenMW uses `Rz(−z) * Ry(−y) * Rx(−x)` for
Morrowind, which is why that order was tried first. In Skyrim it tips tilted rocks and logs the
wrong way, which shows on the Helgen road. Objects that turn about Z only, such as city
walls, look the same under every order, so they cannot check it.
