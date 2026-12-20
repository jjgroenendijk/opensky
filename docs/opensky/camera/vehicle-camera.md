---
type: Subsystem
title: Camera on a vehicle
description: How to read OpenSky's seated look and cart view state from the command line.
tags: [engine, camera, player, vehicles]
---

# Camera on a vehicle

The game's rules are on [the Skyrim page](../../skyrim/camera/vehicle-camera.md).

- `openskycli game debug seatlook <yaw> [on|off]` sets the yaw offset and the cart view flag;
  `state player` shows them under `seatedLook`
  ([game commands](../tools/game-commands.md)).
