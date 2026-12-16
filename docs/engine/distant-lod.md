---
type: Subsystem
title: Distant LOD streaming
description: How the distant LOD rings are chosen from the INI settings, how block edges are
  clipped so each cell has one terrain owner, and how LOD swaps in without holes.
tags: [engine, streaming, lod, terrain, tree, rendering]
---

# Distant LOD streaming

Distant LOD (level of detail) draws the land and objects beyond the loaded cells. The files are
on the [LOD](../formats/lod.md) page. The distance settings come from the [INI](../formats/ini.md)
files.

## Rings

Distances in game units become cell radii with `ceil(distance / 4096)`. The levels fit together
with no gaps:

| Level | Inner radius | Outer radius | Content |
| --- | --- | --- | --- |
| 4 | Loaded radius (2) | `split * fBlockLevel0Distance`, at least one ring | Terrain and objects |
| 8 | Previous outer | `split * fBlockLevel1Distance` | Terrain and objects |
| 16 | Previous outer | `split * 2 * level1` | Terrain and objects |
| 32 | Previous outer | `fBlockMaximumDistance` | Terrain |

Skyrim has two near distances and one maximum, but the files have four levels. The level 16
limit (`2 * level1`, capped at the maximum) is OpenSky's own choice. It keeps each level coarser
than the last, with no gaps between them.

A worldspace's `NAMA` multiplies the squared `fBlockLevel0Distance` and
`fBlockLevel1Distance` thresholds ([world records](../formats/world-records.md)). So the distances
grow by the square root of `NAMA`. Vanilla worldspaces use 1 or 0.25; 0.25 halves both
distances. OpenSky scales its level 16 split the same way.

`split` is `fSplitDistanceMult`, and each scaled distance stops at the maximum. A small split,
such as 0.5 in the Low preset, could leave no level 4 ring. A level 8 block would then touch the
full-detail cells, and the cracks between them would show. So level 4 always keeps one ring.

The block grid starts at the origin in the LOD settings file, not at cell 0. A block that is not
on the settings stride is dropped.

## One owner per cell

Every cell inside the far radius has exactly one terrain source: loaded full terrain, or level 4,
8, 16, or 32. A LOD block can cover cells that belong to another source. So OpenSky clips the
block: it cuts every triangle against each owned cell's rectangle, splits the pieces into
triangles, and interpolates position, normal, tangent, bitangent, UV, and color at the cuts.
Neighbor masks split the area exactly, so no ground is missing or drawn twice at any border.
Clipped models are cached by file path and cell set.

### Skirts

The vanilla terrain blocks have vertices exactly 1000, 2000, 3000, and 4000 units below the land
at levels 4, 8, 16, and 32 (measured in #1530). They read as skirts: vertical strips that hang
from a block's outer edge and hide the step to a neighbour of another level, whose edge heights
differ. The clip keeps a vertical triangle that lies on an owned cell's side. A cut side, where
the cell beyond is inside the block but owned by another source, gets a new skirt of the same
depth for that level, facing both ways. The skirt reading is not confirmed against the game,
and the cut depth is OpenSky's choice.

Object LOD blocks (`.bto`) that are only partly owned are dropped, because their geometry does
not say which cell each part belongs to. This affects distant objects, not terrain.

LOD hides only cells that loaded. A cell that failed or has no land has no full terrain, so the
level 4 LOD stays visible there.

## Building without holes

LOD scenes are built on the same serial queue as cells, except the first ring:

1. At the session start, the first ring is built beside the near grid, in a `@concurrent`
   function with its own mesh and texture libraries, so it never touches the build queue's
   caches. It hides the whole desired near grid. The loading screen stays up until the near
   grid has finished and this ring is in ([loading screens](loading-screens.md)).
2. The second ring waits for the near grid to finish (every cell loaded, empty, or failed),
   so a LOD build cannot hold up near cells.
3. Each ring leaves out exactly the full cells that draw with it. A new cell that the ring on
   screen covers waits off screen.
4. When the next ring is ready, it swaps in with the cells it leaves out. There is no moment
   with a hole, and no moment with old LOD over new cells. The rules for when a ring is
   requested are on the [cell streaming](cell-streaming.md#distant-lod-and-coverage)
   page.
5. Old LOD assets stay loaded while cells or the new LOD still use them.

Camera framing uses only full cell bounds. Otherwise distant LOD would pull the start camera out
to see the whole world.

LOD models and textures use the same caches as normal NIF and DDS files. The first ring keeps
its own copies until a later ring replaces it. Terrain blocks (`.btr`)
are moved to their south-west corner. Object blocks (`.bto`) are already in world space.

### Start time

Measured with the fly-path gate after a page cache eviction, on a Release build, game data and cache
on the same external USB SSD (2026-10-08, `.logs/lod-prebuild/20261008T060617Z`). The first ring
takes about 0.9 s cold and now finishes within about 1.1 s of the start, long before the near grid.
But both builds read from the same disk, so the near grid gets slower by almost the same time.
"Start area ready" went from 6.2 s to 6.1 s with the asset cache, and stayed at about 6.7 s from the
archives. Background priority made it worse: its throttled reads finished the ring last.

## Large references

A large reference is a placed object that is big, such as a mountain or a bridge. The `WRLD` `RNAM`
field lists them by cell. Each plugin's copy of the `WRLD` lists only its own: on the install,
`Skyrim.esm`'s `Tamriel` holds about 160,000 and the winning override 18. So OpenSky joins the lists
of every plugin. In the game they keep their full model out to `uLargeRefLODGridSize` cells, 11 by
default, instead of the 5 of `uGridsToLoad` (UESP "Skyrim Mod:Mod File Format/WRLD", `RNAM`).
OpenSky reads the setting from the INI files and the Graphics page as "Large object grid", and turns
the grid side into rings like `uGridsToLoad`: 11 gives 5. A value at or below the loaded grid turns
the ring off.

Each ring build, on the build queue:

1. Object LOD blocks merge their large references into separate shapes. On the real install,
   `tamriel.4.4.-8.bto` holds `obj-LargeRef`, `objsnow-LargeRef`, `objHD-LargeRef`, and
   `objsnowHD-LargeRef`, each with a `BSDistantObjectLargeRefExtraData` block. Each shape
   holds one segment per cell ([LOD format](../formats/lod.md#large-references)). A block that
   reaches into the ring drops the segments of the cells inside the large radius, and keeps
   the rest.
2. The ring's cells are every cell inside the large radius, minus the cells the ring leaves
   out. A near cell that is still building keeps the ring's large references, because its
   object LOD segment is gone. A
   `-LargeRef` shape without segments, as a tool other than the game's might write, drops
   whole, and then every cell of its block joins the ring, so no large reference goes
   missing.
3. In those cells, the references that `RNAM` lists are read from their cell and drawn with
   their full model, as the cell build places them. A listed reference stays only while it is
   still large: its size must be strictly above `fLargeRefMinSize` (1,024 by default). The size
   is the 3D [bounds radius](../formats/records.md#object-bounds) of its base times the
   reference's scale. A reference with its own `XPRM` primitive uses the length of the
   primitive's half-extents instead, without the scale. Only a `STAT` base, or an `MSTT` with
   `DATA` flag `0x4`, can pass; any other base, and a zero box, fails. So a plugin that raises
   the setting drops the smaller ones. Each takes the enable state its own cell would give it:
   the world state, then its enable parent.

The quick first ring of a session keeps the `-LargeRef` shapes, because its builder cannot
read the plugins. Once the near grid is in, the same center is built once more with the large
references. The loading screen lifts once the quick ring is in; the second build then swaps
in like any later ring. The near cells stay drawn through the swap, so only distant shapes
change.
`openskycli game state frame` reports `largeReferences` and `hiddenLargeReferenceLOD`, the
count of cell segments the ring hid. `openskycli render` prints the large-reference count with
the LOD line.

The ring remembers the object IDs of the references it draws and of their enable parents. When
a script or a quest enables or disables one of them, the ring of the current center is built
again, so the reference appears or goes. The match is by object ID, so a ring may rebuild once
too often, never too seldom.

## Is Full LOD references

A reference with the record flag `0x10000` (xEdit "Is Full LOD", "Never Fades" on a light)
draws its full model at every distance in the worldspace. On the install 1,022 references carry
it, 951 of them persistent. Each ring build adds the worldspace's persistent ones whose cell is
not loaded, in their enable state, and watches them as it watches the large references. The
temporary ones are added the same way.
`state frame` reports them as `fullLODReferences`.

The 71 temporary Is Full LOD references are found by one walk of the worldspace's exterior
cells, the first time a ring is built. The walk reads only the record headers of each cell's
temporary children, in every plugin, and keeps the cells that hold a live `REFR` with the flag.
Each ring build then reads those cells, except the loaded ones, with every plugin's changes
laid over them, and draws their flagged temporary references in their enable state. So a
reference that a mod adds or flags is drawn, and one that a mod deletes or unflags is not.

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

The four keys blend with the same tent as the [sky colours](weather.md): the sunrise window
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

OpenSky tints a placed light with a region `XEMI` by this rule, without the lightning flash.
Whiterun's street fires (`WRLightFireStreet01`) are such lights. OpenSky builds no placed
lights in exterior cells yet, so no vanilla light shows the tint
([issue](https://github.com/jjgroenendijk/opensky/issues/2753)).

## Generated terrain

The vanilla terrain LOD files were built from `Skyrim.esm` alone, so land that `Update.esm`,
the DLCs, or a mod changes is wrong far away. With "Distant land from the load order" on the
Graphics page (on by default), each terrain block is built from the winning `LAND` record of
every cell in it instead. The vanilla file draws when no cell of the block has land, and when
the switch is off.

- The mesh is a 33 x 33 grid over the block at every level, as the vanilla level 4 blocks have
  about. Its heights are the `VHGT` heights, read bilinearly between the land's own vertices. A
  cell without land takes the worldspace's default land height (`WRLD` `DNAM`).
- Each side hangs a skirt down by the vanilla depth: 1000 units at level 4, 2000 at 8, 3000 at
  16, and 4000 at 32 ([skirts](#skirts)). The skirt draws from both sides.
- The diffuse map is 256 x 256, as vanilla's. Each texel takes 4 samples. A sample blends the
  quadrant's base texture and its layers by their `VTXT` opacity in linear light, with the
  near terrain's tiling (one repeat per 2 quads), then multiplies `VCLR` as the near terrain
  shader does. A land texture is read at a small mip whose texels match the LOD texel: an edge
  of 8, 4, 2, and 1 at levels 4, 8, 16, and 32.
- The normal map is 256 x 256 and holds the `VNML` normals in model space, x in red, z in
  green, and y in blue, as vanilla's `_n` maps do.
- The generated block keeps the land textures' own brightness, so a ring with generated
  blocks takes the worldspace's [brightness curve](../rendering/surface-shading.md) in the
  shader, before the game's noise rule.

The blocks are built on the cell build queue when a ring first needs them, and the mesh cache keeps
them like a file's model. The build thread reads the land and the land textures; the mesh, the two
maps, and their DDS bytes are then made on every core, a few dozen blocks at a time
([concurrency](../decisions/concurrency.md)). The quick first ring of a session still draws the
vanilla files, because its builder cannot read the plugins; the second build of the same center
swaps the generated blocks in after the loading screen lifts. `openskycli game state frame` reports
`generatedTerrainBlocks`, and `openskycli render` prints the count with the LOD line.

Objects and trees still come from the vanilla files. The game draws its own LOD files only;
building them from the load order is OpenSky's own step.

## Tree LOD

Each tree type gets one cached model of two crossed planes. The tree positions (`.btt`) are
drawn with normal instancing, one draw per type. `fTreeLoadDistance` is an exact circle, not a
square of cells.

Tree LOD is hidden inside loaded cells, as terrain and object LOD are, because a loaded cell
draws its full `TREE` references. A missing tree block is counted on its own and does not hide
terrain or object LOD.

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

The test is off, and every block draws, while the world map draws. It is also off when the
player is outdoors with a parent cell, the camera is not in free-fly mode, and one of these holds:
the camera's x and y lie outside the player's cell; there is no height data; or the camera's z is
above the cell's highest point plus a margin. The highest point comes from the cell's 32 x 32 grid
of 128-unit squares (the [world height data](../formats/world-records.md#how-the-game-uses-the-worldspace-extras)).
The margin is the terrain setting "camera above max height", 2048 by default. Indoors the whole
distant terrain update does not run, so there is no player's cell to test.

Nodes 1581, 1582, and 1586 are always visible when the player's cell has x at most -9 and y at
least 23. There is no worldspace check, so this holds in every worldspace. In Tamriel these are
the 16-cell block at (-48, 32), its 8-cell child at (-48, 32), and the 4-cell block at (-44, 36).

OpenSky applies the test when it builds a ring, not in every frame: a block that is not seen is
left out of the ring. The ring is built again when the player's cell, a neighbour's data, or the
on or off state of the test changes. The map camera is far above the player's cell, so the camera
rule turns the test off on the world map. Large references are not filtered, and the free-fly
camera counts as any other camera. Water LOD is not filtered either: hidden water lies behind land,
so drawing it costs only time.
