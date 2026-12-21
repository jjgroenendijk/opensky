---
type: Subsystem
title: Riding
description: Values OpenSky chose for riding without a source, and how it holds the mount while ridden.
tags: [engine, player, animation]
---

# Riding

The game's riding rules are on [the Skyrim page](../../skyrim/world/riding.md).

## Steering

The mount runs through a second locomotion bridge.

[INFO] The drain rule for a horse and the meter swap are OpenSky's reading; no source states
them.

The mount is taken from its AI packages and its graph runner while ridden, and given back on
the dismount. A mount that dies or unloads drops the rider at once.

## Values OpenSky chose

- [INFO] The ridden mount's capsule (radius 40, height 160) is OpenSky's value.
- [INFO] The camera eye sits the player's standing eye height above the saddle.
- [INFO] A dragon rider locks the nearest actor within 7500 units
  ([combat assist](../../skyrim/combat/assist.md#flying-mount-lock)); Switch Target looks 60 degrees
  off the view centre. A driven actor slower than 0.5 units per second
  stands. A race without mount data dismounts at the mount's feet; the height of a
  dismount offset is not used. All are OpenSky's values.

The game's value for the mount's body and the camera is in [the Skyrim page](../../skyrim/world/riding.md).
