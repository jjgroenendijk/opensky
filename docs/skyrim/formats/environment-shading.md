---
type: File Format
title: Environment shading records
description: Skyrim SE SPGD precipitation, VOLI volumetric lighting and MATO directional material records.
tags: [format, plugin, rendering, weather]
---

# Environment shading records

Three small records shape the look of the world around the player. `SPGD` is rain and
snow particles. `VOLI` is volumetric lighting (god rays through fog). `MATO` is the snow
or moss layer that covers the top of statics.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## SPGD

`DATA` is 40 bytes in the original game and 48 bytes in SE; the install has both (18
records). `ICON` is the particle texture.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | float | Gravity velocity |
| 4 | float | Rotation velocity |
| 8 | 2 floats | Particle size X, Y |
| 16 | float | Center offset min |
| 20 | float | Center offset max |
| 24 | float | Initial rotation range |
| 28 | 2 uint32 | Subtexture count X, Y |
| 36 | uint32 | Type: 0 rain, 1 snow |
| 40 | uint32 | Box size (48 bytes only) |
| 44 | float | Particle density (48 bytes only) |

## VOLI

Every member is its own float field: `CNAM` intensity, `DNAM` custom color contribution,
`ENAM` `FNAM` `GNAM` red, green, blue, `HNAM` density contribution, `INAM` density size,
`JNAM` density wind speed, `KNAM` density falling speed, `LNAM` phase function
contribution, `MNAM` phase function scattering, `NNAM` sampling range factor. A weather
links four of them, one per time of day, through `WTHR HNAM`.

## MATO

| Field | Type | Meaning |
| --- | --- | --- |
| `MODL` | model group | Material mesh; the game never loads it |
| `DNAM` | bytes, repeats | One saved shading property, below |
| `DATA` | 28 to 52 bytes | See below |

`DATA` holds falloff scale, falloff bias, noise UV scale, material UV scale, and a
projection vector (3 floats). Later versions add a normal dampener (32 bytes), a
single-pass color and flag (48 bytes), and a snow flag (52 bytes). The install has all
four sizes over 74 records.

Each `DNAM` is a small NIF stream of its own, with the normal NIF header line, version 20.2.0.7.
It holds one property: a lighting shader property with its texture set, an alpha property, or an
effect shader property. The game uses only the lighting shader ones, and the last of them wins. It
builds the other two kinds and ignores them. The property is the look of an overlay material
([directional materials](../rendering/surface-shading.md#directional-materials)). A single-pass
material does not read it, such as the two volcanic crystal materials of `Dragonborn.esm`.

A record that overrides the material replaces the data. `Update.esm` overrides `MarkarthMoss` and
`TundraMossMaterialObject` without a `DNAM`, so their moss does not show. Nine winning overlay
records have data in use: `IceShader01`, `SnowMaterialGlacier`, `SnowMaterialGlacierSlab`,
`FalmerDirectionalShader01`, `FalmerLightDirectionalShader01`, `BurningTest`,
`DLC1SnowMaterialIceWall`, `DLC2SnowMaterialLakeSurface`, and `DLC02IceShader01`.

## Precipitation mapping

The rain and snow box reads every `DATA` value of the `SPGD` that a weather names in
`WTHR MNAM`. Type 0 is rain and type 1 is snow. The `ICON` texture is cut into the `DATA`
subtexture count of cells; a grid side of 0 or over 16 is read as 1. A record left without a
box size uses 4096, and a density of 0 counts as 1.
[Precipitation](../sky/precipitation.md) gives how each value is drawn.
