---
type: File Format
title: NIF materials (Skyrim SE)
description: BSLightingShaderProperty, BSEffectShaderProperty, BSShaderTextureSet, and
  NiAlphaProperty layouts, shader flag meanings, and texture path rules.
tags: [format, mesh, material, texture, rendering]
---

# NIF materials

A `BSTriShape` links a shader property and an alpha property (see [NIF](nif.md)).
These blocks start with the `NiObjectNET` fields only (name, extra data, controller), not
the full node fields.

Reference: NifTools [`nif.xml`](https://github.com/niftools/nifxml/blob/develop/nif.xml).
This page covers the Skyrim layouts (streams 83 and 100). Fallout 4 and later move fields.

## BSLightingShaderProperty

A quirk: for this block only, a uint32 shader type comes before the `NiObjectNET` name.
`nif.xml` declares it inside `NiObjectNET` with `onlyT=BSLightingShaderProperty`. After the
`NiObjectNET` fields (fields in brackets are read but not kept):

| Type | Field | Notes |
| --- | --- | --- |
| uint32 | Shader flags 1 | `SkyrimShaderPropertyFlags1`; see "Draw state" and "Lit-surface terms" |
| uint32 | Shader flags 2 | `SkyrimShaderPropertyFlags2` |
| float x 2 | UV offset | |
| float x 2 | UV scale | |
| int32 | Texture set ref | `BSShaderTextureSet` |
| float x 3 | Emissive colour | |
| float | Emissive multiple | |
| uint32 | (Clamp mode) | |
| float | Alpha | 1 is opaque |
| float | Refraction strength | 0 to 1 |
| float | Glossiness | Specular power |
| float x 3 | Specular colour | |
| float | Specular strength | |
| float | Lighting effect 1 | Soft-light wrap |
| float | Lighting effect 2 | Rim-light power |

Then a tail that depends on the shader type. A block that ends early keeps the defaults.

| Type | Tail |
| --- | --- |
| 1 environment map | float environment map scale |
| 5 skin tint | float x 3 skin tint colour |
| 6 hair tint | float x 3 hair tint colour |
| 7 parallax occlusion | (float max passes, float scale) |
| 11 multi-layer parallax | float inner thickness, float refraction scale, float x 2 inner texture scale, float environment strength |
| 10 snow, 14 sparkle snow | float x 4 sparkle parameters |
| 16 eye | float eye cube map scale, (float x 3 left and right eye centres) |

On the real install, Ralof's FaceGen head (`facegeom\skyrim.esm\0002bf9d.nif`) shows the
layout: the eye shape ends `1.0, 10.0, 1.3, -2.40, 7.57, 3.75, 2.40, 7.57, 3.75` (lighting
effects, cube map scale, two eye centres), and the hair shapes end with the tint colour
`0.635, 0.604, 0.447`.

A refraction shape bends the image behind it, such as the heat-haze dome in
`fireplacewood01burning.nif` (flags 1 `0x82418309`, texture `VaporTileNormal_n.dds`). Its
slot 0 texture is a normal map.

A shape with the tree animation flag, such as a pine branch in `treepineforestdead01.nif`
(flags 2 `0x22008031`), stores its wind weight in the vertex alpha.

Which flag and slot turn on each lit-surface term is in "Lit-surface terms" below.

## Skin and face tints

Shader flags decide the tint of a face and of skin. The shader type number does not.

| Shape | Condition | Tint |
| --- | --- | --- |
| Skin | SLSF1 bit 21 (`FaceGen_RGB_Tint`) | The actor's skin colour |
| Face | SLSF1 bit 10 (`Facegen_Detail_Map`) without bit 21 | Slot 6, the face tint, and slot 3, the detail map |
| Hair | Type 6 | The hair colour |

All 1684 vanilla type 5 shapes set bit 21, and no other type does. The formulas are in
[surface shading](../rendering/surface-shading.md#faces-skin-and-hair).

A baked FaceGen head, such as `facegeom\skyrim.esm\<id8>.nif`, names its tint at slot 6. The
game does not use that name. It loads `facegendata\facetint\<plugin>\<id8>.dds` of the NPC
whose face it draws ([FaceGen paths](actors.md)). A worn shape with bit 10 and without bit 21
becomes a skin shape.

The skin colour is the `NPC_ QNAM` texture lighting colour, a Traits-tab field. Ralof's is
`0.776, 0.690, 0.659`; over all 5118 vanilla NPCs the values run from 0 to 1.

The type 5 and 6 tails also store a tint colour. An actor's own colour replaces it: `QNAM` on a
skin shape, and [twice the hair colour](head-parts.md#hdpt) on an assembled hair head part. A
baked FaceGen head already holds the actor's hair colour in its hair shapes, as Ralof's does.

## BSEffectShaderProperty

The material of an effect: glow, additive particles, unlit effects. Both Skyrim streams use
the same layout. There is no shader type before the name here. After the `NiObjectNET`
fields:

| Type | Field | Notes |
| --- | --- | --- |
| uint32 | Shader flags 1 | `SkyrimShaderPropertyFlags1` |
| uint32 | Shader flags 2 | `SkyrimShaderPropertyFlags2` |
| float x 2 | UV offset | |
| float x 2 | UV scale | |
| SizedString | Source texture | Effect texture path |
| byte | Texture clamp mode | `TexClampMode` |
| byte | Lighting influence | 0 to 255: the share of scene light an effect-lit shape takes |
| byte | (Env map min LOD) | |
| byte | (Unused) | |
| float | Falloff start angle | Cosine of the angle |
| float | Falloff stop angle | |
| float | Falloff start opacity | |
| float | Falloff stop opacity | |
| float x 4 | Base color | Emissive color with alpha |
| float | Base color scale | RGB multiplier |
| float | Soft falloff depth | World units over which a soft effect fades in |
| SizedString | Greyscale texture | Palette for greyscale-to-color |

At streams 83 and 100 there is no refraction power (`nif.xml` has it only for Fallout 76),
and no environment, normal, or mask textures or luminance fields (Fallout 4 and later).

Flag bits:

| Flags | Bit | Meaning |
| --- | --- | --- |
| 2 | 4 | Double-sided |
| 2 | 0 | Z buffer write. Cleared means no depth write |
| 1 | 3 | Vertex alpha |
| 1 | 4, 5 | Greyscale to palette color, alpha |
| 1 | 6 | Use falloff |
| 1 | 22 | Own emit: the shape stays unlit, even with effect lighting |
| 1 | 26, 27 | Decal, dynamic decal |
| 1 | 29 | External emittance |
| 1 | 30 | Soft effect |
| 1 | 31 | Z buffer test. It is in flags 1, not flags 2 |
| 2 | 5 | Vertex colors |
| 2 | 17 | Weapon blood |
| 2 | 30 | Effect lighting |

`nif.xml` names bits 29, 30 (flags 1) and 30 (flags 2) without a description. The vanilla meshes
have 3796 effect blocks with soft effect (falloff depth 0.5 to 7000, median 32), 1750 with external
emittance, 1748 with effect lighting, and 310 with weapon blood. Lighting influence varies on
effect-lit blocks: 224 have 255, 100 have 191, 64 have 127. The 69 blocks with own emit never set
effect lighting too.

## BSWaterShaderProperty

A shape with this shader is a piece of placed water, such as a pool under a waterfall.

## BSSkyShaderProperty

The material of a sky mesh, such as the cloud dome, the stars, or a moon. After the
`NiObjectNET` fields: shader flags 1 and 2 (uint32 each), UV offset and UV scale
(float32 x 2 each), the source texture (`SizedString`), and the sky object type (uint32,
`nif.xml` `SkyObjectType`: 0 texture, 1 sun glare, 2 sky, 3 clouds, 5 stars, 7 moon and
stars mask).

## BSShaderTextureSet

A uint32 count, then one SizedString per slot. Slot 0 is diffuse, slot 1 normal and
specular mask (in alpha). Slots 2 to 7 are glow or light mask, detail or height,
environment cube map, environment mask, face tint or inner layer, and back light or
specular map. On a FaceGen shape, slot 3 is the detail map and slot 6 the face tint.

## Draw state

These flags change how a shape draws, not how it is lit. The first set of rows come from
`nif.xml`. The counts are over every lit shape in the vanilla archives.

| Flag | Meaning |
| --- | --- |
| SLSF1 bit 31 `ZBuffer_Test` | Depth test. Cleared: the shape draws over everything |
| SLSF2 bit 0 `ZBuffer_Write` | Depth write. 8281 shapes clear it, nearly all with an alpha property |
| SLSF1 bits 26, 27 `Decal`, `Dynamic_Decal` | Depth pulled toward the eye. Mostly hair cards and skin overlays |
| SLSF1 bit 9 `Cast_Shadows` | Casts a sun shadow |
| SLSF1 bit 8 `Recieve_Shadows` | Takes the sun shadow |
| SLSF2 bit 7 `Assume_Shadowmask` | Takes the sun shadow too. The game reads it from its screen shadow mask |
| SLSF2 bits 1, 2, 31 LOD | Terrain and object LOD: no shadows and no point lights |
| SLSF1 bit 19 `Screendoor_Alpha_Fade` | Alpha becomes a 4 x 4 dither of whole pixels instead of a blend |
| SLSF2 bit 3 `No_Fade` | On a lit shape: no distance fade of its refraction, and none of a decal shape. It does not stop the [object fade](../rendering/object-fade.md) |
| SLSF1 bit 3 `Vertex_Alpha` | Without it the vertex alpha is ignored |
| SLSF2 bit 5 `Vertex_Colors` | Without it the vertex colour is ignored |
| SLSF1 bit 15 `Refraction` | Drawn in the refraction pass: the scene behind, bent by the slot 0 normal map |
| SLSF1 bit 16 `Fire_Refraction` | With bit 15, the normal map scrolls upward, as heat over a fire |

`nif.xml` describes bit 3 as "Enables using alpha component of vertex colors". 40424 vanilla
shapes store a vertex alpha below 1 without the bit, among them 6709 hair shapes and every
terrain LOD shape. With bit 29 (tree animation) the alpha is wind weight and is ignored too.
No vanilla shape stores a vertex colour below 0.95 without bit 5.

## Flags with no effect on the reading

| Flag | Data |
| --- | --- |
| SLSF1 bit 1 `Skinned` | Every vanilla shape with a skin instance sets the bit, and no other shape does |
| SLSF1 bit 25 `Remappable_Textures` | 2311 of 2322 vanilla alternate-texture swaps (`MODS`) target a shape with the bit. The other 11 are the ash-covered logs of Dragonborn |

The Fallout 3 flags in `nif.xml` describe bit 16 as "switches on refraction power/period",
and the period as the "rate of texture movement for refraction shader". Skyrim blocks have
no period field. 51 vanilla shapes set bit 16 without bit
15, such as the flame atronach's body. The block's refraction strength (0 to 1, "the amount of
distortion") is the amount of bend.

## Lit-surface terms

A term is on only when its texture slot names a texture, except where a row says so. The rules
follow NifSkope's `glproperty.cpp`. SLSF1 and SLSF2 are shader flags 1 and 2.

| Term | Condition | Texture |
| --- | --- | --- |
| Model-space normals | SLSF1 bit 12 | Slot 1 |
| Specular | SLSF1 bit 0 | Normal alpha, or the red of slot 7 on a model-space shape; black without a slot 7 |
| Emissive | SLSF1 bit 22 | None; colour times multiple |
| Glow map | Type 2 and SLSF2 bit 6 | Slot 2 scales the emissive colour |
| Soft light | SLSF2 bit 25 | Slot 2 light mask |
| Rim light | SLSF2 bit 26 | Slot 2 light mask |
| Back light | SLSF2 bit 27 | Slot 7 |
| Face tint and detail | SLSF1 bit 10 without bit 21 | Slots 6 and 3; both have a default |
| Parallax | Type 3 and SLSF1 bit 11 | Slot 3 height map |
| Environment | Type 1 and SLSF1 bit 7, type 16 and SLSF1 bit 17, or multi-layer | Slot 4 cube map |
| Environment mask | Environment | Slot 5; otherwise the normal alpha |
| Multi-layer parallax | Type 11 and SLSF2 bit 24 | Slot 6 inner layer |
| Tint colour | SLSF1 bit 21, or type 6 | None; the tail colour |
| Hair soft light | SLSF1 bit 18 | None; caps the direct light |
| Anisotropic specular | SLSF2 bit 21 | None; the highlight follows the strand |
| Reflection lit with the surface | Environment and SLSF2 bit 15 | Without the bit the reflection adds unlit |
| External emittance | SLSF1 bit 29 | None; the reference's `XEMI` light or region colour replaces the emissive colour |
| Sparkle | Type 10 or 14, SLSF1 bit 23, and SLSF2 bit 9 | The game's projected noise; the tail parameters |
| Snow | SLSF2 bit 28 without bit 29, or SLSF1 bit 30; no LOD flag; improved snow on | None; the diffuse alpha is the mask |
| Landscape noise | Type 18 | `textures\terrain\noise.dds`, which the shape does not name |

nif.xml describes bit 18 as "keeps from going too bright under lights (hair shader only)".
The 406 vanilla shapes with bit 29 are mostly lit windows (type 2), and their own emissive
colour is black, so without the reference colour they do not glow.

Ralof's head (type 4, flags 1 `0x82401703`, flags 2 `0x02008021`) uses model-space normals,
specular from slot 7, soft light with the slot 2 mask, the slot 3 detail map, and the slot 6
face tint. His body and hands (type 5) use the same terms without the face maps.

Vanilla paths vary a lot: mixed case, `\` or `/`, with or without `textures\`, and
sometimes a leading `data\`. Some are absolute paths from the exporter's machine, for
example `textures/skyrimhd/build/pc/data/textures/...`.

Almost all vanilla diffuse paths resolve. About 200 name textures that do not exist
(`textures/err` markers, old effect paths).

## NiAlphaProperty

The `NiObjectNET` fields, then uint16 alpha flags and a uint8 threshold (`nif.xml`
`AlphaFlags`):

| Bits | Meaning |
| --- | --- |
| 0 | Blend on |
| 1-4 | Source blend mode (`AlphaFunction`) |
| 5-8 | Destination blend mode (`AlphaFunction`) |
| 9 | Alpha test on |
| 10-12 | Test function. 4 (greater) is the default |
| 13 | No sorter |

The threshold (0 to 255) is compared with the sampled alpha. Foliage cutouts use alpha test
with a threshold. For example, the thatch roof of `farmhouse01.nif` is double-sided with
alpha test at 0.5.

Every shape and every particle system can use only these pairs of blend modes. The numbers are source
and destination:

| In the file | Drawn as |
| --- | --- |
| 6, 7 (`SRC_ALPHA`, `INV_SRC_ALPHA`) | The same |
| 6, 0 (`SRC_ALPHA`, `ONE`) | The same |
| 0, 0 (`ONE`, `ONE`) | `SRC_ALPHA`, `ONE` |
| 6, 9 (`SRC_ALPHA`, `INV_DEST_ALPHA`) | `SRC_ALPHA`, `ONE` |
| 4, 1 (`DEST_COLOR`, `ZERO`) and 1, 2 (`ZERO`, `SRC_COLOR`) | `DEST_COLOR`, `ZERO` |
| 4, 7 (`DEST_COLOR`, `INV_SRC_ALPHA`) | The same |
| Any other pair | The blend mode of the draw before it stays |

With blending off, a total alpha below 1 is drawn as `SRC_ALPHA`, `INV_SRC_ALPHA`, and an alpha of 1
is opaque.

## Effect shapes

A mesh shape with an effect shader, such as a smoke disc, a fire card, or waterfall foam,
draws with the effect's source texture, UV transform, double-sided flag, base color,
falloff, and greyscale palette, plus its `NiAlphaProperty`. The palette lookup:

- Palette color: the color at (texture green, vertex red x base red), times the emissive
  multiple. The base color's green and blue are not used. Falloff is not part of it.
- Palette alpha: the alpha at (texture alpha, vertex alpha x base alpha x falloff x soft fade),
  used as it is. No alpha is squared.
- Falloff: worked out per vertex, `smoothstep(stop, start, |N . V|)` mixes the stop opacity
  into the start opacity. A shape without normals uses 1.

Vanilla palettes are 2D, for example `textures\effects\gradients\GradWhiteWater.dds` is
512 x 128, so the second coordinate matters.

The flags then change the result. Neither NifSkope nor `nif.xml` gives these rules, so they are a
reading of the Creation Kit wiki ([Lights and FX
tutorial](https://ck.uesp.net/wiki/Bethesda_Tutorial_Lights_and_FX),
[Weather](https://ck.uesp.net/wiki/Weather)):

- Effect lighting: in the game the color is times `lerp(1, C, lighting influence / 255)`, with
  `C` the sum of `(1 - saturate(d^2 / r^2)) x colour` over at most 4 point lights, plus the
  directional colour times its dimmer and sunlight scale: the weather's effect lighting outdoors
  ([weather](weather.md#nam0-colors)), the cell's directional colour indoors. There is no
  `N . L`, no six-axis ambient, and no facing side. The tutorial says that near a shadow light
  the mist "inherits the directional/ambient light of the cell, but not the light", so a light
  with a shadow type in its `LIGH` flags does not light an effect shape.
- External emittance: when the placed reference has an `XEMI` emittance, that color
  replaces the scene light. The tutorial says emittance "will prevent the mist from being
  affected by any other light". `XEMI` names a `LIGH` or a `REGN`. A light gives its
  color. A region gives the `Effect Lighting` color of its weather at the current hour
  ([Reference](https://ck.uesp.net/wiki/Reference)). The game keeps a weather per region.
  See [region emittance in the game](#region-emittance-in-the-game).
- Soft effect: the alpha fades in over the soft falloff depth in front of the scene behind
  the shape, so a smoke card shows no hard line where it crosses the ground.
- Weapon blood: the shape draws only while its weapon is bloody
  (visual effects). Vanilla weapons, and even forks and
  knives, hold such a shape with `textures\blood\BloodEdge01.dds`.

An additive shape (`NiAlphaProperty` with destination factor `ONE`) adds light to the frame.
Glow cards are additive. So is `wrlodwindowglow01.nif`, the window glow of the low-detail
Whiterun that the `WhiterunLODlights` reference places in Tamriel. Its `XEMI` emittance
(`FXLightRegionInvertWindowWhiterun`) darkens it by day.

### Fog by the blend pair

The fog amount f is the one of [every blended shape](../sky/weather.md#fog). What it does to an effect
shape goes by the pair in the file, not by the pair it is drawn as:

| In the file | Fog | After the fog |
| --- | --- | --- |
| 1, 2 (`ZERO`, `SRC_COLOR`) | Towards white by `saturate(1.5 x f)` | Nothing |
| 4, 7 (`DEST_COLOR`, `INV_SRC_ALPHA`) | Towards white by `saturate(1.5 x f)` | Colour x total alpha |
| 4, 1 (`DEST_COLOR`, `ZERO`) | Towards the fog colour by f | Colour x 0.8333 |
| Destination 0 (`ONE`) | Towards black: colour x (1 - f) | Colour x 0.8333 |

The pair 6, 9 is drawn as an additive one, but its fog goes towards the fog colour.

With 4, 1 and 1, 2 the total alpha, the vertex and texture alpha, and the soft fade do not change the
colour. They count only for the alpha test. With 4, 7 the frame becomes
`frame x (colour x alpha + 1 - alpha)`, so an alpha of 0 changes nothing.

### Region emittance in the game

The emittance regions, such as `FXLightRegionInvertWindowWhiterun`, lie in
`FXLightWorldSpace`. Each of its 13 vanilla regions lists one weather at 100%, such as
`FXWthrInvertWindowsWhiterun`. That worldspace is never the player's, so such a region's
weather is never the active one.

Each region keeps one current weather:

- When its colour is needed and it has none, the game rolls one from the region's `RDWT` list. The
  chances are the weights in the list, or the value of the global that an entry names. Without a
  result the region gets the default weather, `WTHR` `0x00015E`.
- Each time the active weather changes, the game visits every region. A region whose list holds the
  new active weather takes it. Every other region rolls again from its own list.
- The colour is worked out in each frame from that one weather, by its `Effect Lighting` colour and
  the time of day. Two weathers of a region never blend, so a change shows at once.
- A lightning flash adds the flash colour of the active sky times its strength, limited to 1.

The Whiterun window glow follows the weather time key:

| Condition | Glow | `FXWthrInvertWindowsWhiterun` key |
| --- | --- | --- |
| 01:00 to 05:00, 23:00, clear | warm yellow | night (0.95, 0.69, 0.22) |
| 06:00 to 08:00, clear | yellow turns orange, then dims | night to sunrise (0.49, 0.27, 0.06) |
| 13:00, clear | none | day (0, 0, 0) |
| 17:00 to 19:00, clear | orange | sunset (0.95, 0.46, 0.21) |
| 23:00, cloudy, rain, or fog | warm yellow, a little dimmer | night |
| 23:00, `SkyrimStormRain` | none | night; storm fog (far 10000) likely hides it |

The active weathers' own night `Effect Lighting` colours are blue, for example
`SkyrimClear` (0.08, 0.37, 0.58), so the glow does not take the active weather. The changes
fall at the `SkyrimClimate` sunrise (05:30 to 10:00) and sunset (16:00 to 20:30) times,
each widened by half an hour ([time-of-day blend](../sky/weather.md#time-of-day-blend)).

The emittance colour times its multiplier joins the light sum, with the sun, point, and
ambient light, before the sum multiplies the diffuse texture. So the glow is
`albedo * emittance * multiplier`, then times the vertex colour. Fog then blends the whole lit
colour, emittance included, toward the fog colour. Storm fog reaches full strength much nearer
than clear fog, so it likely explains the glow lost under `SkyrimStormRain`.
The lighting has no hour or weather factor of its own, and the sunlight scale of the
image space multiplies only the sun, not the emittance.

The drop in brightness from 19:00 to 21:00 comes from the weather's image space, which blends
by the same hour weights. At 19:00 the weights are sunset 0.8 and night 0.2, and at 21:00 night
is 1. The two `SkyrimClear` image spaces grade the glow very differently:

| `IMGS` | Saturation | Brightness | Contrast | Tint amount | Tint colour |
| --- | --- | --- | --- | --- | --- |
| `ISSkyrimClearDUSK` | 1.5 | 1.2 | 1.5 | 0.45 | (0.89, 0.52, 0.43) |
| `ISSkyrimClearNIGHT` | 1.4 | 1.25 | 1.5 | 0.8 | (0.51, 0.53, 0.52) |

The night tint moves 80% of each colour toward its luminance times a grey, so a warm glow
loses most of its red. The dusk tint is orange and weaker, so the orange stays. Run through
the [image space grade](../rendering/image-space.md#hdr-tone-mapping) over a dark base, a glow
of `0.25 * key` adds about (98, 41, 15) of 255 at dusk and (59, 52, 35) at night: the red
falls by about 40%, and the colour turns from orange to yellow, as the game shows.
