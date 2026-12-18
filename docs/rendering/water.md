---
type: Subsystem
title: Water
description: How OpenSky draws cell water planes and placed water meshes - the WATR fields it
  uses, the noise normal, the depth split that makes shallow water see-through, and where it
  differs from the game.
tags: [rendering, water, metal]
---

# Water

Water has two sources. An exterior cell with water gets one flat plane at its water height. A
placed mesh whose shape uses `BSWaterShaderProperty` draws as water too, with the water type of
its cell. Both draw in the water pass, after opaque, alpha-test, and grass geometry, and before
the [blended shapes](scene-drawing.md#blended-shapes). The pass tests depth without
writing it. It follows the game's [colour chain](#colour-chain): with the scene copy, each pixel
is opaque; without it, the pass blends straight alpha by the same shares.

The record fields come from `WATR` ([exterior water records](../formats/water.md)). A cell with a
missing or unknown water type gets fixed fallback colors and a calm default shading. A placed
water mesh in a cell without a water plane gets the same fallback.

## Surface

OpenSky draws the [colour chain](#colour-chain) of the game, with these choices of its own:

- Every vanilla water names `textures\water\defaultwater.dds`, a 2048 by 2048 BC1
  tangent-space normal map, for all three layers. Until the maps load, each layer adds three
  sine waves with the same wind, tile size, and amplitude instead.
- `NAM0` linear velocity moves the whole pattern, so a river flows.
- Splash and wading rings tilt the normal further; see
  [Displacement and rain](#displacement-and-rain).
- Exterior water without a worldspace cube map reflects a cube map rendered at run time; see
  [The run-time cube map](#the-run-time-cube-map).
- The sun colour scales by the sun's share above the horizon, which stands in for the game's
  sun visibility. Interior water has no sun term.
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

OpenSky follows that rule, with these choices of its own:

- It has no shared atlas. A river cell binds its own flow map and the maps of the cells east,
  south, and south-east of it, which is where the four taps can reach. A cell without a flow
  map reads as zero there, as an empty atlas tile does.
- It takes the first plugin in the load order whose folder has the file. The game takes the
  plugin that first defines the cell.
- Until the noise maps load, the raw first layer is a flat normal.

`openskycli game state frame` lists the flow maps of the scene under `waterFlow`, and how many
loaded.

## Depth

To know how deep the water is under a pixel, the water reads the scene depth. A Metal render
encoder cannot sample its own depth attachment, so the pass splits:

1. The scene pass starts on a stored depth target, as a split
   [image-space grade](image-space.md) does.
2. Before the water, the encoder ends and the depth is copied to a texture the shader can read.
3. A second encoder loads the color and depth and draws the water, and every later layer.

The shader turns the stored depth back into view depth with two projection terms: view depth =
`m32 / (depth + m22)`. That is the inverse of the right-handed perspective projection that maps z
to 0...1. The difference to the water's own view depth, divided by how much the ray faces
forward, is the water along the ray. Times the vertical part of the ray, it is the water column.

The path along the ray and the depth straight down feed the depth weights and the water fog of
the colour chain. The split costs one depth copy and one encoder per frame with
water or a soft effect in view. Soft effects read the same copy, so they fade where they meet
the ground ([effect shapes](../formats/nif-materials.md#effect-shapes)); the copy does not hold
the water itself. It can be turned off in Environment > Water; the water then uses a fixed path
of 0.7 times the fog far distance.

## Refraction

When the water reads the scene depth, the split also copies the colour drawn so far. The
water then draws the ground below it itself, by the game's rule: the world position moves by
the normal's x and y times the refraction depth weight and the `DNAM` refraction magnitude.
A moved point that lands on something in front of the water, such as a leg standing in it,
takes the straight sample.

## Displacement and rain

A splash starts a ring where it hits the surface: strength 1 for a heavy splash, 0.6 for a
lighter one. An actor or body less than 150 units below the surface starts a strength 0.4
ring each time it has moved 48 units. The newest 8 rings live 3 seconds.

Each ring is a crest that runs out at the `DNAM` displacement velocity, as wide as the
starting size. Its slope is the force times the strength. It fades with the dampener raised
to 30 times its age, as a per-frame factor at 30 frames per second, and over its life. It
falls off with distance by the falloff. Velocity, width, and force have floors of 8, 4, and
0.2, so a record with zeros still shows a ring.

Rain draws no rings on cell water, as in the game ([rain and wading](#rain-and-wading)).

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
20. The reference game shows 27, 37, 21 at the far shore.

The lighting does not change under water: the sun scale, the ambient light, and the volumetric
light have no under-water rule. The game keeps the same water type under the surface: it does
not switch to a `GNAM` related water ([water records](../formats/water.md)).

## Screen-space reflections

With the game's `[Display] bScreenSpaceReflectionEnabled` on, the depth split also copies the
colour drawn so far, and the water reflects it:

- The reflected view ray starts at the water pixel and takes up to 24 steps. The first step is
  24 units long, and each step is a quarter longer than the one before.
- Each step is projected to the screen. The first point behind a stored surface is a hit, if it
  lies less than two step lengths behind it. Sky pixels never hit.
- The hit colour replaces the reflection colour by a weight, as in the game:
  `(1 - c²) * (1 - L)`, where `c` is twice the hit's distance from the screen centre (at most
  1) and `L` is the screen distance from the water pixel to the hit. So the weight is 0 half a
  screen from the centre. A ray that leaves the screen or finds no hit keeps the colour.
- The game's water traces no rays of its own; see below. The march above and the scale of 1
  per screen are OpenSky's.

The water and the blended layers after it are not in the copy, so they do not reflect. With the
water depth switch off, nothing is copied and the reflection stays a colour.

## Cube map reflection

With "Water reflects cube maps" on (the Graphics page), water reflects a cube map:

- Interior water uses the cell's `XWEM`, else `sDefaultCubeMap`.
- Exterior water and distant water use the worldspace's `XWEM`. Without one, or when its file
  is missing, they use the run-time cube map below.
- A missing interior file gives no cube map.

The shader reads the map with the view ray reflected about the reflection normal, times 1.2,
as the game does; the reflectivity mixes it with the reflection colour. A screen-space hit
still wins where it lands. `openskycli game state frame` lists the maps under
`waterFlow.cubeMaps`.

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

OpenSky draws the sky gradient, the cloud layers, and the opaque and alpha-tested LOD land,
objects, and trees into the cube, in the frame's colour format, from the camera. The first
refresh draws all six faces.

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

### Rain and wading

The game holds a rain ripple shader and a rain height map shader but never runs them. The
displacement only runs for wading: in steps of 0.025 s, while something wades, and for 10 s
after. Each step, `v' = v + 0.2 x Laplacian(h)` and `h' = h + 1.7 v'`, both times 0.99. These
constants are fixed; they do not come from `WATR`.

The only rain rings of the water renderer are `Meshes\Water\DefaultWaterRipples.nif`: three
additive 4096-unit quads with `waterrainripples.dds`, 5 units above the water. They are placed
only on water activators whose `ACTI FNAM` has bit `0x4`, and no vanilla activator has it.
Their strength follows the rain transition `t` of a rain-type precipitation:
`clamp((t - (a + 0.2)) / (1 - (a + 0.2)), 0, 1)`, where `a` is a start point of the weather's
precipitation fade, as a fraction.

## Where OpenSky differs

- There is no reflection of what lies off screen. Without the game's screen-space reflection
  option, the reflection is a colour.
- In the game, other surfaces reflect too: a lit surface's specular mask (its normal map's
  alpha) weights a screen-space reflection that is added over it. OpenSky reflects only on
  water.
- The game simulates displacement on a height grid. OpenSky draws closed-form rings with the
  `DNAM` displacement fields, so rings do not bounce off the shore or add up.
- OpenSky places the rain ripple mesh on such activators unturned and unscaled, and dims it by
  the rain strength only from the current weather, not from a rain that fades out.
- The ring shape is OpenSky's reading.
- The run-time cube map holds no sun card or moons. It is centred on the camera, not the
  player's head, and it uses the frame's colour format.
- Under water, OpenSky does not draw the surface from below or split the frame at the water
  line. Its depth of field also blurs before the tone map, where the game blurs after it.
