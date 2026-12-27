---
type: Game Behaviour
title: Effect shapes
description: How the game works out the colour, alpha, light, fog, and blend of a shape or a particle
  with an effect shader, and what a refraction shape bends.
tags: [rendering, material, particles, weather]
---

# Effect shapes

A shape with a [`BSEffectShaderProperty`](../formats/nif-materials.md#bseffectshaderproperty),
such as a smoke disc, a fire card, or waterfall foam, has no surface light. A particle follows the
same rules, with the particle colour in the place of the vertex colour.

## The colour

The game works on stored values, the numbers in the files and in the frame. It applies no gamma
step to them. In order:

1. The base colour, by the table below.
2. Times `mix(1, C, lighting influence / 255)`, with C the [light or the
   emittance](#light-and-emittance).
3. The [fog](#fog-by-the-blend-pair).
4. Times 0.8333 (1/1.2), for the colour only. The pairs 1, 2 and 4, 7 do not take it, and it is 1
   while the game draws its menus.

Nothing limits the result to 1, so a stack of flames can get brighter than white. Only the [tone
mapping](image-space.md#hdr-tone-mapping) brings it down.

| Palette flag | Base colour |
| --- | --- |
| None | texture x vertex colour x base colour x emissive multiple |
| Palette colour | palette colour at (texture green, vertex red x base red) x emissive multiple |

With a palette colour, the other channels of the texture, of the vertex, and of the base colour
are not used.

| Palette flag | Alpha |
| --- | --- |
| None | texture alpha x vertex alpha x base alpha x falloff x soft fade x object fade |
| Palette alpha | palette alpha at (texture alpha, the product of the other five) |

- A palette clamps at its edges. Vanilla palettes are 2D, for example
  `textures\effects\gradients\GradWhiteWater.dds` is 512 x 128, so the second coordinate matters.
- With the vertex colour flag off, the vertex colour and the vertex alpha count as 1. A strip
  always uses its colour. A shape without a source texture takes 1 for it.
- Falloff: worked out per vertex, `smoothstep(stop, start, |N . V|)` mixes the stop opacity into
  the start opacity. A shape without normals uses 1. It changes the alpha only.
- Soft effect: the alpha fades in over the soft falloff depth in front of the scene behind the
  shape, so a smoke card shows no hard line where it crosses the ground. For each pixel, the soft
  fade is `saturate((scene depth - pixel depth) / soft falloff depth)`, with both depths along the
  view direction in units. A pixel of a soft shape with an alpha below 0.003 is not drawn.
- Weapon blood: the shape draws only while its weapon is bloody. Vanilla weapons, and even forks
  and knives, hold such a shape with `textures\blood\BloodEdge01.dds`.

Example: texture 0.5, vertex 1, base 0.8, multiple 2, no light and no fog. The shape writes 0.5 x
0.8 x 2 x 0.8333 = 0.667. With the pair 6, 0 and an alpha of 0.5, the frame gains 0.333.

## The blend

The blend works on the stored values of the frame too.

| Pair in the file | Drawn as |
| --- | --- |
| 6, 7, or no blend with a material alpha below 1 | colour x alpha + frame x (1 - alpha) |
| 6, 0; 0, 0; and 6, 9 | colour x alpha + frame |
| 4, 7 | frame x (colour x alpha + 1 - alpha) |
| 1, 2 and 4, 1 | frame x colour |

So a pair of `ONE`, `ONE` still takes its alpha. With 1, 2 and 4, 1 the alpha counts only for the
alpha test.

Glow cards are additive. So is `wrlodwindowglow01.nif`, the window glow of the low-detail Whiterun
that the `WhiterunLODlights` reference places in Tamriel. Its `XEMI` emittance
(`FXLightRegionInvertWindowWhiterun`) darkens it by day.

## Light and emittance

C is one of these, and it is not limited to 1:

- Effect lighting: the sum of `(1 - saturate(d^2 / r^2)) x colour` over at most 4 point lights,
  plus the directional colour times its dimmer and the image space sunlight scale. The directional
  colour is the weather's effect lighting outdoors ([weather](../formats/weather.md#nam0-colors))
  and the cell's directional colour indoors. There is no `N . L`, no six-axis ambient, and no
  facing side.
- External emittance: when the placed reference has an `XEMI` emittance, that colour replaces the
  scene light. It still goes through the lighting influence, so at an influence of 0 it changes
  nothing.
- Neither: 1.

The [Lights and FX tutorial](https://ck.uesp.net/wiki/Bethesda_Tutorial_Lights_and_FX) says that
near a shadow light the mist "inherits the directional/ambient light of the cell, but not the
light", so a light with a shadow type in its `LIGH` flags does not light an effect shape. It also
says that emittance "will prevent the mist from being affected by any other light". `XEMI` names a
`LIGH` or a `REGN`. A light gives its colour. A region gives the `Effect Lighting` colour of its
weather at the current hour ([Reference](https://ck.uesp.net/wiki/Reference)). The game keeps a
[weather per region](#region-emittance-in-the-game).

## Fog by the blend pair

The fog amount f is the one of [every blended shape](../sky/weather.md#fog). What it does to an
effect shape goes by the pair in the file, not by the pair it is drawn as:

| In the file | Fog |
| --- | --- |
| 1, 2 (`ZERO`, `SRC_COLOR`) and 4, 7 (`DEST_COLOR`, `INV_SRC_ALPHA`) | Towards white by `saturate(1.5 x f)` |
| Destination 0 (`ONE`) | Towards black: colour x (1 - f) |
| 6, 7; 6, 9; 4, 1; any other pair; and no blend | Towards the fog colour by f |

## Refraction shapes

A refraction shape draws no colour. After all blended shapes and effects, it writes a direction
and a strength into an image of its own. The [image space pass](image-space-chain.md) then moves
the pixels of the finished picture by that image, before the tone mapping. So a flame at that
pixel bends, behind the shape and in front of it. At strength 0 nothing bends.

## Membranes

A membrane follows [its own formula](../formats/effect-shaders.md#how-the-game-draws-a-membrane):
it adds the fill colour to the texture instead of multiplying. An ordinary model that hangs on an
actor follows this page.

## Region emittance in the game

The emittance regions, such as `FXLightRegionInvertWindowWhiterun`, lie in `FXLightWorldSpace`.
Each of its 13 vanilla regions lists one weather at 100%, such as `FXWthrInvertWindowsWhiterun`.
That worldspace is never the player's, so such a region's weather is never the active one.

Each region keeps one current weather:

- When its colour is needed and it has none, the game rolls one from the region's `RDWT` list. The
  chances are the weights in the list, or the value of the global that an entry names. Without a
  result the region gets the default weather, `WTHR` `0x00015E`.
- Each time the active weather changes, the game visits every region. A region whose list holds
  the new active weather takes it. Every other region rolls again from its own list.
- The colour is worked out in each frame from that one weather, by its `Effect Lighting` colour
  and the time of day. Two weathers of a region never blend, so a change shows at once.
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

The active weathers' own night `Effect Lighting` colours are blue, for example `SkyrimClear`
(0.08, 0.37, 0.58), so the glow does not take the active weather. The changes fall at the
`SkyrimClimate` sunrise (05:30 to 10:00) and sunset (16:00 to 20:30) times, each widened by half
an hour ([time-of-day blend](../sky/weather.md#time-of-day-blend)).

The emittance colour times its multiplier joins the light sum, with the sun, point, and ambient
light, before the sum multiplies the diffuse texture. So the glow is `albedo * emittance *
multiplier`, then times the vertex colour. Fog then blends the whole lit colour, emittance
included, toward the fog colour. Storm fog reaches full strength much nearer than clear fog, so it
likely explains the glow lost under `SkyrimStormRain`. The lighting has no hour or weather factor
of its own, and the sunlight scale of the image space multiplies only the sun, not the emittance.

The drop in brightness from 19:00 to 21:00 comes from the weather's image space, which blends by
the same hour weights. At 19:00 the weights are sunset 0.8 and night 0.2, and at 21:00 night is 1.
The two `SkyrimClear` image spaces grade the glow very differently:

| `IMGS` | Saturation | Brightness | Contrast | Tint amount | Tint colour |
| --- | --- | --- | --- | --- | --- |
| `ISSkyrimClearDUSK` | 1.5 | 1.2 | 1.5 | 0.45 | (0.89, 0.52, 0.43) |
| `ISSkyrimClearNIGHT` | 1.4 | 1.25 | 1.5 | 0.8 | (0.51, 0.53, 0.52) |

The night tint moves 80% of each colour toward its luminance times a grey, so a warm glow loses
most of its red. The dusk tint is orange and weaker, so the orange stays. Run through the [image
space grade](image-space.md#hdr-tone-mapping) over a dark base, a glow of `0.25 * key` adds about
(98, 41, 15) of 255 at dusk and (59, 52, 35) at night: the red falls by about 40%, and the colour
turns from orange to yellow, as the game shows.
