---
type: Subsystem
title: Game screen effects
description: How the game draws the image-based lens flare, screen-space reflections, and
  water flow maps, as a behaviour reference for building them in OpenSky.
tags: [rendering, reference, clean-room]
---

# Game screen effects

This page describes how the game draws three effects. It is the reference OpenSky builds
them from.

Source: a clean-room read of `SkyrimSE.exe` 1.7.104.0 and the compiled shaders in
`Skyrim - Shaders.bsa`, 2026-11-06. The page holds behaviour only: no code, no names from the
binary, and no setting names. Each fact is marked:

- [confirmed]: read directly from the program or a shader.
- [likely]: inferred from the code around it.
- [not found]: not located. OpenSky needs a measurement or a choice there.

## Image-based lens flare

Bright parts of the frame bleed into soft streaks along the screen axes.
[Post effects](post-effects.md#image-based-lens-flare) says how OpenSky draws it.

### Targets

All targets are small float colour targets [confirmed]. `W` and `H` are the frame size.

| Target | Size |
| --- | --- |
| Downsample | W/4 x H/4 |
| Threshold | W/4 x H/4 |
| Near streak chain | W/16 x H/4 |
| Far streak chain | W/32 x H/4 |
| Bloom chain | W/16 x H/16 |

The downsample, near, and far targets are pairs that swap each frame. The other one of the
pair holds the previous frame, the history [confirmed].

### Steps

1. Downsample. Read 4 taps at (+-1, +-1) source texels. Keep the brightest tap by luma
   `0.3 R + 0.59 G + 0.11 B`. With history on, average it 50/50 with the previous frame's
   downsample, read at the pixel's motion vector [confirmed].
2. Threshold, into the W/4 target. A texel is kept only when one of its channels is above
   the threshold of 1. The output is then the whole colour clamped to 0 to 1, times the
   overall strength of 0.7, and else 0. The colour is the scene colour before exposure and
   tone mapping [likely]; the step has no exposure term [confirmed].
3. Down to the near width: of 4 horizontal taps at -1.5, -0.5, 0.5, and 1.5 texels keep the
   brightest, then blend 50 % with history [confirmed].
4. The threshold step again with threshold 0 and a lateral repeat, so the strength of 0.7
   applies a second time. The lateral repeat sums the taps at -n to n texels horizontally,
   one texel apart, and does not divide by the tap count. Its default is 0, so one tap
   [confirmed].
5. Down to the far width: of 2 taps at +-0.5 texel keep the brightest, then blend 50 % with
   history [confirmed].
6. Near chain: 3 rounds of a horizontal blur of radius 7 and a vertical blur of radius 2. Each
   pass weight is multiplied by `sqrt(0.1)`. The 3 rounds are fixed [confirmed].
7. Far chain: it starts at the far width and runs 3 rounds, vertical then horizontal, with
   weight 1 [confirmed].
8. Bloom branch: a horizontal and vertical blur of radius 2, a brightest-of-4 step with
   history into W/16 x H/16, and another blur. Its weight is `sqrt(intensity)` with an
   intensity of 0 by default, so it is off [confirmed].
9. Combine: the second bloom target into the first, far into near, and near into the bloom.
10. Join: a full-screen pass adds the result's colour to the scene colour target, unscaled,
    before the chain of image-space effects that holds the tone mapping [likely]. When the
    volumetric light is on too, the same pass writes `colour x light + flare` [confirmed].

Example: a torch flame has a scene colour of (3, 1.5, 0.4). Its red channel is above 1, so the
threshold step writes (1, 1, 0.4) x 0.7. A wall at (0.8, 0.8, 0.8) writes 0. The near chain
scales the flame by 0.1 in each of its 3 rounds, so the far chain gives nearly all of the
streak.

### When it draws

- The setting is on by default, and on in the Medium, High, and Ultra presets. Low turns it
  off [confirmed].
- When off, the frame passes through untouched [confirmed].
- No weather, interior, or sun test was found [likely].
- On the first frame the history targets are cleared [confirmed].

### Blur weights

The blur taps sit at whole texels of the blur's own target, `i = -r ... r`, at most `r = 7`.
The weights are a normalised Gaussian with `sigma = r / 2`. For `r = 1` they are 0.1065, 0.787,
0.1065. For `r = 2` they are 0.0545, 0.2442, 0.4026, 0.2442, 0.0545. For `r = 7` the centre
weight is 0.1177 and the edge weight 0.0159 [confirmed]. Each weight is multiplied by the
square root of its chain's intensity, so one horizontal and vertical pair scales by the
intensity: 0.1 for the near chain and 1 for the far chain. These blurs have no bright pass.

The settings for ghosts, a halo, lens count, dispersal, and colour split exist, but no pass
reads them [confirmed].

### Seen in the reference game

On 2026-11-30 the reference game ran the High preset, with `bIBLFEnable` on:

- At the Bannered Mare fire pit at 4:45 at night, the flames showed no streak along either
  screen axis.
- Facing a low sun on the Whiterun plains at 18:18, no streak showed either.
- Turning the setting off and on again through the bridge changed the fire pit frame by no
  more than two frames with the setting unchanged did. The renderer may read the setting
  only at start-up, so this does not show that the effect is empty.

## Screen-space reflections

Shiny surfaces reflect what is on screen. The game's screen-space reflection option turns the
effect on: it is off in the Low preset and on in Medium, High, and Ultra. No interior check was
found, so interiors reflect too [confirmed].

### Mask

The lit shader writes a reflection mask per pixel into a channel of the normal target
[confirmed]:

- `mask = smoothstep(begin - 0.00001, begin + span, x) x m`. `x` is the specular mask: the
  normal map alpha, or on terrain the layer blend of it.
- `begin` is 0.1 and `span` is 0, INI defaults, so the mask is close to a step at 0.1.
- `m` is the material's specular strength when it has the specular flag, else 0.
- The normal is stored in view space as `xy / sqrt(8 - 8z) + 0.5`.

### Trace

- The ray is 0.4 of the screen long, a fixed INI default [confirmed].
- It takes 15 coarse steps, at `i / 16` of its length. A step hits when the scene is closer than
  the ray point. Then up to 16 refine steps go from the last miss towards the hit, each 1/16 of
  the way. A refine step counts only if the ray point lies less than 0.001 of depth behind the
  scene, the INI thickness [confirmed].
- The trace writes 0 when the mask is below 0.00001, the reflected ray points towards the camera
  or backwards in view space, the ray moves down the screen, its depth gets smaller, or nothing
  is hit [confirmed].
- Colour: `a x second input at the hit + first input at the hit`. The first input is the lit
  scene. `a` is 1, an INI default. The second input is another frame target, [not found].
- Weight: `(1 - screen distance x 2.5) x mask x (1 - min(2 |hit uv - 0.5|, 1)^2)`. 2.5 is
  1 / 0.4, so the weight is 0 at the end of the ray [confirmed].

### History

The result blends with the last frame's, read through the motion vectors, by
`(0.95 - 0.85 x mask) x clamp(250 x (z - near) / (far - near), 0.1, 0.95) x c` [confirmed]. The
blend is used only when the history alpha is 1 and the reprojected point is on screen; otherwise
the new value stays. A debug switch fixes the weight at 0.95.

### Joining the frame

In the fog pass, and only on a frame where the trace ran, a pixel with a mask above 0.00001 and
no wetness takes `scene += min(max(rgb x a x 0.64, 0), 0.4 x scene)` before its fog [confirmed].
0.64 is 0.8 times the INI intensity of 0.8, and 0.4 is the INI clamp scale. So a reflection adds
at most 40 percent of the pixel's own light.

### Wet ground

A pixel whose wetness channel is at least 0.00001 has a mask of at least 1 and reflects with
world up, in view space, as its normal. But every lit shader writes 0 to that channel, no shader
that writes it was found, and the weather has no wetness input. The final add also skips wet
pixels. So in the vanilla game wet ground shows no screen-space reflection [confirmed].

## Water flow maps

A flow map moves the water normal along a direction that changes over the surface.
[Water](water.md#flow-maps) says what OpenSky draws. All facts here are [confirmed] unless
marked.

### Inputs

- A cell's water plane spans 4096 units. Its U runs from 0 in the west to 1 in the east. Its
  V runs from 0 in the north to 1 in the south.
- The game copies the 64 x 64 flow maps of all loaded cells into one square atlas, one tile
  per cell, with north at the top. A tap past a cell's edge so reads the next cell's map. A
  cell without a flow map leaves its tile at zero.
- The flow scale `s` is the number of loaded grid cells along one side (5 by default). It
  only turns the cell UV into an atlas UV.
- Time `t` is the game hour of the day x 3600 x 0.001. It follows game time, so it grows by
  0.02 per real second at the default time scale of 20, and stops when game time stops. At
  midnight it jumps from 86.4 back to 0, so the pattern jumps once per game day.

### The four taps

- The taps sit half a flow-map texel apart: at the pixel, one step east, one step south, and
  both.
- Each tap reads a direction `d = 2 x (red, green) - 1`, which is not normalised, and a time
  scale `A` from its alpha.
- The noise position is world-continuous: `p = (world x / 4096, -world y / 4096) x 64 x k`.
- The noise UV is the complex product of `d` and `p`, minus `t x A x c` on the first axis,
  plus `o` on both axes. Only the red and green of the flow noise texture are read.

| Tap | `c` | `o` |
| --- | --- | --- |
| At the pixel | 8.0 | 0 |
| East | 8.48 | 0.62 |
| South | 10.64 | 0.27 |
| Both | 9.92 | 0 |

- The pattern moves toward `(d.x east, d.y north)`. With `|d| = 1`, `A = 1`, and the first
  tap, it moves `0.16 x 64 / k` units per real second: 10.24 at `k = 1`, and 102.4 at
  `k = 0.1`.
- The taps blend with tent weights `wx = 1 - |2 frac(64 u) - 1|`, and the same for `wy`, with
  `u` the cell UV.

### The two variants

The water record's flow flag (`FNAM` bit 3) turns the flow map on. Its blend normals flag
(bit 4) picks the variant.

| | Flow only | Flow and blend normals |
| --- | --- | --- |
| `k` | `sqrt(1.01 - blue)` per tap | `sqrt(1.01 - flow-map scale)` of the record |
| Blue | The noise scale | The mix weight `W`, blended with the tent weights |
| Wind layers read | Layer 1 only | All three |

Example: the vanilla river types have a flow-map scale of 1. With blend normals, `k` is 0.1,
so the noise repeats every 640 units. Without it, a texel with blue 0.5 has `k = 0.71`, so the
noise repeats every 90 units there.

### The normal

- Flow normal: `xy = (sum - 0.5) / sqrt((wx^2 + (1 - wx)^2) x (wy^2 + (1 - wy)^2)) x
  max(D, 0.4)`, and `z = sqrt(1 - x^2 - y^2)`. The division keeps the contrast steady
  between taps.
- `Bd = saturate((distance - 8192) / (far - 8192))`, with the distance to the camera and
  `far` the record's noise falloff clamped to 1 to 8191. So `Bd` is 1 out to the falloff and
  falls in a line to 0 at 8192 units.
- `D = 1 + depth normals x (F - 1)`, with `F = saturate((1 - Bd) x (1 - c) + c)` and
  `c = opacity / 100`. Depth normals and opacity are record values.
- The raw normal is the layer 1 noise sample at its wind UV, `2 x colour - 1`, without its
  amplitude.
- Flow only: `N = normalize(lerp(raw, flow, Bd))`.
- With blend normals: the wind normal is the usual three layers with their amplitudes,
  normalised, scaled by `D`, plus up, normalised. Then
  `mix = normalize(wind + W x (flow - wind))` and `N = normalize(lerp(raw, mix, Bd))`.
- So near the camera the flow normal rules, and past 8192 units only the raw first layer is
  left. No other strength term exists.

```mermaid
flowchart TD
    A[Four flow-map taps] --> B[Noise sample per tap,<br/>turned and scrolled]
    B --> C[Tent-weighted sum,<br/>contrast kept, x max D 0.4]
    C --> D{Blend normals flag?}
    D -- no --> F[Flow normal]
    D -- yes --> E[Mix with the three wind layers<br/>by the blended blue]
    E --> F2[Mixed normal]
    F --> G[Lerp from the raw layer 1 normal<br/>by the distance term Bd]
    F2 --> G
    G --> H[Surface normal]
```

### Files

- A cell's flow map is `textures\water\<plugin>\flow.<x>.<y>.dds`, where the plugin is the
  one that first defines the cell.
- It is loaded only when the cell's water type has the flow flag. Without the file the water
  draws without flow [likely].
- The four vanilla flow water types name the same flow noise texture and a flow-map scale
  of 1. Two of them have the flow flag only, and two also have blend normals.

### Seen in the reference game

On 2026-11-30, at the river in Riverwood (cell 4, -12), seen from the west bank and looking
north-east, frames of the water were compared after the still riverbed was taken out:

- At a time scale of 0 the surface stood still between frames, so the flow follows game time.
- At time scales of 2 and 4, the surface moved to the right of the screen and slightly up.
  Scaled to the default time scale of 20, the speed was 76 to 86 pixels per second
  in a 1280 by 720 frame.
- At time scales of 20 and 100, two frames 0.3 seconds apart no longer matched.
