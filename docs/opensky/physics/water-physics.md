---
type: Subsystem
title: Water volumes, currents, and floating bodies
description: The values OpenSky chose for water boxes, current units, and the maximum speed in a current, and how to read the water state from the command line.
tags: [engine, physics, water]
---

# Water volumes, currents, and floating bodies

The game's rules are on [the Skyrim page](../../skyrim/physics/water-physics.md).

A cell with no land to measure gets a box 4096 units deep
([unverified values](../unverified-values.md)).

[WARNING] The centre, point, and radius of kind 1 and 3 currents are read as Havok units, like the
velocities. No vanilla reference stores one, so this is not checked
([unverified values](../unverified-values.md)).

[WARNING] The maximum speed is the actor's swim speed while it swims and its run speed otherwise.
The game's exact choice is not known ([unverified values](../unverified-values.md)).

## Checking it in the game

`openskycli game state impulses` shows `playerWater`: the surface, the current, and the push
of the last step, and whether the water is dangerous.
