---
type: Subsystem
title: DDS texture container in OpenSky
description: How OpenSky reads DDS textures, uploads them to Metal, and draws volume textures.
tags: [format, texture, dds, bcn, rgba8888, bgra8888, xrgb8888, rgb888, l8, volume, rendering]
---

# DDS texture container in OpenSky

The file layout is on [the Skyrim page](../../skyrim/formats/dds.md).

OpenSky reads 2D
textures in BC1 to BC5 and BC7, three 32-bit formats (xRGB8888, RGBA8888, and BGRA8888),
24-bit RGB, and 8-bit luminance (L8). Each 32-bit or compressed format maps to a native Metal
pixel format. Metal has no 24-bit or luminance format, so the parser widens each 24-bit or L8
texel to 4 bytes. It also reads cubemaps and volume (3D) textures when the caller asks.
`DXT2` and `DXT4` are not supported. Other bit counts, flags, or masks are rejected, and so are
the BC4 and BC5 `_SNORM` codes 81 and 84, and luminance with alpha or a wider bit count.

OpenSky writes 255 into the X byte of xRGB8888 before upload. The parser hands out each 24-bit
level as xRGB8888 bytes (B, G, R, 255), and each L8 level as xRGB8888 bytes (L, L, L, 255). A
file with neither `DDSD_PITCH` nor `DDSD_LINEARSIZE` is read; the mip chain size check still
applies.

A mip count above the full chain is an error. So is a chain that runs past the end of the file.
Extra bytes at the end are allowed.

## Vanilla textures

Mods use DX10 and BC7, so OpenSky still reads them. OpenSky reads the three 32-bit formats and
24-bit RGB (188 files). A cubemap used as a 2D texture throws `unsupported` and gets a
placeholder. Every vanilla texture parses (census of 32,918 files).

## Cubemaps

OpenSky needs all six faces.

The parser reads a cubemap only when the caller asks for a cube map, because a 2D slot
cannot sample it. The renderer loads environment maps that way and uploads them as a
Metal cube texture. A missing or broken cube map gets a black cube, so it reflects
nothing.

## Color space

The renderer chooses the color space by use. A
diffuse texture uses the sRGB Metal format. A normal or data map uses the linear format.

xRGB8888 and BGRA8888 upload as BGRA8. RGBA8888 uploads as RGBA8. Missing alpha becomes
fully opaque. Stored alpha is kept.

## CPU decode

The chargen face is painted on the CPU: the CPU decoder reads the top level of BC1, BC3, the
three 32-bit formats, and 24-bit RGB.
It can also read one small mip instead, for the terrain LOD brightness fit. The painted result is
written back as an RGBA8888 file with a box-filtered mip chain, so the normal texture path
uploads it.

## Volume textures

### How OpenSky draws it

- The loader uploads a volume as a Metal 3D texture with its full mip chain, one slice
  after another per level. A volume that fails to load gets a mid-grey 1 x 1 x 1 volume, so
  the frame goes on.
- A colour load of a volume file gets the 2D colour placeholder, because a 2D slot cannot
  sample it. The texture library remembers that the file is a volume.
- An effect shape whose source file is a volume samples transparent black, as the reference
  game does, so the shape draws nothing. Particles and every other 2D consumer keep the
  placeholder.

The vanilla barrier shape looks the same either way. Its vertex colours are black over almost
all of the shape, and its base colour is (0.196, 0.196, 0.216), so its effect colour is near
zero whatever the source holds.

`openskycli dds <path> --out <folder>` uploads a texture the way an effect shape does,
prints the uploaded type, size, and levels, and writes each slice of `--level` as a PNG.
`openskycli preview --mesh` of the barrier mesh draws the shape.
