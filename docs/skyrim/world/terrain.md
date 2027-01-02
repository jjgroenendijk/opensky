---
type: Game Behaviour
title: Terrain
description: How a LAND record's grid, texture layers, normal maps, and snow ground work, where terrain sits in the world, the parent-worldspace fallback, and why cell edges weld exactly.
tags: [engine, world, terrain, rendering, esm]
---

# Terrain

A [LAND](../formats/land.md) record holds the heights, normals, colours, and texture layers of one
exterior cell.

## Grid

An exterior cell is 4096 units wide: 32 quads of 128 units, so a 33 x 33 vertex grid. Vertex
(column c, row r) is at `(c * 128, r * 128, height)`, with +X east, +Y north, +Z up
([coordinates](coordinates.md)). Row 0 is the south edge and column 0 the west edge.
The height in the data is already scaled by 8.

## One patch per quarter

A cell's `XCLC` quad flags `0x1` to `0x8` hide the matching quarter. A quadrant with no `BTXT` draws
the default ground texture, the same as a null `LTEX`
([LAND](../formats/land.md#texture-layers)); Helgen has such quadrants.

## Normal maps

Each land texture's `TXST` `TX01` is its normal map.

The tangent frame follows the UVs: +u is east (+X) and +v is north (+Y). Red points along
+u and green along +v. The red axis is the direction of +u along the ground, square to the vertex
normal, and the green axis is the cross product of the normal and the red axis. The game then uses
`(x + 1) / 2` in place of the x of the red axis. On flat ground nothing changes. On a slope with the
red axis (0.8, 0, 0.6) it uses (0.9, 0, 0.6).

## Snow ground

A land texture with the Skyrim SE snow flag (`LTEX` `INAM`) is snow ground. With the game's
`[Display] bEnableImprovedSnow` on, the snow share of a pixel blends from the base and the
layers by the same weights as the colour. The snow mask is the sum of each layer's weight
times its snow flag times its texture alpha, so only snow layers count.

The game adds a white rim sheen to snow, times the snow share once, whatever the light:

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
   (webgl-noise). It is read once, at the absolute world position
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
   is 1: near land has no [highlight fade](../rendering/object-fade.md#highlight-and-reflection).
   The specular colour is white. The term is not multiplied by the texture or vertex colour.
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

The game has a switch, on by default, that turns ambient occlusion off where the snow mask is above
zero.

## Placement

The cell's south-west corner goes to `(gridX * 4096, gridY * 4096, 0)`. So a vertex lands at its
real world position, in the same frame as reference positions.

## Fallback plane

An exterior cell with no `LAND` in a child worldspace whose `PNAM` sets `0x01` (use land data)
takes the parent worldspace's `LAND` at the same grid cell first. The city worlds, such as
Whiterun and Riften, have no `LAND` of their own, so their ground is Tamriel's
([world records](../formats/world-records.md)).

## Cell edges weld exactly

UESP says a cell's grid overlaps its neighbors: row 32 of (x, y) equals row 0 of (x, y + 1), and
column 32 equals column 0 of (x + 1, y). The vanilla data agrees: in the Whiterun area, shared
edges match exactly. So neighbor cells join with no gaps, and streaming can drop one cell's
shared row instead of averaging. The [collision
welding](../formats/nif-collision.md#the-welding-of-the-land) does not cross a cell or quadrant
border.
