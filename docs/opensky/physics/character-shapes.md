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

In OpenSky the walk controller moves the game's three capsules as one rigid shape. It turns the
shape with the heading and tilts it with the ground tilt of the last step. The end capsules carry the
body: on the land, the feet are where the higher end rests, and on collision shapes the solver finds
the place. The step rule starts at the tip of the body capsule
([steps](../../skyrim/physics/ground-and-water-contact.md#steps)). A ridden horse walks with the same
shape and leans in the same way.

A trigger volume tests the same parts. The use-key ray meets a row of balls along the body capsule.

So an escort horse stops with its nose at the prisoner cart instead of walking its head through
it, and a low beam its legs pass under stops its back. The cart's bodies are on the props layer,
and the game's character layer collides with the props layer, so the cart blocks a horse that
does not tow it ([vehicles](../world/vehicles.md)).

`openskycli game state packages <ref>` shows the shape under `movement`: `capsuleRadius` and
`capsuleHeight` for an upright body, and `endRadius`, `endOffset`, `bodyRadius`, `bodyHeight`,
and `bodyHalfLength` for a long one.

The bound loads off the main actor; a mover that starts before it is ready walks with the upright
capsule alone until its next move.
