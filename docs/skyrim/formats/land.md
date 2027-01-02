---
type: File Format
title: Terrain records (LAND, LTEX, TXST)
description: Byte layouts of Skyrim SE landscape, land texture, and texture set records.
tags: [format, plugin, records, terrain, land]
---

# Terrain records (LAND, LTEX, TXST)

Three records describe terrain:

- `LAND`: the heights, normals, colors, and texture layers of one cell.
- `LTEX`: a land texture. It names a texture set, a material, and grasses.
- `TXST`: a texture set, which is a list of texture file paths.

Reference: UESP [Mod File Format](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format),
pages `/LAND`, `/LTEX`, `/TXST`. Checked against xEdit dev-4.1.6 `wbDefinitionsCommon.pas`
(`wbLAND`, `wbLTEX`, `wbTXST`).

## LAND

A `LAND` record sits in the temporary children group (type 9) of its cell. Real `LAND`
records are almost always zlib-compressed (see [ESM container](esm.md)).

A cell has a grid of 33 x 33 vertices. 32 squares of 128 game units cover the 4096-unit
cell. Rows go from south to north. Columns go from west to east. Grid fields store rows one
after another in that order. The cell has 4 quadrants: 0 bottom left, 1 bottom right, 2 top
left, 3 top right. Each quadrant is a 17 x 17 grid.

| Field | Size (bytes) | Meaning |
| --- | --- | --- |
| `DATA` | 4 | Flags, uint32, below |
| `VHGT` | 1096 | Heights, below |
| `VNML` | 3267 | Normals: 33 x 33 x int8 (x, y, z) |
| `VCLR` | 3267 | Vertex colors: 33 x 33 x uint8 (r, g, b). Optional |
| `BTXT` | 8 | Base texture of one quadrant |
| `ATXT` | 8 | One extra texture layer |
| `VTXT` | 8 x N | Alpha map of the `ATXT` before it |

`DATA` says which fields the game reads: bit `0x1` heights and normals (`VHGT`, `VNML`), bit
`0x2` vertex colours (`VCLR`), and bit `0x4` the texture layers (`BTXT`, `ATXT`, `VTXT`). A land
without bit `0x1` has no heights. The game replaces bits `0x8` and `0x400` with its own state, and
tests no other bit. In the five masters the bits match the fields present, except 408 records
that set `0x4` without texture fields. Common values are `0x19`, `0x1D`, and `0x1F`.

A `LAND` with heights has collision in every worldspace, one with the "no landscape" flag included
([land collision](../physics/collision-world.md#land)).

The grid of a cell overlaps its neighbors. Row 32 of cell (x, y) equals row 0 of cell
(x, y+1). Column 32 of (x, y) equals column 0 of (x+1, y). In vanilla Whiterun cells, the
shared edges match exactly.

### VHGT heights

`VHGT` is a float32 start value, 33 x 33 int8 steps, and 3 unused bytes (4 + 1089 + 3 =
1096). Each step is a change from the vertex before:

- Column 0 of a row changes from column 0 of the row below. Row 0 column 0 changes from the
  start value.
- Columns 1 to 32 change from the column to their west.
- The height in game units is the running value times 8.

```text
columnZero = anchor
for row in 0..<33:
    columnZero += delta[row][0]          # from the row below (row 0: from the anchor)
    running = columnZero
    height[row][0] = running * 8
    for col in 1..<33:
        running += delta[row][col]       # from the west
        height[row][col] = running * 8
```

Morrowind and Oblivion used the same scheme with scale 8. Vanilla Tamriel heights run from
-37032 to 39392 game units.

### Texture layers

`BTXT` and `ATXT` share an 8-byte header: uint32 `LTEX` FormID, uint8 quadrant (0 to 3),
uint8 unused, int16 layer number.

`BTXT` is the base texture of a quadrant. Each `ATXT` is one extra layer and is directly
followed by a `VTXT`. `VTXT` is a list of 8-byte entries: uint16 position (0 to 288 on the
17 x 17 quadrant grid), uint16 unused, float32 opacity (0 to 1). Only painted vertices are
listed. The layer number sets the blend order.

In vanilla Tamriel, a cell has up to 23 extra layers across its four quadrants, so about 6
per quadrant. The largest `VTXT` position is 288.

A null `LTEX` (FormID `00000000`) in a `BTXT` or `ATXT` is the default ground texture,
not a broken link. UESP `LAND` says the engine falls back to `dirt02.dds`. xEdit
dev-4.1.6 (`wbLANDTextureToStr` in `wbDefinitionsCommon.pas`) shows it as the `LTEX` with
editor ID `LDirt02` for Skyrim.

A quadrant may have no `BTXT` at all and only `ATXT` layers. Three quadrants of the Helgen
cell (3, -20) are like this on the real install.

xEdit lists `MPCD` only as unknown data, and no `LAND` record in the 10 vanilla plugins of the
install has it: the record census of `make rank-gaps` finds no `LAND` field left unread.

## LTEX

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `TNAM` | FormID | Texture set (`TXST`) |
| `MNAM` | FormID | Material (`MATT`) of the ground |
| `GNAM` | FormID | A grass (`GRAS`). Repeats, in order |

`GNAM` drives [grass placement](../world/grass.md). See [grass records](grass.md).

Exterior ground is not a collision mesh, so its texture gives the material. `MNAM` gives its
material instead. See [material types](material-type.md).

### The material under a point

A hit on the land takes the material of one texture. Nothing is blended. A footstep chooses its
corner [in another way](../audio/footstep-sounds.md#the-land-under-a-step).

1. Find the quadrant (2,048 units), the square of 128 units in it, and the triangle under the point.
2. Take the nearest of the three corners of the triangle, by flat distance.
3. Each painted layer has its opacity at that corner. The base texture has 1 minus their sum.
4. The painted layer with the highest opacity wins when it is above the share of the base.
   Otherwise the base texture wins. Between two equal layers the first one wins.
5. The `MNAM` of that `LTEX` is the material.

Example: a corner has a base of dirt, grass at 0.3, and snow at 0.45. The dirt has 0.25, so the hit
is on snow.

The game keeps the answer for the last square it was asked about. A second hit in the same square gets
that answer too, also when it is nearer to another corner.

When no texture is found, or it names no material, the material of the ground's collision shape
counts. With none there either, the hit has no material: no impact effect plays, and an arrow
vanishes. All 115 vanilla `LTEX` records name a material.

An `LTEX` also holds `HNAM` (Havok friction and restitution, one byte each), `SNAM`
(specular exponent, one byte), and `INAM` (Skyrim SE snow flag, uint32).

The game uses `SNAM` as the specular power of each texture layer in the land shader. The default
is 30, and a quadrant with no base texture also gets 30. The values go to the shader in layer
order: the base texture first, then the extra layers. The shader has six slots, so the value of a
seventh layer is dropped. The `INAM` snow flag goes to the shader per layer in the same way.
The shader blends the powers by the layer weights into one exponent before one Blinn-Phong power:
two layers at 50 % with powers 30 and 10 give 20. The specular mask is the normal maps' alpha,
blended by the same weights. A built-in landscape setting, on by default, turns on land
specular. Turned off in the INI, it removes all land specular, from the sun and from point lights.
No shipped INI changes it, so loaded land has specular by default. Distant LOD land has no
specular.

The game reads `HNAM` (default 30 and 30) and keeps it, but nothing turns it into a friction or a
restitution. Terrain collision uses one friction value from the game's settings for all ground.
So `HNAM` changes nothing in play.

## TXST

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `TX00` | zstring | Diffuse map |
| `TX01` | zstring | Normal map, with gloss |

Paths are relative to `Data/`, for example `textures\...`. Terrain needs only diffuse and normal
maps. A `TXST` also holds `TX02` to `TX07` (environment mask, glow, height, environment, multilayer,
and specular maps), `DODT` (36-byte decal data, shared with `IPCT`), and `DNAM` (uint16 flags). Of
the flags, the game reads `0x1` on decals: a decal whose texture set has it never turns on specular.
Without it, a decal turns on specular when its decal-data shininess is above 1.0, with the shininess
as the specular power. No reader of `0x2` or `0x4` is known. A decal whose texture set has no normal
map draws unlit. With a normal map it is lit, and the first match picks its look: a height map gives
parallax (parallax occlusion with the `DODT` scale and passes when `DODT` has its parallax flag,
plain parallax otherwise), else a glow map gives glow, else an environment map gives an environment
reflection. On the masters 34 sets have `0x1`, 57 `0x2`, 4 `0x4`, one `0x5`, and 193 `0x6`, which
are the race head and skin sets with model-space normals.
