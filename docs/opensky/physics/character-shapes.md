---
type: Subsystem
title: Character shapes
description: How OpenSky gives a character an upright capsule, and a long body, such as a horse, its front and back.
tags: [engine, physics, actors, collision]
---

# Character shapes

The game's shapes are on [the Skyrim page](../../skyrim/physics/character-shapes.md).

## Upright bodies

An NPC walks with the upright capsule once its skeleton's bound has loaded. Before that, and for the
player, OpenSky uses the human capsule of radius 18 and height 128.

## Long bodies

In OpenSky a long body walks with three parts:

- A thin pivot capsule under the centre walks the ground. Its radius is the human 18 units, and it
  reaches up to the underside of the body capsule, 105.4 units for a horse. Its step height is
  the long body's step probe height, body radius + 31 × scale, 62.8 units for a horse.
- Each end sphere rides that same probe height above the ground under it, so an edge below the
  probe does not stop it, and a higher one does.
- The body capsule is a row of balls of its radius, no more than one radius apart.

Each step, the ends and the body balls slide with the planned move, and the largest push back
changes the move. Each part first rests where the collision pushes it out, and the move starts
there.

So an escort horse stops with its nose at the prisoner cart instead of walking its head through
it, and a low beam its legs pass under stops its back. The cart's bodies are on the props layer,
and the game's character layer collides with the props layer, so the cart blocks a horse that
does not tow it ([vehicles](../world/vehicles.md)).

`openskycli game state packages <ref>` shows the shape under `movement`: `capsuleRadius` and
`capsuleHeight` for an upright body, and `endRadius`, `endOffset`, `bodyRadius`, `bodyHeight`,
and `bodyHalfLength` for a long one.

The bound loads off the main actor; a mover that starts before it is ready walks with the upright
capsule alone until its next move.
