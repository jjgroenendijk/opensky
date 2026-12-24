---
type: Subsystem
title: Terrain mesh build
description: How OpenSky turns a LAND record into four terrain patches with blended texture layers, draws snow ground, places terrain, and fills in a missing LAND.
tags: [engine, world, terrain, rendering, esm]
---

# Terrain mesh build

The game's rules are on [the Skyrim page](../../skyrim/world/terrain.md).

A [LAND](land.md) record becomes up to four terrain patches, one per cell quarter. Each
patch has a base texture and up to eight blended layers. The splat pipeline draws them under the
cell's objects ([scene drawing](../rendering/scene-drawing.md)).

## Grid

OpenSky uses the height as the decoder gives it.

- Normals: `VNML` bytes divided by 127, then normalized. A missing or zero normal is up (0, 0, 1).
- Colors: `VCLR` bytes divided by 255. Missing is white.
- UVs: `(c, r) / 2`, so a texture repeats every 2 quads. The real game's tiling is not
  confirmed. This value looks right at Whiterun.
- Winding: two triangles per quad, `SW, SE, NE` and `SW, NE, NW`. That is counter-clockwise seen
  from above, the pipeline's front face.

## One patch per quarter

The cell splits into four 17 x 17 quarters that share the middle row and column (index 16):
0 south-west, 1 south-east, 2 north-west, 3 north-east.

`LAND` gives the base texture and the layer stack per quarter. So one mesh and one draw per
quarter match the format exactly. Neighbor quarters repeat the shared edge vertices at the same
positions, so there is no crack.

For each quarter:

- Layers are sorted by their `ATXT` layer number. This is the blend order.
- Each layer's sparse `VTXT` opacities are spread over the 17 x 17 grid. A `VTXT` position from
  0 to 288 is a row-major index into the quarter, which is the same order the vertices are
  written. A position out of range is dropped. Opacities are clamped to 0 to 1.
- Layer weights go into a per-vertex stream of two float4 values, at most 8 layers.

A land texture resolves through `LTEX` `TNAM` to `TXST` `TX00`. The path is normalized the same
way as NIF texture paths, so terrain and objects share one texture cache. A base texture whose
link is broken gives the fallback material. A broken layer is dropped with its weight, and the
other weights stay in line. The cell summary counts drawn and dropped layers.

A hidden quarter has no mesh, and it still collides ([walk mode](walk-mode.md#terrain-collision)).

## Normal maps

Each land texture's `TXST` `TX01` is its normal map. The base and every layer bind one, and the
splat shader blends the normal XY with the same layer weights as the color. Z is rebuilt from
XY. A missing normal map is a flat one, so that layer lights like the vertex normal.

Ray-traced shadows still test the vertex normal.

## Snow ground

OpenSky runs the pass as a compute step right after the opaque draw and the grass, with the
sunlight colour of mode 2. The scene pass splits there: it copies the colour and the depth, the
step changes the snow, and a second encoder draws the decals, the water, and the blended shapes
over the result. A scene with no snow land and no snow material skips the step. OpenSky keeps the
mask in the scene colour's alpha: an opaque pixel with snow stores minus its mask, and any
alpha below 0.5 means snow. OpenSky fogs and scales each surface in its own shader, so the pass
first takes the pixel's fog and scale out, then puts them back. The launcher's "Snow subsurface"
switch turns it off, and `state frame` reports it under `postEffects` as `snowSubsurface`.

The pass also adds the grey of the rim and the point lights' specular, times the mask, before it
puts the fog back. The surface shader passes that grey to it in the same alpha: the bits of the
half float hold the mask in 120 steps and the grey in 8 bits. The pass leaves the plain mask.

When the pass does not run, and on a blended shape, the surface shader adds that grey itself, also
to the stored colour value and before the fog. The screen composite adds the sparkles. A frame with
neither fog nor ambient occlusion gets none of them.

OpenSky uses the same webgl-noise function, so the sparkles fall in the same places
as the game's, at the same density. OpenSky adds them in the screen composite too, after the
fog and the ambient occlusion. It reads the snow share from the scene alpha, rebuilds the world
position from the depth, and tests the sun cascades and focus shadows at that point for `sh`.
The sparkle colour is the frame's sunlight. The graphics option "Snow sparkles" turns them off, and
`state frame` reports it under `postEffects` as `snowSparkles`. The same rim and sparkles light a
mesh under a snow directional material
([surface shading](../rendering/surface-shading.md#directional-materials)).

OpenSky leaves a pixel where the snow mask is above zero out of the
[occlusion pass](../rendering/post-effects.md#ambient-occlusion).

## Placement

Terrain feeds the cell's bounds like any other object.

[Grass](grass.md) uses the same height triangles, colors, hidden quarters, and layer
blending. One source of truth keeps grass on the ground, and off textures that were painted
over.

## Fallback plane

An exterior cell with no `LAND` and no such parent `LAND` gets a flat 33 x 33 plane at the
worldspace's default land height, the first float of `WRLD` `DNAM`. Tamriel's is -27000. If `DNAM`
is missing, OpenSky draws no ground. It does not guess a height. What the game does in that case is
not confirmed.

## Cell edges weld exactly

`openskycli render --neighbors` draws a cell with its 8 neighbors, to check the joins
([CLI](../tools/cli.md)).
