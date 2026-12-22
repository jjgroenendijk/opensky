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

## Land

Each loaded cell with heights gets a land body: four height fields, fixed, on the ground layer. The
game does not read the worldspace's "no landscape" flag or a quadrant's hidden flag for it. Both hide
only the drawn land. In a "no landscape" world:

- the land body still takes part in collision;
- a lookup of the land height gives -2048;
- an arriving player is not lifted to the land height plus 32;
- the use key skips a hit on hidden land;
- the [local map](../ui/local-map.md) takes its box from the fixed bodies in place of the land.

## Movable bodies

A solid body whose Havok data says it can move is simulated as a [dynamic rigid body](dynamic-bodies.md).

In the game, NPC character bodies live in the same simulation as the movable bodies
([walk mode](../world/walk-mode.md#who-moves-the-capsule)).
