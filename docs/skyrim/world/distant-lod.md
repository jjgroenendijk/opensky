---
type: Game Behaviour
title: Distant LOD
description: What the game draws as distant LOD - the ring distances, skirts, large references, Is Full LOD references, the window glow, tree LOD, and the visibility data of a cell.
tags: [game, lod, terrain, tree, rendering]
---

# Distant LOD

Distant LOD (level of detail) draws the land and objects beyond the loaded cells. The files are
on the [LOD](../formats/lod.md) page. The distance settings come from the INI
files.

## Rings

Skyrim has two near distances and one maximum, but the files have four levels.

A worldspace's `NAMA` multiplies the squared `fBlockLevel0Distance` and
`fBlockLevel1Distance` thresholds ([world records](../formats/world-records.md)). So the distances
grow by the square root of `NAMA`. Vanilla worldspaces use 1 or 0.25; 0.25 halves both distances.

### Skirts

The vanilla terrain blocks have vertices exactly 1000, 2000, 3000, and 4000 units below the land at
levels 4, 8, 16, and 32 (measured in #1530). They read as skirts: vertical strips that hang from a
block's outer edge and hide the step to a neighbour of another level, whose edge heights differ. The
clip keeps a vertical triangle that lies on an owned cell's side. A cut side, where the cell beyond
is inside the block but owned by another source, gets a new skirt of the same depth for that level,
facing both ways.

## Large references

A large reference is a placed object that is big, such as a mountain or a bridge. The `WRLD` `RNAM`
field lists them by cell. Each plugin's copy of the `WRLD` lists only its own: on the install,
`Skyrim.esm`'s `Tamriel` holds about 160,000 and the winning override 18. The game keeps their full
model out to `uLargeRefLODGridSize` cells, 11 by default, instead of the 5 of `uGridsToLoad` (UESP
"Skyrim Mod:Mod File Format/WRLD", `RNAM`).

## Is Full LOD references

A reference with the record flag `0x10000` (xEdit "Is Full LOD", "Never Fades" on a light)
draws its full model at every distance in the worldspace. On the install 1,022 references carry
it, 951 of them persistent.

[WARNING] The objects merged into the object LOD blocks do not follow enable changes: the
vanilla blocks were built with them, and only generated LOD could leave them out.

### Window glow

Whiterun's distant window lights are one Is Full LOD reference with the glow mesh
`WRLODWindowGlow01.nif`. Its `XEMI` emittance names a region, not a light:
`FXLightRegionInvertWindowWhiterun`. That region's `RDWT` weather list holds one weather at
100 %, `FXWthrInvertWindowsWhiterun`. So the glow follows the game hour through that weather's
colour keys, not the weather on screen, an image space, or a global.

```mermaid
erDiagram
    REFR ||--|| STAT : "NAME WRLODWindowGlow01"
    REFR ||--|| REGN : "XEMI emittance"
    REGN ||--|| WTHR : "RDWT, 100 %"
    WTHR ||--|{ COLOUR_ROW : "NAM0"
    CLMT ||--|| WTHR : "TNAM key hours"
```

The colour is the weather's 10th `NAM0` row, effect lighting (index 9). The game uses the
region's own weather pick, or the default weather when it has none. The weather on screen does
not change it. The weather's colour table has two rows that are not black, with keys for
sunrise, day, sunset, and night:

| Row | Sunrise | Day | Sunset | Night |
| --- | --- | --- | --- | --- |
| 5th | black | black | grey 178 | white |
| 10th, used | 124, 70, 16 | black | 243, 118, 54 | 242, 176, 55 |

The four keys blend with the same tent as the [sky colours](../sky/weather.md): the sunrise window
runs from the climate's sunrise begin minus 0.5 h to its end, and the sunset window from the
sunset begin to its end plus 0.5 h. The 0.5 h is a built-in setting. Inside a window its key
weighs `1 - |t - middle| / half-width`, and the rest goes to day or night on that side. For
`SkyrimClimate` the sunset window is 16:00 to 21:00, so at 19:00 sunset weighs 0.8 and night
0.2, which gives (0.95, 0.51, 0.21).

Only a shape with the external emittance flag takes the colour. The glow mesh has the decal,
external emittance, and depth test flags, vertex colours, a lighting influence of 255, a white
base colour times 2, the texture `WRLODWindows01.dds`, and additive blending (source alpha, one)
with no alpha test:

```text
colour = vertex colour x (base colour x 2) x texture
rgb    = colour x lerp(1, emittance, influence / 255)        (x emittance at 255)
alpha  = texture alpha x vertex alpha x material alpha
```

While an emittance colour is attached, the scene's effect lighting is off. Then the additive fog
applies, `rgb x (1 - f)`, and the scene scale 0.8333. The fog amount is
`f = min(saturate((distance - near) / (far - near))^power, maximum)`, with the length of the
clip-space position as the distance.

- Without a lightning flash, each channel of the region colour is capped at 1.
- With a flash, the game adds the flash times a built-in 1.0, then caps each channel at the
  current weather's lightning colour.
- A `LIGH` reference whose `XEMI` names a region gets the colour times the weather transition
  fraction, then times the light colour. The glow mesh is a `STAT`, so this does not touch it.

So a storm hides the glow through its fog. `SkyrimStormRain` at night has near 0, far 10000,
power 0.45, and maximum 0.92: at 5000 units 27 % of the glow is left, and past 10000 units 8 %.
`SkyrimClear` at night (far 40000, power 0.4, maximum 0.85) leaves about 56 % at 5000 units.

Seen in the reference game from the Whiterun plains: no glow at 19:00 in clear weather, a
faint red-orange glow at 21:00, a warm orange glow at 23:00, and no glow at 23:00 in
`SkyrimStormRain`. At 19:00 the colour is not black, so the missing glow there comes from the
fog and the bright scene around it.

The game draws the tree LOD planes alpha-tested, with depth test and depth write on, among the
opaque shapes and before the image space steps. So depth of field and the other screen effects
see each LOD tree at its own depth, not the terrain behind it. Object LOD is in the depth too
([post effects](../rendering/post-effects.md#what-the-depth-holds)).

Distant LOD does not cast or receive near shadows and ignores point lights. Sun, ambient, and fog
still apply. The game's LOD shaders take up to 7 point lights; whether the game gives them any
was not traced. The game lowers LOD terrain vertices that lie inside the loaded area by 230
units, so the full terrain covers them, rather than clipping the block. LOD has no emissive
light ([LOD shading](../rendering/lod-shading.md)).

## Visibility data

An exterior `CELL` can hold `TVDT`, a bit set that says which distant LOD blocks can be seen
from it ([world records](../formats/world-records.md#cell-extras)). The game uses it to hide
distant terrain, object, tree, and water blocks. It never hides a loaded cell or a reference.

Each bit stands for one node of the world's distant LOD tree. The tree starts from the world's
[lodsettings](../formats/lod.md#lodsettings) file, not from the `WRLD` bounds: the root, node 0,
is the stride x stride block of cells whose south-west corner is the file's corner. A node splits
into four while it is larger than the lowest LOD level, so the leaves are 4-cell blocks. Every
child slot gets a node and a number, also with no LOD file or outside the world. Nodes larger than
the highest LOD level are numbered too, but nothing draws at those levels. The nodes are numbered
in pre-order, a parent before its children, and the four children of a node with half size `h`
at `(x, y)` are taken south-west `(x, y)`, north-west `(x, y + h)`, south-east `(x + h, y)`,
north-east `(x + h, y + h)`. Bit `i` is bit `i mod 32` of 32-bit word `i / 32`. A set bit means
visible. A bit past the end of the data means not visible. A cell without `TVDT` sees every
node.

Example: Tamriel's file has its corner at (-96, -96) and a stride of 256 cells, so the tree has
`1 + 4 + 16 + 64 + 256 + 1024 + 4096 = 5461` nodes, from 256-cell blocks down to 4-cell blocks.
Node 1 is the 128-cell block at (-96, -96), and node 2 the 64-cell block there.

```mermaid
flowchart TD
  start[LOD tree node i] --> off{Test off?}
  off -- yes --> show[Draw]
  off -- no --> nine{Bit i set in the player's cell or one of its 8 neighbours?}
  nine -- no --> skip[Skip the node and its children]
  nine -- yes --> down[Visit the children]
  down --> own{Bit i set in the player's own cell?}
  own -- yes --> show
  own -- no --> hide[Hide the node's land mesh]
```

The neighbours decide which nodes the walk reaches. The player's own cell decides only whether a
reached node's land mesh shows: the objects and trees of a reached node still draw. The test runs
in every worldspace with a lodsettings file. The neighbours are cells
(px +- 1, py +- 1) in the player's cell's worldspace. A neighbour that is missing from the world's
cell map, not ready, or without `TVDT` counts as visible.

The test is off, and every block draws, while the world map draws. It is also off when the player is
outdoors with a parent cell, the camera is not in free-fly mode, and one of these holds: the
camera's x and y lie outside the player's cell; there is no height data; or the camera's z is above
the cell's highest point plus a margin. The highest point comes from the cell's 32 x 32 grid of
128-unit squares (the [world height
data](../formats/world-records.md#how-the-game-uses-the-worldspace-extras)). The margin is the
terrain setting "camera above max height", 2048 by default. Indoors the whole distant terrain update
does not run, so there is no player's cell to test.

Nodes 1581, 1582, and 1586 are always visible when the player's cell has x at most -9 and y at
least 23. There is no worldspace check, so this holds in every worldspace. In Tamriel these are
the 16-cell block at (-48, 32), its 8-cell child at (-48, 32), and the 4-cell block at (-44, 36).
