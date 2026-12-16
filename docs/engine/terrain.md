---
type: Subsystem
title: Terrain mesh build
description: How a LAND record becomes four terrain patches with blended texture layers, where
  terrain sits in the world, the fallback plane, and why cell edges weld exactly.
tags: [engine, world, terrain, rendering, esm]
---

# Terrain mesh build

A [LAND](../formats/land.md) record becomes up to four terrain patches, one per cell quarter. Each
patch has a base texture and up to eight blended layers. The splat pipeline draws them under the
cell's objects ([scene drawing](../rendering/scene-drawing.md)).

## Grid

An exterior cell is 4096 units wide: 32 quads of 128 units, so a 33 x 33 vertex grid. Vertex
(column c, row r) is at `(c * 128, r * 128, height)`, with +X east, +Y north, +Z up
([coordinates](../decisions/coordinates.md)). Row 0 is the south edge and column 0 the west edge.
The height is used as the decoder gives it. It is already scaled by 8.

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
way as NIF texture paths, so terrain and objects share one texture cache. A quadrant with no
`BTXT` draws the default ground texture, the same as a null `LTEX`
([LAND](../formats/land.md#texture-layers)); Helgen has such quadrants. A base texture whose
link is broken gives the fallback material. A broken layer is dropped with its weight, and the
other weights stay in line. The cell summary counts drawn and dropped layers.

A cell's `XCLC` quad flags `0x1` to `0x8` hide the matching quarter. A hidden quarter has no
mesh.

## Normal maps

Each land texture's `TXST` `TX01` is its normal map. The base and every layer bind one, and the
splat shader blends the normal XY with the same layer weights as the color. Z is rebuilt from
XY. A missing normal map is a flat one, so that layer lights like the vertex normal.

The tangent frame follows the UVs: +u is east (+X) and +v is north (+Y). Green points along
+v. This was measured on the vanilla data: for 80 of the 82 terrain `_n.dds` maps, the curl
test (the change of red along v against the change of green along u) only holds with green
along +v. The other two are almost flat and give no answer.

Ray-traced shadows still test the vertex normal.

## Snow ground

A land texture with the Skyrim SE snow flag (`LTEX` `INAM`) is snow ground. With the game's
`[Display] bEnableImprovedSnow` on, the snow share of a pixel blends from the base and the
layers by the same weights as the colour. The snow mask is the sum of each layer's weight
times its snow flag times its texture alpha, so only snow layers count.

The game adds a white rim sheen to snow, times the snow share once, whatever the light
(clean-room read of the game's shaders and of `SkyrimSE.exe` 1.7.104.0, 2026-11-06):

```text
rim = (1 - saturate(Ng . V))^fSnowGeometrySpecPower * (1 - saturate(N . V))^fSnowNormalSpecPower
      * fSnowRimLightIntensity                         (3, 2, and 0.3 by default)
```

`Ng` is the vertex normal, `N` the normal-mapped one, and `V` the direction to the eye. So snow
brightens toward the horizon and on slopes seen edge-on. Snow land takes the same diffuse and
ambient light as other land, with no snow scale on the ambient and no extra darkening in shadow.

Land draws with the snow shader when at least one of its 6 texture slots has a snow flag of
exactly 1 and improved snow is on. That shader changes the normal: for each layer whose diffuse
alpha is above 0.00001, it reads the layer's normal map again at a quarter of the frequency
(UV x 0.25) and joins the two by a reoriented normal blend. The blend changes `N` for the ambient
and for `N.L`. Distant LOD land writes no snow share, so it gets no rim, no subsurface pass, and
no sparkles, and it keeps its ambient occlusion.

The game drops the sun's specular on snow. The rim and the point lights' specular become one
grey luminance, times the snow share, that the screen composite adds before the fog. The
sparkles below are added after the fog, then the colour is clamped.

The game then adds sparkles in the screen composite, after the fog. They depend only on the
world position, not on the view or the light. The composite reads the sparkle settings every
frame, so a changed setting shows on the next frame. A pixel sparkles only where its snow share
is not exactly 0; any share above 0 counts. Per pixel, in this order:

1. `v = clamp((noise(world * fSparklesSize * 0.07) + 1) / 2, 0, 1)`. The noise is the 2011
   webgl-noise 3D simplex noise, computed in the shader with no texture
   ([webgl-noise](../decisions/webgl-noise.md)). It is read once, at the absolute world position
   rebuilt from depth, with no cell offset. The size is 6, so the point is the world position
   times 0.42. The values run from about -1.01 to 1.04, but most lie near 0: the standard
   deviation is 0.37.
2. `s = v^fSparklesSpecularPower` (2).
3. Below `fSparklesDensity` (0.85), `s` is 0. The cut-off is on the raw `s`, before any factor
   below, so "density" is a cut-off: with the defaults only `v` above 0.922 sparkles, a noise
   value of at least 0.844. That is about 0.16 % of the points, on flat ground too.
4. `s` is scaled by `fSparklesIntensity` (1).
5. `s` is scaled by `sh + (1 - sh) * fShadowSparkleIntensity` (0.25). `sh` is the sun's value in
   the screen shadow mask, the same value the lit pass multiplies its sun term with. It is a
   hard shadow-map test with blending between cascades, faded to 1 only very near the end of the
   shadow range, with no `N.L`. It is 0 in full shadow, and 1 beyond the shadow range or with
   shadows off.
6. `s` is scaled by `1 - smoothstep(0, fSparklesMaxDistance, d)`, with a distance of 1000 units.
7. `s` is scaled by the snow share.
8. `out = saturate(scene + s x sparkle colour)`. The clamp holds a sparkle at a stored 1.0, so
   on bright snow even a large intensity gives only a faint speck.

From 1000 units on, no setting brings a sparkle back. The game has no other gate: no test on
`N.L`, no cloud shadow, no light level, and no minimum distance from the camera. When the
composite has neither fog nor ambient occlusion, the game copies the scene plainly, with no rim
and no sparkles; outdoors with the default settings this does not happen.

No later threshold removes a weak sparkle, so in full shadow a sparkle keeps 25 % of its
strength: 0.85 x 0.25, about 0.21, before the distance and the share. No setting turns sparkles
off in shadow; only `fShadowSparkleIntensity` 0 would. The sparkles are added to the linear
scene before eye adaptation and tone mapping, and the composite's 0.8333 does not scale them.
An INI option for precomputed noise, off by default, only raises the size by 1 and lowers the
cut-off by 0.5, which gives many more sparkles. The shader still computes the same noise; no
noise texture exists.

The game picks the sparkle colour by a mode. Modes 0 and 1 take two colours from the frame's
lighting, mode 2, the default, takes the weather's sunlight colour (`NAM0` index 4), blended by
the time of day as stored bytes over 255. Mode 3 takes a fixed colour, white by default. The
colour gets no shadow, cloud, or `N.L` factor, and sparkles use no point lights. So night
sparkles in `SkyrimClear` are blue: the night sunlight there is (0.020, 0.506, 0.894), and the
day one (0.745, 0.710, 0.671).

Ambient occlusion is all or nothing on snow: at any snow share above 0.00001 it is 1. In shadow
only the sun's diffuse term changes, `saturate(N.L) x sunlight x shadow`. The rim has no light
colour and no shadow, so it is the same in shadow and in sun. Point-light specular is added to
the rim; the first 4 lights, the shadowed ones, multiply theirs by their shadow. Snow in shadow
gets no tint or other change.

The whole sum for a land pixel outdoors, with the default settings:

1. The lit pass: `C = albedo x vertex colour x (DALC(N) + saturate(N.L) x sunlight x shadow +
   point diffuse)`. The image-based term and the emissive are 0. A snow pixel gets no specular
   here. Any other pixel gets `mask x pow(saturate(N.H), gloss) x (sun x shadow + points) x
   strength x specular colour`. The gloss is the `LTEX SNAM` powers blended by the layer
   weights, and the mask is the normal maps' alpha blended the same way. Each point light uses its
   own half vector and `(1 - saturate(d / r)^2)`; the first 4 also take their shadow. The strength
   is a per-object specular fade: 1 up to 0.09, falling straight to 0 at 0.1. The specular colour
   is white. The term is not multiplied by the texture or vertex colour.
2. The snow subsurface pass changes `C` by the mask.
3. The composite: `C' = (C + luma(rim + point specular) x share) x AO`, with the luma weights
   (0.3, 0.59, 0.11) and AO 1 on snow. A pixel that is not sky gets
   `C'' = 0.8333 x lerp(C', fog colour, f)`. The result is
   `saturate(C'' + share x sparkle x sunlight)`, with the sparkle from the steps above.

### Snow subsurface

The game also runs a snow subsurface pass. It is on by default and needs improved snow. It runs
once, right after the opaque draw, on the lit scene colour before ambient occlusion, fog, the
snow rim, and the sparkles. It also runs in interiors. Blended shapes, water, and particles are
drawn later, so the pass never changes them.

The snow mask lives in its own 8-bit target, not in the scene colour's alpha. Only a shape drawn
with snow writes it:

- land: the sum over the base and the layers of `weight x snow flag x layer diffuse alpha`;
- a mesh with the snow shader flag: its diffuse alpha;
- a mesh with a snow [directional material](../rendering/surface-shading.md#directional-materials):
  `min(alpha + s, 1)` where its coverage `s` is above 0, else 0.

A pixel whose mask is 0.00001 or less passes through. On the others:

1. It takes 11 taps on a diagonal, from the top left to the bottom right of the screen. Tap
   offset `o` is `2 x |x|` for `x` in -1 to 1 in steps of 0.2: 0, ±0.08, ±0.32, ±0.72, ±1.28,
   and ±2. Tap UV = `uv + o x (3.906, 6.944) / z`, clamped to the screen. `z` is the linear
   view depth in game units, at most 50000. The pair (50 x 0.078125, 50 x 0.13889) is fixed
   for 16:9, not taken from the screen.
2. Each tap moves toward the centre colour: `tap = lerp(tap, c, min(|z - z_tap| x 0.05, 1))`.
   A depth gap of 20 units gives the centre colour.
3. The weighted sum of the taps is the blur `b`. The weights add up to 1 per channel:

| Offset | Red | Green | Blue |
| --- | --- | --- | --- |
| 0 | 0.784728 | 0.669086 | 0.560479 |
| ±0.08 | 0.0793803 | 0.113491 | 0.0771802 |
| ±0.32 | 0.0209261 | 0.0358608 | 0.0821904 |
| ±0.72 | 0.00643685 | 0.0130999 | 0.03639 |
| ±1.28 | 0.00084214 | 0.00282018 | 0.0192831 |
| ±2 | 0.0000507566 | 0.000184771 | 0.00471691 |

1. `L` is the luma of `b` with the weights (0.3, 0.59, 0.11).
2. `out = lerp(c, lerp(max(lerp(D, c, L), 0), b, L), mask)`, with `D` = 0.1 x the subsurface
   colour.

The subsurface colour is one value for the whole frame: the pass does not read the shadow mask.
In shadow it can only darken dim snow or tint it toward that colour. The subsurface colour has
four modes: 0 the weather's upper sky colour, 1 its lower sky colour,
2, the default, its sunlight colour, and 3 (0, 0, 0.08). Any other mode gives black. The
colour is used as stored, bytes over 255 blended by the time of day, with no gamma step.

For a flat grey `c` (so `b` = `c`) under white sunlight, `D` = 0.1: 0.3 becomes 0.20, 0.5
becomes 0.40, 0.8 becomes 0.77, and 1.0 stays 1.0. So mid-tone snow, such as snow under an
overcast sky, is about 20 % darker after the pass. With `D` = 0 they become 0.15, 0.375,
0.768, and 1.0.

OpenSky runs the pass in the screen composite, with the sunlight colour of mode 2. It keeps the
mask in the scene colour's alpha: an opaque pixel with snow stores minus its mask, and any
alpha below 0.5 means snow. OpenSky fogs each surface in its own shader, so the pass first takes
the pixel's fog out, then puts it back. The composite runs after the blended shapes, so the
pass also changes a blended shape drawn over snow. The launcher's "Snow subsurface" switch
turns it off, and `state frame` reports it under `postEffects` as `snowSubsurface`.

OpenSky still adds the rim and the sparkles when the frame has neither fog nor ambient
occlusion. OpenSky uses the same webgl-noise function, so the sparkles fall in the same places
as the game's, at the same density. OpenSky adds them in the screen composite too, after the
fog and the ambient occlusion. It reads the snow share from the scene alpha, rebuilds the world
position from the depth, and tests the sun cascades and focus shadows at that point for `sh`.
The sparkle colour is the frame's sunlight. The graphics option "Snow sparkles" turns them off, and
`state frame` reports it under `postEffects` as `snowSparkles`. The same rim and sparkles light a
mesh under a snow directional material
([surface shading](../rendering/surface-shading.md#directional-materials)).

The game has a switch, on by default, that turns ambient occlusion off where the snow mask is
above zero. OpenSky leaves such a pixel out of the
[occlusion pass](../rendering/post-effects.md#ambient-occlusion).

## Placement

The cell's south-west corner goes to `(gridX * 4096, gridY * 4096, 0)`. So a vertex lands at its
real world position, in the same frame as reference positions. Terrain feeds the cell's bounds
like any other object.

[Grass](grass.md) uses the same height triangles, colors, hidden quarters, and layer
blending. One source of truth keeps grass on the ground, and off textures that were painted
over.

## Fallback plane

An exterior cell with no `LAND` in a child worldspace whose `PNAM` sets `0x01` (use land data)
takes the parent worldspace's `LAND` at the same grid cell first. The city worlds, such as
Whiterun and Riften, have no `LAND` of their own, so their ground is Tamriel's
([world records](../formats/world-records.md)).

An exterior cell with no `LAND` and no such parent `LAND` gets a flat 33 x 33 plane at the
worldspace's default land height, the first float of `WRLD` `DNAM`. Tamriel's is -27000. If `DNAM`
is missing, OpenSky draws no ground. It does not guess a height. What the game does in that case is
not confirmed.

## Cell edges weld exactly

UESP says a cell's grid overlaps its neighbors: row 32 of (x, y) equals row 0 of (x, y + 1), and
column 32 equals column 0 of (x + 1, y). The vanilla data agrees: in the Whiterun area, shared
edges match exactly. So neighbor cells join with no gaps, and streaming can drop one cell's
shared row instead of averaging.

`openskycli render --neighbors` draws a cell with its 8 neighbors, to check the joins
([CLI](../tools/cli.md)).
