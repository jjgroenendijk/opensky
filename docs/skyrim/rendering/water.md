---
type: Game Behaviour
title: Water
description: How the game draws water: the weather multiplier, flow maps, the under-water view,
  the run-time cube map, and the colour chain of the water shader.
tags: [rendering, water]
---

# Water

Water has two sources. An exterior cell with water gets one flat plane at its water height. A placed
mesh whose shape uses `BSWaterShaderProperty` draws as water too, with the water type of its cell.
The record fields come from `WATR` ([exterior water records](../formats/water.md)).

## Weather

- **Weather.** Every frame the game multiplies the water type's shallow, deep, and reflection
  colours by the weather's water multiplier colour (`WTHR` `NAM0` component 14), blended by the
  time of day and the transition. The under-water fog colour, the shallow colour, takes the
  same multiplier. A
  weather with a form version below 36 gives white, so no change
  ([weather records](../formats/weather.md#nam0-colors)).

## Flow maps

A river or creek moves its surface along a flow map. In the install, `Update.esm` gives 627
exterior cells one of four water types with `FNAM` bit 3 set, such as `RiverWaterFlow`. Each
of these types names `textures\water\riverflow.dds` in `NAM5`, the flow noise, and sets the
flow-map scale at the end of `DNAM` to 1 ([water records](../formats/water.md)). Each cell has
its own flow map, `textures\water\<plugin>\flow.<x>.<y>.dds`, a 64 by 64 BGRA texture. The
install has 641 of them under `skyrim.esm`.

[Game screen effects](game-screen-effects.md#water-flow-maps) has the game's rule: the four
taps, the noise position and scroll, the two variants, and how the flow normal joins the wind
noise.

## Under the water

The game finds the water the camera is in each frame, with a short vertical test 15 units
above and below the camera. Under water it keeps the weather's or the cell's fog, tone map,
tint, and saturation. The water changes three things:

- **Depth of field.** The water's `INAM` image space gives only its four depth-of-field values:
  strength, distance, range, and flags ([post effects](post-effects.md#depth-of-field)). Its
  HDR, cinematic, and tint values are never read. With the vanilla values (distance -50,
  range 500, far only), everything past about 450 units is the blurred copy. A water without
  `INAM`, or with a strength of 0, gets no blur and no under-water fog.
- **Fog.** Inside the depth-of-field pass, after the blur, the game lays a fog over the
  tone-mapped image:
  - `f = saturate((z - near) / (far - near))`, with `z` the depth along the view axis and
    near and far from `DNAM` offsets 144 and 148;
  - result = `lerp(pixel, fog colour, f)`.

  The fog colour is the shallow colour (`DNAM` offset 40) times the weather's water multiplier,
  used as a display colour. The fog amount at offset 140 is not read, so the fog reaches 100
  percent at the far plane. A negative near plane moves the ramp toward the camera. The fog
  needs the game's depth-of-field option, because the same pass applies it.
- **The surface from below.** Fully under water, the game draws the water surfaces before the
  opaque scene, and they write depth. So a surface seen from below hides the sky and the shore
  above it. It uses its own shader: a flat colour
  `0.5 x (shallow x multiplier + reflectivity x reflection x multiplier)` with reflectivity from
  `DNAM` offset 20, a Fresnel term `F0 + (1 - F0)(1 - N.V)^5` with `F0` from offset 24, and,
  within 500 units, a refraction image offset by the normal times offset 152, mixed in by
  `saturate(1 - 0.002 x distance) x (1 - F)`. This shader has no fog of its own.

When the camera's near plane cuts the water line, a screen mask splits the frame at the line.
The fog and the under-water blur apply only below it; above it the weather's depth of field
stays.

Example: Lake Ilinalta uses `RiverWaterFlow`, with near -1400, far 2000, and shallow colour
38, 39, 24 of 255. `SkyrimClear` has the day water multiplier 0.686, 0.929, 0.839. A rock 600
units away gets `f = 2000 / 3400 = 0.59`. Past 2000 units everything is the fog colour 26, 36,
20.

The lighting does not change under water: the sun scale, the ambient light, and the volumetric
light have no under-water rule. The game keeps the same water type under the surface: it does
not switch to a `GNAM` related water ([water records](../formats/water.md)).

## The game's water shader

### Which cube map

With the game's cube map reflection option on, its built-in default, which no preset changes,
water whose type has the reflection flag reflects a cube map:

- Interior water uses the cell's `XWEM`. When the cell has none, it uses `sDefaultCubeMap`,
  `Cubemaps\CaveGreenCube_e.dds` in `Skyrim.esm`.
- Exterior water uses the worldspace's `XWEM`. When the worldspace has none, or its file is
  missing, the water renders [a cube map of its own](#the-run-time-cube-map).
- `Cubemaps\QuickSky_e.dds` is used only when there is neither a cell nor a worldspace.
- The named file must exist. A missing interior file likely gives no reflection map.

With the option off, the game renders a real reflection view instead.

### The run-time cube map

Exterior water whose worldspace names no `XWEM`, or names a missing file, reflects a cube map
the game renders each frame:

- 512 x 512 pixels per face, `RGBA16F`, each face a 90-degree view.
- The near plane is 1 unit; the far plane is the main camera's.
- The cube is centred on the player's head.
- It holds the sky and, when the world has LOD, the LOD land, objects, and trees. Four INI
  switches turn these four parts off; all are on by default. The player and the water are
  hidden.
- Each face is first cleared to the weather's sky-lower colour times 0.8333.
- One refresh draws two faces, at slots `k` and `5 - k` of the face order, so a full cycle
  takes 3 frames; the refresh delay setting defaults to 0. After each cycle the faces are sorted
  by when they were last drawn. On the world map, all six faces draw in each refresh.

### Colour chain

Cell water asks for the scene depth, a reflection, and a refraction. It is opaque: it does
not blend, and it writes only RGB, with alpha 0. It looks see-through only because it draws a
copy of the scene below it. The `DNAM` fields are in the
[water record](../formats/water.md#watr-colors-and-surface). In order:

1. **Normal.** Each layer's UV is (world xy + cell offset) / UV scale, plus a scroll of
   (sin dir, cos dir) x speed x seconds, wrapped to 0...1. With vertex UVs, the UV is the
   vertex UV / (scale x 0.001). A texel decodes as `n = 2t - 1`. Then
   `N = normalise(up + a1 (n1 - up) + a2 n2 + a3 n3)`: layers 2 and 3 add their whole vector,
   not only their slope. The flow-map variant replaces layers 2 and 3 with the flow normal.
   The normal is not faded by distance.
2. **Depth.** The scene depth gives the path of the view ray under the surface and the
   vertical depth below the plane. `sPath = saturate(path / fogFar)` and
   `sVert = saturate(vertical / fogFar)`, with `fogFar = max(DNAM 36, 1)`. The four depth
   properties (208 to 220) turn these into the weights `dR`, `dRf`, `dN`, and `dS`.
3. `N2 = normalise(up + dN (N - up))`. It is mixed with the wading normal by that normal's z,
   and not normalised again.
4. **Refraction.** The world position moves by `dRf x DNAM 152 x N.xy`, in world units, and is
   projected to the screen. A moved point above the water, such as a leg in front of it, takes
   the straight sample. The scene sample is x 1.2.
5. **Body** = `lerp(shallow, deep, sPath)`, with no sun or ambient term.
6. **Water fog.** `f = 1 - saturate((fogFar - path) / (fogFar - fogNear))^max(4 x DNAM 132, 1)`,
   with `fogFar - fogNear` taken as 0.00001 when it is 0. `water = lerp(refraction, body, f)`.
7. **Reflection normal** = `(k N.xy, 1 - k + k N.z)`, with `k` = `DNAM 196`, not normalised.
8. **Reflection colour.** The cube map, read with the view ray reflected about that normal, is
   x 1.2. The screen-space reflection is read at the screen position plus `N.xy x 0.05`, as
   `lerp(plain, blurred, 0.3)`, and mixed in by `saturate(fade x 1.3 x its alpha)`. Then
   `reflection = lerp(DNAM 48 colour, that, DNAM 20)`.
9. **Distance fade** = `saturate((distance - 8192) / (falloff - 8192))`, with the falloff
   `DNAM 96` clamped to 1...8191. It is 1 up to the falloff distance and 0 at 8192 units.
10. **Fresnel** `F = F0 + (1 - F0)(1 - saturate(N . V))^5`, with `F0` = `DNAM 24`.
11. **Weight** = `1 - fade + fade x F x dR`. So water past 8192 units only reflects.
12. `colour = lerp(water, reflection, weight)`, plus the sun terms below times `dS`.
13. The vertex fog, then x 1/1.2, then a clamp at 1.

The sun terms are the highlight `saturate(reflect(V, N) . sun)^DNAM 16 x DNAM 204` and the
sparkle `saturate(N . (-0.099, -0.099, 0.99))^DNAM 224 x DNAM 200`, both times the sun colour.
The sparkle's direction is fixed near straight up, so it does not follow the sun or the view.
The sun colour is the weather's sunlight colour (`NAM0` 4) times `clamp(5 x visibility, 0, 5)`,
and 0 when the sun visibility is 0.01 or less, so there is no sparkle at night. The power is
`DNAM 16` as it is.

Example: a river 50 units deep at the pixel, fog far 2000: `sPath = 0.025`, so the body is
almost the shallow colour, and the water fog `f` is near 0, so the refracted ground shows.
At 3000 units from the camera with the falloff at 2000, the fade is 0.84, and the reflection
weight is `0.16 + 0.84 F dR`.

Water without the depth flag uses another variant: the weight
`s = saturate(opacity + (1 - opacity)(1 - fade))` takes the place of the depth weights, the
body is `lerp(shallow, deep, F) x saturate(N . L)`, and the normal is flattened by
`lerp(1, s, DNAM 216)`. The `ANAM` opacity is used only here.

### Blend with last frame

After the water draws, its colour blends with last frame's. Last frame's place comes from the water
surface's own [motion](temporal-aa.md#motion-vectors). The history weighs
`(0.95 - 0.85 x mask) x clamp(250 x (z - near) / (far - near), 0.1, 0.95) x c`:

- `mask` is the cosine of the angle between the view and the water's normal: 1 looking straight
  down, 0 at a flat angle. A pixel with a mask below 0.0001 does not blend.
- `c = max(0, 1 - 0.025 x units the camera moved since last frame)`.
- The history counts only where its alpha is 1 and last frame's place is on the screen.
- While a menu pauses the game, the weight is likely a fixed 0.95.

### Rain and wading

The game holds a rain ripple shader and a rain height map shader but never runs them. The
displacement runs only for wading and splashes: in steps of 0.025 s, while something wades, and for
10 s after the last mark. Each step, `v' = v + 0.2 x Laplacian(h)` and `h' = h + 1.7 v'`, both
times 0.99. These constants are fixed; they do not come from `WATR`.

The displacement covers a square map of 1024 units with the player in its middle, so nothing further
than 512 units along x or y leaves a mark. A wading step marks the way from its old place to its new
one. A splash counts as one small step of a fixed size, 0.01 of the map: its mark runs from the
splash point to a point 5.12 units further on x and on y. The size of the splash does not change it,
and neither does the height of the point.

The only rain rings of the water renderer are `Meshes\Water\DefaultWaterRipples.nif`: three
additive 4096-unit quads with `waterrainripples.dds`, 5 units above the water. They are placed
only on water activators whose `ACTI FNAM` has bit `0x4`, and no vanilla activator has it.
Their strength follows the rain transition `t` of a rain-type precipitation:
`clamp((t - (a + 0.2)) / (1 - (a + 0.2)), 0, 1)`, where `a` is a start point of the weather's
precipitation fade, as a fraction.
