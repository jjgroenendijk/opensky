---
type: Game Behaviour
title: Coordinates, units, and REFR rotation in the game
description: The game's world axes and unit, the 4096-unit cell, how a placed reference
  stores its position and euler angles, and the rotation order.
tags: [coordinates, math, refr, rotation]
---

# Coordinates + units

## World space

World space is right-handed and Z-up (+X east, +Y north, +Z up), with 1 unit = 1.428 cm
(~70 units/m, exterior cell = 4096 units ~ 58.5 m).

Refs: Creation Kit wiki "Unit" (1 unit = 0.0142875 m, cell = 4096 units);
UESP Skyrim Mod:Mod File Format/REFR (DATA = 6 floats, radians).

## REFR euler rotation — order + sign

Storage (UESP REFR): DATA = posX, posY, posZ (units), rotX, rotY, rotZ,
radians, world axes.

The axes are +X east and +Y north, a cell is 4096 units, and a reference's grid is its position
over 4096, rounded down. Rotations are in radians, and Z is the yaw (up) axis.

Angles are negated in a right-handed space: Bethesda angles turn clockwise viewed from the
positive axis end (left-handed sign in a RH space). xEdit displays REFR angles as clockwise
degrees. Order X·Y·Z with Z innermost: the yaw turns the model first, then Y and X tilt it about
the world axes.

Road pieces show the order: with it, their corners lie on the `LAND` height field.
