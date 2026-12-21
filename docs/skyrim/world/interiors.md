---
type: Game Behaviour
title: Interior door transitions
description: What an interior cell holds, and how a door's teleport target and its cell are found.
tags: [engine, world, interior, door, streaming]
---

# Interior door transitions

One path covers both directions: outside to inside, and inside to outside. The record fields
(`CELL`, `REFR` `XTEL`) are on the [world records](../formats/world-records.md) page.

## Building an interior

The `DATA` interior flag must be set.

An interior scene has no terrain and no distant LOD. It shows a sky only when its cell flags ask
for one ([sky modes](../sky/modes.md)). Its lighting comes from `XCLL`
and the lighting template, plus its own lights (see [lighting](../formats/lighting.md)).

Water in an interior is mostly placed water meshes. A cell water plane is drawn only for a
height an author set on purpose (sky and water).

Room bounds are occlusion data, so they never become trigger volumes ([trigger
volumes](../physics/trigger-volumes.md)).

## Finding the target

Exterior teleport doors are persistent. `Skyrim.esm` stores them under the worldspace's persistent
cell, not in the grid cell where they stand. The builder takes each such door's position, finds its
real cell by dividing by 4096 and rounding down, and adds the door to A door's real cell is its
position divided by 4096, rounded down.

An exterior target is in the worldspace whose world children group holds it, so the
Whiterun gate leads into `WhiterunWorld` and back to `Tamriel`.

FormIDs resolve over the whole load order, so a door in one plugin may lead into a cell of
another. A door into another worldspace changes the streamed worldspace
([cell streaming](cell-streaming.md#changing-worldspace)).
