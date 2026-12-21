---
type: Subsystem
title: Interior door transitions
description: How OpenSky builds an interior cell, resolves a door's teleport target, and pauses and resumes
  exterior streaming around a transition.
tags: [engine, world, interior, door, streaming]
---

# Interior door transitions

The game's rules are on [the Skyrim page](../../skyrim/world/interiors.md). One path covers both
directions: outside to inside, and inside to outside.

## Building an interior

The builder finds the interior `CELL` through its block and sub-block groups (see
[finding an interior cell](world-records.md#cell)), then reads its
persistent and temporary children the same way as an exterior cell.

An interior scene has no terrain and no distant LOD. It draws a sky only when the cell asks for one
([sky modes](../sky/modes.md)).

The room markers and portals become a graph, and the renderer skips the rooms the camera
cannot see ([room and portal culling](../rendering/room-portal-culling.md)).

## Finding the target

When a scene is built, each drawable `DOOR` reference with an `XTEL` is kept with its position
and target. So the main thread can pick a door without reading plugin bytes.

The builder takes each exterior teleport door's position, finds its real cell, and adds the door to
that cell. The same rule picks the exterior cell to return to.

The transition is built on the same serial queue as cells:

1. Read the source `REFR` and its exact 32-byte `XTEL`.
2. Read the target `REFR`. Its base must be a `DOOR`.
3. Find the target's interior `CELL`, or work out the exterior cell from its position.
4. Build that cell, and return the scene with the `XTEL` position and rotation, and the
   worldspace of an exterior target.

A door into another worldspace changes the streamed worldspace
([cell streaming](cell-streaming.md#changing-worldspace)).

## Activation and streaming

A door is activated through the normal [interaction](interaction.md) target. Only an
"Open" target starts a transition, and it passes the exact door that was looked at. The same path
works for the return door.

While the transition builds, the current scene stays live. On arrival in an interior:

- The renderer swaps to the one interior scene.
- The camera moves to the `XTEL` position, with pitch from rotation X and yaw from rotation Z.
  Roll is ignored.
- The exterior cells stay in memory, but streaming stops: no grid changes, builds, LOD builds,
  or unloads.

On return, the target exterior cell is built or reused, streaming resumes around the new
position, and the normal grid rules remove old cells.

`openskycli interior` walks out, in, and back through the nearest door, and draws the arrival
view ([CLI](../tools/cli.md)).
