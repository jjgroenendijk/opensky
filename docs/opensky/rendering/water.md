---
type: Subsystem
title: Water
description: How OpenSky draws cell water planes and placed water meshes - the WATR fields it
  uses, the noise normal, the depth split that makes shallow water see-through, and the choices it
  made itself.
tags: [rendering, water, metal]
---

# Water

The game's rules are on [the Skyrim page](../../skyrim/rendering/water.md).

Water has two sources. An exterior cell with water gets one flat plane at its water height. A
placed mesh whose shape uses `BSWaterShaderProperty` draws as water too, with the water type of
its cell. Both draw in the water pass, after opaque, alpha-test, and grass geometry, and before
the [blended shapes](scene-drawing.md#blended-shapes). The pass tests depth without
writing it. It follows the game's [colour chain](../../skyrim/rendering/water.md#colour-chain): with
the scene copy, each pixel
is opaque; without it, the pass blends straight alpha by the same shares.

The record fields come from `WATR` ([exterior water records](water-records.md)). A cell with a
missing or unknown water type gets fixed fallback colors and a calm default shading. A placed
water mesh in a cell without a water plane gets the same fallback.

## Surface

OpenSky draws the [colour chain](../../skyrim/rendering/water.md#colour-chain) of the game, with
these choices of its own:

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

## Flow maps

OpenSky follows the game's flow-map rule, which is on the Skyrim page, with these choices of its
own:

- It has no shared atlas. A river cell binds its own flow map and the maps of the cells east,
  south, and south-east of it, which is where the four taps can reach. A cell without a flow
  map reads as zero there, as an empty atlas tile does.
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
the ground ([effect shapes](nif-materials.md#effect-shapes)); the copy does not hold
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

Rain draws no rings on cell water, as in the game ([rain and
wading](../../skyrim/rendering/water.md#rain-and-wading)).
The ring shape is OpenSky's reading.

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

OpenSky draws the sky gradient, the cloud layers, and the opaque and alpha-tested LOD land,
objects, and trees into the cube, in the frame's colour format, from the camera. The first
refresh draws all six faces.
