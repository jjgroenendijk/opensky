---
type: Subsystem
title: NIF materials in OpenSky
description: How OpenSky turns BSLightingShaderProperty, BSEffectShaderProperty, sky and
  water shaders, and NiAlphaProperty into engine materials.
tags: [format, mesh, material, texture, rendering]
---

# NIF materials in OpenSky

The block layouts, flag meanings, and vanilla data are on
[the Skyrim page](../../skyrim/formats/nif-materials.md). This page covers how OpenSky reads
them.

## BSLightingShaderProperty

A refraction shape, such as the heat-haze dome in `fireplacewood01burning.nif`, has a normal
map in slot 0, so OpenSky loads it as the normal map and draws the shape
in the [refraction pass](surface-shading.md).

A shape with the tree animation flag stores its wind weight in the vertex alpha. OpenSky sets
that alpha to 1, so it does not cut the branch away.

How the renderer shades the lit-surface terms is in [surface shading](surface-shading.md).

## Skin and face tints

OpenSky converts the linear samples to gamma 2.2 for the overlay blend.

OpenSky multiplies the skin colour into the vertex colours of the skin-tint shapes only, so the
armour shapes in the same model keep their colour.

## BSEffectShaderProperty

OpenSky reads the flag bits as the [shading below](#effect-shapes) says. The own-emit rule is a
reading of `nif.xml` ("will not absorb light"), not a fact checked on data.

## BSWaterShaderProperty

OpenSky does not decode the block. The shape gets the engine water-surface material, and the
[water pass](water.md) draws it with the `WATR` look of its cell.

## BSSkyShaderProperty

OpenSky draws a sky shape unlit and double-sided, with its texture, UV transform, and
vertex colours and alpha. Every type but the sky dome itself blends. The weather sky uses
its own pipeline; this material is what the mesh preview and any other mesh path see.

## Draw state

The "Assume_Shadowmask" bit takes the sun shadow too: OpenSky reads it from the shadow map.

`BSEffectShaderProperty` shapes read the same depth and decal bits. The "Material depth and
decal flags" switch in Surface Shading turns the depth, decal, and dither flags off.

## Flags with no read

OpenSky already behaves as these flags ask, so it does not read them:

| Flag | Why no read is needed |
| --- | --- |
| SLSF1 bit 1 `Skinned` | The skin instance decides skinning |
| SLSF1 bit 25 `Remappable_Textures` | Alternate textures (`MODS`) apply to any shape. The 11 swaps on shapes without the bit are wanted |

The same holds for `Skinned` on a `BSEffectShaderProperty`.

OpenSky picks the scroll rate of a refraction shape, because Skyrim blocks have no period
field. With nothing to scroll, a shape with bit 16 and without bit 15 draws as a plain lit
shape. The block's refraction strength scales the bend.

## Texture paths

OpenSky makes a VFS key like this:

1. Lowercase, and `\` becomes `/`.
2. Remove a leading `/` and `data/`.
3. Cut everything before the last `textures/`.
4. Add `textures/` in front if it is missing.
5. An empty path gives no texture.

A texture that does not exist gets the placeholder.

## Engine material

Each (shader, alpha) pair becomes one material: texture keys, UV transform, alpha,
glossiness, specular, double-sided, alpha blend and test, and the lit-surface terms with
their textures and constants. Water and sky shaders get a
plain fallback material, untextured but drawn. Effect shaders used by particles go to the
particle path instead (see [NIF particle systems](nif-particles.md)).

### Effect shapes

A mesh shape with an effect shader draws with the effect's source texture, UV transform,
double-sided flag, base color, falloff, and greyscale palette, plus its `NiAlphaProperty`.
The palette lookup and the effect flags are on the Skyrim page.

A source texture that is a volume samples transparent black; see
[volume textures](dds.md#volume-textures).

Particle systems take the emittance of their reference too.

An effect shape with no source texture is skipped, because the static path has no look for it.

An effect block that does not decode keeps the fallback material.

The emittance colour joins the light sum as [the Skyrim page](../../skyrim/formats/nif-materials.md#region-emittance-in-the-game)
describes.
