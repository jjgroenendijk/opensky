---
type: Game Behaviour
title: Static collision world
description: How the game finds the shapes near a body, where it takes a surface material from, and which simulation holds movable bodies and characters.
tags: [engine, world, collision, nif, streaming, spatial-index]
---

# Static collision world

## Surface material

The NIF stores a Havok material value,
which is a hash of a Creation Kit material name ([material types](../formats/material-type.md)).
A NIF shape has one material for all its geometry.

## Spatial index

In the game, a broad phase first pairs bodies by their bounding boxes. Each static mesh is a
compressed triangle mesh inside its own bounding volume tree, and each cell's land is built into
such a tree too. A moving body is tested only against the triangles whose boxes overlap its box,
never against a whole shape.

## Movable bodies

A solid body whose Havok data says it can move is simulated as a [dynamic rigid body](dynamic-bodies.md).

In the game, NPC character bodies live in the same simulation as the movable bodies
([walk mode](../world/walk-mode.md#who-moves-the-capsule)).
