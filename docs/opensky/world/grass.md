---
type: Subsystem
title: Procedural grass
description: How OpenSky places grass from land textures, keeps it the same on every rebuild, and batches it
  on the GPU.
tags: [engine, world, grass, terrain, streaming]
---

# Procedural grass

The game's grass rules are on [the Skyrim page](../../skyrim/world/grass.md). The patches, the
texture shares, and the chance per point follow the game. The random numbers are OpenSky's own.

## Same result every time

Each point's seed depends on the cell X and Y, the `LAND` and `GRAS` FormIDs, the patch, the texture
slot, and the point's row and column. Random numbers come from SplitMix64. Swift's `Hasher` is never
used, because it changes per run. So a cell rebuilt later gives exactly the same grass in the same
order, whatever order cells load in. Neighbor cells get different seeds, so the pattern does not
repeat. A worldspace with "no grass" gets none. Interiors and cells with no land get none.

## Drawing

Grass is grouped by type. Each model loads once. Groups with the same mesh and texture are merged
across all loaded cells, so one grass type is one instanced draw. Grass belongs to its cell and
leaves with it.

With "fit to slope", the model's up axis follows the land normal, then the random turn is applied
around it.

OpenSky sways grass by the game's wind rule. the INI multiplier. Grass fades from 70% of the draw
distance, through alpha test, so it does not pop. A grass vertex's alpha is its wind weight, 0 at
the root. It is not opacity, so the alpha test reads only the texture.

Each frame, grass is filtered in this order:

1. The density key against the user's density (0 to 100%).
2. Camera distance, 512 to 16,384 units.
3. The view frustum, with bounds grown for sway.
4. A hard cap of 16,384 instances.

The cap drops only for that frame, and each reason is counted. Grass receives sun shadows and
fog. It does not cast shadows and ignores point lights, because small alpha-tested blades would
cost too much there.

The water rule names come from xEdit. How edges compare is OpenSky's reading. Unknown values
pass.
