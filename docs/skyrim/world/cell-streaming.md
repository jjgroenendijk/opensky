---
type: Game Behaviour
title: Cell streaming
description: The size of an exterior cell, the grid of cells the game keeps loaded, the order in which it queues a model's files, and how a child worldspace shares data.
tags: [engine, world, streaming, esm, concurrency]
---

# Cell streaming

## Cell coordinates

One exterior cell is 4096 world units. Cell `(x, y)` covers world X from `x * 4096` up to (not
including) `(x + 1) * 4096`, and the same for Y ([coordinates](coordinates.md)).

The coordinate is the floor of `position / 4096`, rounding down, not toward zero. A camera at
X = -1 must land in cell -1, not cell 0. Rounding toward zero would put every position just below
zero in cell 0, which is wrong for the whole negative quarter of the world.

## The desired grid

`uGridsToLoad` in the `[General]` section of the Skyrim INI is the full side length of the grid.
It is always odd in the game, and 5 by default (<https://ck.uesp.net/wiki/UGridsToLoad>). So the
desired grid is the `(2 * radius + 1)` squared cells around the center, where the radius is
`(uGridsToLoad - 1) / 2`, which is 2: 25 cells by default. An even side rounds down, so 6 loads
the same grid as 5.

A cell that leaves the grid [stays in memory](cells-in-memory.md) for a while.

## Warm-up

The game loads the textures in full when a reference's 3D load job starts. It queues the files of
a model in this order ([model texture hashes](../formats/records.md#model-texture-hashes)):

1. the textures a model's `MODT` names, found by their
   [resource IDs](../formats/bsa.md#resource-ids) in the archives;
2. for each addon node index, that node's textures, `MODS` texture sets, and model, unless the
   node is always loaded;
3. the textures of each `TXST` in the model's `MODS`;
4. the model file.

## Changing worldspace

A child worldspace takes some data from its parent, as its `PNAM` flags say
([world records](../formats/world-records.md)). WhiterunWorld draws Tamriel's distant LOD and
shows Tamriel's map.
