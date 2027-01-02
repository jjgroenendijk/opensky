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

Each loaded cell with heights gets its land as four fixed bodies, one for each quadrant, on the
ground layer (17). Each is a height field in a tree of its own. Characters, rays, and loose bodies
all meet this one shape; no lookup of the land height stands in for it. A character and a loose body
meet its triangles with their radius, and a ray meets the triangles themselves.

| Property | Value |
| --- | --- |
| Heights of one field | 17 by 17, in squares of 128 units |
| Split of a square | Always from the south-west to the north-east corner, not alternating |
| Surface | 0.875 units below the heights of the record |
| Triangle radius | 0.005 Havok units, about 0.35 units |
| Friction | 2.5 |
| Material | None on the triangles. It comes from the land texture at the point of the hit |
| [Welding](../formats/nif-collision.md) | One-sided, made in the background when the cell loads |

The land has no holes. The
game does not read the worldspace's "no landscape" flag or a quadrant's hidden flag for it. Both
hide only the drawn land. In a "no landscape" world:

- the land body still takes part in collision;
- a lookup of the land height gives -2048;
- an arriving player is not lifted to the land height plus 32;
- the use key skips a hit on hidden land;
- the [local map](../ui/local-map.md) takes its box from the fixed bodies in place of the land.

## Movable bodies

A solid body whose Havok data says it can move is simulated as a [dynamic rigid
body](dynamic-bodies.md).

In the game, NPC character bodies live in the same simulation as the movable bodies
([walk mode](../world/walk-mode.md#who-moves-the-capsule)).
