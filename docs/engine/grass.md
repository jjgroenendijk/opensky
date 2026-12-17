---
type: Subsystem
title: Procedural grass
description: How OpenSky places grass from land textures, keeps it the same on every rebuild,
  batches it on the GPU, and where it differs from the original game.
tags: [engine, world, grass, terrain, streaming]
---

# Procedural grass

Grass is not placed by hand in Skyrim. It grows from the land textures:

```text
LAND BTXT/ATXT coverage -> LTEX GNAM (repeats) -> GRAS MODL + DATA
```

The records are on the [grass](../formats/grass.md) page. The patches, the texture shares, and
the chance per point follow the game. The random numbers are OpenSky's own.

## Placement

The game works on each quarter of the cell's `LAND` separately. A quarter has 17 x 17 vertices,
128 units apart. A patch is a 256-unit square centred on an odd vertex, 1, 3, ..., 15 on each
axis, so each quarter holds 8 x 8 patches. A patch's nine points are its centre vertex and the
eight vertices around it.

```mermaid
flowchart TD
    Q[Quarter] --> P[8 x 8 patches]
    P --> B[Base texture]
    P --> L[Layer slots 0 to 5]
    B --> G[First grasses of the texture's GNAM list]
    L --> G
    G --> D[Nine point densities]
    D --> C[Candidate points, kept by chance]
    C --> T[Height, slope, and water tests]
```

### Texture shares

- A layer's share at a vertex is its `VTXT` opacity as a byte, 0 to 255. A float above 1 is
  read as a percent and multiplied by 0.01 first.
- The layer number of an `ATXT` picks one of six slots. A number above 5 counts as 5. Only
  slots 0 to 4 have an opacity map, so slot 5 never grows grass.
- The base texture's share is `1 - (sum of the five layer bytes) / 255`.
- A layer counts for a patch only when one of its nine bytes is above 25.

### The grasses of a patch

The patch takes the textures in order: the base, then layer slots 0 to 5. Each texture gives the
first grasses of its `GNAM` list, in list order. The game's setting for the maximum grass types
per texture defaults to 2, but the game reads one grass more than it names, so a texture gives
up to 3 grasses. A patch holds at most 16 grasses in all.

Each of the nine points gets a density:

- For the base, 0 where its share is at or below the coverage threshold.
- For a layer, 0 where its byte is at or below `floor(threshold x 255)`.
- Otherwise the grass's `GRAS` density x 0.01.

The coverage threshold defaults to 0. A value at or below 0 counts as 0, and one above 1
becomes 0.9. A grass whose mean of the nine densities is below the threshold is dropped from
the patch.

### Candidate points

For one grass in one patch:

1. Points per side `n = min(floor(256 / 20), floor(256 / position range))`. A position range
   of 0, or one above 256, gives no grass.
2. The patch splits into `n x n` squares of `256 / n` units. Each point sits at its square's
   centre, moved by a random amount of up to half a square on each axis.
3. The chance to keep the point is the bilinear blend of the nine densities at the point.
4. The [terrain](terrain.md) triangle under the point gives the height and normal. A hidden
   cell quarter rejects the point.
5. Points outside the slope range are rejected. With a known water height, the grass's water
   rule applies; with none, nothing is rejected.
6. A kept point gets a random turn, a height change around scale 1, optional even scaling, the
   land's vertex colour, and random darkening.

Example: a position range of 30 gives `n = min(12, 8) = 8`, so 64 points per patch with
squares of 32 units. Over a texture with density 64 and full share, about 41 of them stay.

The game never reads a region's `RDGS` grass list for this
([weather records](../formats/weather.md#regn)).

## Same result every time

Each point's seed depends on the cell X and Y, the `LAND` and `GRAS` FormIDs, the patch, the
texture slot, and the point's row and column. Random numbers come from SplitMix64. Swift's
`Hasher` is never used, because it changes per run. So a cell rebuilt later gives exactly the same grass
in the same order, whatever order cells load in. Neighbor cells get different seeds, so the
pattern does not repeat. A worldspace with "no grass" gets none. Interiors and cells with no land
get none.

## Drawing

Grass is grouped by type. Each model loads once. Groups with the same mesh and texture are merged
across all loaded cells, so one grass type is one instanced draw. Grass belongs to its cell and
leaves with it.

With "fit to slope", the model's up axis follows the land normal, then the random turn is applied
around it.

In the game, grass always sways along world +Y, north and south, whatever the weather's wind
direction. A vertex moves by `S x 0.5 x alpha^2 x wave` along +Y, where:

- `S = min(5 + 120 x wind speed, 60)` times an INI grass wind multiplier, 1 by default; the
  wind speed is the weather's byte / 255, blended over a transition;
- `wave = 0.3 (sin(pi sin a) + sin(2 pi sin a)) + 0.2 cos(pi cos a)`;
- `a = 0.4 x (Tg - (x + y) / 128)`, with `Tg = seconds x 2 pi x GRAS wave period / 600`.

Example: wind speed 0.1 gives `S` = 17, so a blade tip with alpha 1 moves up to about 8 units.
OpenSky sways grass by this rule. The launcher's grass wind scale, 0 to 2, takes the place of
the INI multiplier. Grass fades from 70% of the draw distance, through alpha test, so it does not pop.
A grass vertex's alpha is its wind weight, 0 at the root. It is not opacity, so the alpha test
reads only the texture.

Each frame, grass is filtered in this order:

1. The density key against the user's density (0 to 100%).
2. Camera distance, 512 to 16,384 units.
3. The view frustum, with bounds grown for sway.
4. A hard cap of 16,384 instances.

The cap drops only for that frame, and each reason is counted. Grass receives sun shadows and
fog. It does not cast shadows and ignores point lights, because small alpha-tested blades would
cost too much there.

## Differences from the game

- The game seeds one random generator per cell with the cell's X times Y. OpenSky seeds each
  point on its own, so a cell's grass does not depend on the order of the draws.
- The maximum grass types and the coverage threshold always use the game's defaults. OpenSky
  reads no INI value for them.
- Height and color changes are symmetric around scale 1 and darken only. The game's exact spread
  is not known.
- The water rule names come from xEdit. How edges compare is OpenSky's reading. Unknown values
  pass.
- Normals are not updated after the wind bends a blade.
- The instance cap drops in scene order, not nearest first.
