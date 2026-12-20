---
type: File Format
title: DDS texture container
description: On-disk layout of Skyrim SE .dds textures.
tags: [format, texture, dds, bcn, rgba8888, bgra8888, xrgb8888, rgb888, l8, volume, rendering]
---

# DDS texture container

DDS (DirectDraw Surface) is the file format of every Skyrim SE texture.

Reference: the Microsoft
[DDS programming guide](https://learn.microsoft.com/en-us/windows/win32/direct3ddds/dx-graphics-dds-pguide)
and its pages for `DDS_HEADER`, `DDS_PIXELFORMAT`, `DDS_HEADER_DXT10`, and `dxgiformat.h`.

## File layout

All integers are little-endian.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Magic `"DDS "` (`0x20534444`) |
| 4 | 124 | `DDS_HEADER` |
| 128 | 20 | `DDS_HEADER_DXT10`, only when the FourCC is `"DX10"` |
| after | rest | Mip levels, largest first, no padding |

### DDS_HEADER (124 bytes)

| Field | Size | Notes |
| --- | --- | --- |
| dwSize | 4 | Must be 124 |
| dwFlags | 4 | `DDSD_MIPMAPCOUNT` (`0x20000`) makes dwMipMapCount valid |
| dwHeight, dwWidth | 4 + 4 | Height comes first |
| dwPitchOrLinearSize | 4 | Checked for uncompressed formats only, see below |
| dwDepth | 4 | Slice count, read only for a volume. Volumes are found through dwCaps2 |
| dwMipMapCount | 4 | Used only with `DDSD_MIPMAPCOUNT`. Otherwise 1 level |
| dwReserved1 | 44 | Skipped |
| ddspf | 32 | `DDS_PIXELFORMAT`, below |
| dwCaps | 4 | Skipped |
| dwCaps2 | 4 | `0x200` cubemap, read only for a cube map use. `0x200000` volume, read only for a volume use |
| dwCaps3, dwCaps4, dwReserved2 | 12 | Skipped |

### DDS_PIXELFORMAT (32 bytes)

| Field | Size | Notes |
| --- | --- | --- |
| dwSize | 4 | Must be 32 |
| dwFlags | 4 | `DDPF_FOURCC` `0x4`, `DDPF_RGB` `0x40`, `DDPF_ALPHAPIXELS` `0x1`, `DDPF_LUMINANCE` `0x20000` |
| dwFourCC | 4 | Table below |
| dwRGBBitCount | 4 | 32 or 24 for the uncompressed RGB formats, 8 for L8 |
| dwRBitMask, dwGBitMask, dwBBitMask, dwABitMask | 16 | Table below |

FourCC to format: `DXT1` BC1, `DXT3` BC2, `DXT5` BC3, `ATI1` or `BC4U` BC4, `ATI2` or `BC5U`
BC5, `DX10` read the DXT10 header. `DXT2` and `DXT4` (premultiplied alpha) do not appear in
Skyrim SE.

The 32-bit formats have no FourCC. They use `DDPF_RGB` and bit masks:

| Format | R mask | G mask | B mask | A mask | Bytes in file | Vanilla use |
| --- | --- | --- | --- | --- | --- | --- |
| xRGB8888 | `0x00ff0000` | `0x0000ff00` | `0x000000ff` | 0 | B, G, R, X | Terrain |
| RGBA8888 | `0x000000ff` | `0x0000ff00` | `0x00ff0000` | `0xff000000` | R, G, B, A | Object LOD atlas |
| BGRA8888 | `0x00ff0000` | `0x0000ff00` | `0x000000ff` | `0xff000000` | B, G, R, A | Tree LOD atlas |

RGBA8888 and BGRA8888 also set `DDPF_ALPHAPIXELS`. The X byte of xRGB8888 has
no defined value.

24-bit RGB uses `DDPF_RGB` alone, bit count 24, and alpha mask 0. Each of the R, G, and B
masks names one byte of the 3-byte texel: `0xff`, `0xff00`, or `0xff0000`. The vanilla tint
masks use R `0xff0000`, G `0xff00`, B `0xff`, so the bytes are B, G, R. Rows have no padding.

8-bit luminance uses `DDPF_LUMINANCE` alone, bit count 8, and R mask `0xff`. Each byte is
one grey texel. Direct3D samples L8 as (L, L, L, 1). No vanilla file uses luminance with alpha
(`DDPF_ALPHAPIXELS`) or a wider bit count. Source: Microsoft `DDS_PIXELFORMAT` and "Map Direct3D 9
formats to Direct3D 10" (`D3DFMT_L8`).

Uncompressed rows have no padding. The size field must match when its flag is set:
`DDSD_PITCH` (`0x8`) needs `width * bytes per texel`, and `DDSD_LINEARSIZE` (`0x80000`) needs
`width * height * bytes per texel`. The tint masks and four 32-bit lens flare and effect
textures set `DDSD_LINEARSIZE`.

### DDS_HEADER_DXT10 (20 bytes)

| Field | Notes |
| --- | --- |
| dxgiFormat | See below |
| resourceDimension | 3 (`TEXTURE2D`), or 4 (`TEXTURE3D`) for a volume. Others are not supported |
| miscFlag | `0x4` (`TEXTURECUBE`) marks a cubemap, read only for a cube map use |
| arraySize | More than 1 is not supported. Only the DX10 header carries it, and no vanilla file has that header (below) |
| miscFlags2 | Alpha mode. Skipped |

Accepted `dxgiFormat` values, UNORM: BC1 71, BC2 74, BC3 77, BC4 80, BC5 83, BC7 98. The
`_SRGB` code is UNORM + 1: BC1 72, BC2 75, BC3 78, BC7 99. Codes 81 and 84 are BC4 and BC5
`_SNORM`.

## Mip level sizes

Level `i` is `max(1, w >> i)` by `max(1, h >> i)` pixels.

- BCn: `ceil(w_i / 4) * ceil(h_i / 4)` blocks of 4 x 4 pixels. A block is 8 bytes for BC1
  and BC4, and 16 bytes for BC2, BC3, BC5, and BC7.
- 32-bit formats: `w_i * h_i * 4` bytes, with `w_i * 4` bytes per row.
- 24-bit RGB: `w_i * h_i * 3` bytes in the file, `w_i * 4` bytes per row after widening.

A volume level `i` has `max(1, d >> i)` slices, where `d` is dwDepth. The level stores its
slices one after another, front to back, so its size is the slice size times the slice count.
Source: Microsoft, "DDS file layout for textures" (volume textures).

The full chain has `floor(log2(max(w, h, d))) + 1` levels.

## Vanilla textures

A sweep of every `.dds` in the vanilla archives (about 33,000 files) found:

- Only legacy FourCC headers. No DX10 header, so no BC7 and no declared sRGB. Mods use DX10
  and BC7.
- BCn files: mostly BC3, then BC1, and about 150 BC2.
- About 10,000 uncompressed files: face `_msn` normal maps, tint masks, interface art, and
  LOD atlases.
- 58 cubemaps, such as `textures\cubemaps\EyeCubeMap.dds`.
- 1 volume texture, `textures\effects\noisevolume.dds`: L8, 128 x 128 x 128, 8 mip levels, no DX10
  header, and `DDSD_DEPTH` (`0x800000`) set in dwFlags. The file is 2,396,873 bytes: the 128-byte
  header plus the sum of `n * n * n` for n = 128, 64, ..., 1. This exact match confirms the
  slices-per-level layout. Its only use is described in [Volume textures](#volume-textures).

## Cubemaps

A cubemap stores six square faces one after another, each with its own full mip chain, in
the order +X, -X, +Y, -Y, +Z, -Z. A legacy header sets `DDSCAPS2_CUBEMAP` (`0x200`) and one
bit per face (`0xFC00`). A DX10 header sets `miscFlag` `0x4`
instead. Source: Microsoft, "DDS file layout for textures" and `DDS_HEADER`.

- Some textures are 8192 pixels wide, not only 4096.

## Color space

The DX10 `_SRGB` code is only a hint. BC4 and BC5 have no sRGB formats. Legacy FourCC files
carry no color space at all.

## Face textures

The chargen face is painted on the CPU, so two kinds of file are also decoded there:

- The face color map, such as `textures\actors\character\male\malehead.dds`, is BC1
  (1024 x 1024 on this install).
- The tint masks under `textures\actors\character\character assets\tintmasks\` use a
  24-bit `DDPF_RGB` layout (flags `0x40`, bit count 24) at 512 x 512. The mask is gray, so
  the red channel is the coverage.

The terrain LOD brightness fit needs only the mean
colour of a texture, and a 4 x 4 mip of a Skyrim texture has the same mean as its top level
to within 5 percent.
A BC1 block with `color0 <= color1` uses the three-color mode with transparent black. A BC3
color block always uses four colors.

## Volume textures

### Where the game uses the noise volume

A byte search of every vanilla archive (meshes decompressed), every plugin, and
`SkyrimSE.exe` for `noisevolume` found one consumer. On 2026-10-31:

- Two Dragonborn meshes, `meshes\dlc02\effects\mq03skaalvilliagebarrier02.nif` and
  `...03.nif`, name `textures\effects\NoiseVolume.dds` as the `BSEffectShaderProperty`
  source texture of one shape, `CloudsReversed01:0` (clamp mode 3, wrap). The shape is one
  layer of the storm barrier around the Skaal village.
- No vanilla record places either mesh. The one placed barrier, the `STAT`
  `MQ03SkaalVillageBarrier01` (`Dragonborn.esm:029D26`), uses
  `mq03skaalvilliagebarrier.nif`, which does not use the volume.
- No other mesh, plugin record, or the game program names the file.

So the real game never shows the noise volume, and the reference game cannot show how a
volume in a 2D effect slot looks. Direct3D 11 does not define the result of sampling a 3D
resource through a 2D shader slot.

The game's effect shaders declare every texture slot, the source slot included, as a 2D
texture, in all of their variants. No effect shader reads a 3D texture, so the result of a
volume in that slot depends on the graphics layer.

### What the reference game shows

On 2026-11-15 the reference game (Direct3D 11 through DXVK) drew a test copy of the barrier mesh
in the prefix, never in the repo (`.logs/volume-check/`, local only). The copy turned off the
volume shape's vertex colours, vertex alpha, and falloff, gave it a white opaque effect colour,
and made every other layer transparent. A spawned `MQ03SkaalVillageBarrier01` used it.

- With `NoiseVolume.dds` as the source, the shape drew nothing: the sky above the player kept
  its clouds, with a mean grey level of 143.
- With a 2D texture of the same name length (`fxfog01tile.dds`) in its place, the same view
  darkened to a grey level of 57.

So a volume in an effect source slot samples as transparent black, and the shape is invisible.
