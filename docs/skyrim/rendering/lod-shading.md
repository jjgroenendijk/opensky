---
type: Game Behaviour
title: LOD shading
description: How the game lights distant terrain LOD and object LOD - the type 18 noise rule, the
  light sum by day and by night, projected LOD snow, and the brightness of built LOD.
tags: [rendering, shading, lod]
---

# LOD shading

Distant terrain (`.btr`) and object LOD (`.bto`) draw with simpler shaders than nearby
shapes ([distant LOD](../world/distant-lod.md)). This page has their light and albedo
rules.

## Distant terrain

In the game, distant terrain (type 18) multiplies the albedo by
`0.37 + 0.8333 x lerp(n, 0.37, s)`. `n` is `textures\terrain\noise.dds`, a 512 x 512 grey
texture with mean 0.215, read at the texture UV x 3. `s = 0.8 x smoothstep(0.4, 1.0,
0.55 (r + g + b))` of the albedo, so bright texels, such as snow, keep more of the fixed 0.37.
Example: a snow texel of (0.9, 0.9, 0.95) gives `s` = 0.8, and with `n` = 0.215 the factor is
`0.37 + 0.8333 x 0.339` = 0.65; a dark texel with `s` = 0 gives about 0.55. The shader also
multiplies by the vertex colour, white when the mesh has none; the vanilla blocks are white. It
has no shadow, no specular, and no snow output, so no rim, sparkles, or snow subsurface reach
LOD. Its normal map is in model space, stored x, z, y. The light is the sun times
`saturate(N . L)`, the directional ambient, and up to 7 point lights, each
`saturate(N . L) x colour x (1 - saturate(d / r)^2)`. Object LOD uses the same sum with a
tangent-space normal map and no shadow. Neither has a term that shines without light: the
vanilla LOD files carry no emissive colour, and the image-based term is 0.

## Light at night

At night the light still comes from above: its downward part is fixed by `fSunZExtreme`, and its
colour is the weather's night sunlight (`NAM0` index 4). So LOD at night gets
`saturate(N . L) x night sunlight + night directional ambient + point lights`, never shadowed.

## Projected LOD snow

Object LOD shapes with one of eight names use a projected material. The name must equal the
entry, in any case; it is not a prefix test. Each name also counts with `-LargeRef` after it. The
material comes from a default object (`DOBJ`), looked up once per session, not by worldspace or
editor ID:

| Shape name | Default object | Vanilla material |
| --- | --- | --- |
| `objsnow` | `SLDM` | `SnowLODMaterial` |
| `objsnowHD` | `SLHD` | `SnowLODMaterialHD` |
| `objash` | `ALDM` | `AshLODMaterialMtns1P` (`Dragonborn.esm`) |
| `objashHD` | `ALHD` | `AshMaterialSolstheimMtns1P` (`Dragonborn.esm`), not a LOD-named `MATO` |

When `ALDM` or `ALHD` is missing, both ash names take the snow materials, so ash shapes show snow
without Dragonborn. A snow name whose default object is missing gets no projected material. The
names never overlap, so a shape matches at most one entry. The HD names, snow and ash, use the HD
threshold:

```text
s = N . (projection direction) x vertex alpha - cos(threshold) - falloff scale x noise(uv / noise UV scale)
```

The threshold is 100 degrees for normal LOD and 87 degrees for HD LOD, from INI settings. Where
`s > 0` the albedo becomes the material's single-pass colour: (0.369, 0.412, 0.459), or
(0.475, 0.518, 0.569) for HD. The light is the same as plain object LOD.
Solstheim's object LOD holds `objash`, `objash-LargeRef`, and `objashHD-LargeRef` shapes beside the
snow ones.

## Brightness of built LOD

The Creation Kit brightens terrain LOD textures when it builds them, and the game darkens them again
in the type 18 shader with the noise texture. Object LOD textures are not brightened. The xLODGen
author (sheson) describes the same rule.

Measured on the user's install, LOD brightness over `LAND` brightness, mean over all cells:

| Worldspace | Built from | Ratio |
| --- | --- | --- |
| Tamriel, Sovngarde, Skuldafn, Blackreach, Markarth, Japhet's Folly | `Skyrim.esm` | 1.73 to 1.86 |
| Solstheim | `Dragonborn.esm` | 1.90 |
| Forgotten Vale, Dawnguard HQ | `Dawnguard.esm` | 1.74 to 1.77, but 13 % lower than Tamriel at the same brightness |
| Soul Cairn | `Dawnguard.esm` | 1.42 |

The game has one shader and no worldspace field for this, so in the game the Dawnguard worldspaces
most likely show a slightly darker LOD ring.
