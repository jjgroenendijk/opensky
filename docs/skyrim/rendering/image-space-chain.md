---
type: Game Behaviour
title: The game's image-space chain
description: The full-screen steps the game runs after the main scene, in order, with the
  size of each target and the number of passes - volumetric light, ambient occlusion, bloom,
  eye adaptation, depth of field, and the blur effects.
tags: [rendering, image-space, performance]
---

# The game's image-space chain

The game runs a fixed list of full-screen steps after the opaque scene. Most of the costly
ones work on a small target: a quarter of the screen, or a small 3D grid. This page gives the
order, the sizes, and the pass counts. The effects themselves are on
[image space pass](image-space.md) and [screen-space post effects](post-effects.md).

`W x H` is the screen size, and a quarter is `W/4 x H/4`. The HDR colour target is 11/11/10
float by default.

## Order

```mermaid
flowchart TD
    A[Opaque scene] --> B[Volumetric light grid: 3D texture]
    A --> C[Ambient occlusion, inside the lighting composite]
    C --> W[Water, blended surfaces, first-person arms]
    W --> D
    B --> D[Volumetric light apply, full size, blended with last frame]
    D --> E[Volumetric light blur: across, then down, full size]
    E --> F[Lens flare and volumetric light composite onto the HDR scene]
    F --> G[Before the tone map: world map, refraction, FXAA]
    G --> H[HDR: quarter-size downsample, eye adaptation chain, bloom]
    H --> I[Tone map and grade, one full-size pass]
    I --> J[Temporal AA, full size]
    J --> K[Depth of field, radial blur, full-screen blur, double vision]
    K --> L[Dynamic resolution upscale, when the frame is scaled]
```

Only active steps run. FXAA is off by default. With temporal AA on, the tone map writes a
full-size 8-bit target. The steps after it in `K` work on that 8-bit image. A console toggle
moves them back before the tone map.

## Volumetric light

The game does not march each pixel. It fills a camera-aligned 3D grid, one 16-bit float
channel, with a second grid of the same size for ping-pong.

| `iVolumetricLightingQuality` | Grid: across x down x depth slices |
| --- | --- |
| 0 | 160 x 96 x 50 |
| 1, the default | 224 x 128 x 70 |
| 2 | 320 x 192 x 90 |

1. **Fill.** One compute dispatch fills the whole grid. It reads up to 2 sun shadow
   cascades and a 32 x 32 x 32 noise volume. A frame counter `n` runs 0 to 7, one step per
   fill, and shifts the place of every cell alike. A place runs 0 to 1 on each axis: the index over
   the grid size, with no half cell added. Bit 0 of `n` shifts the slice by 0.001, bit 1 the place
   down, and bit 2 the place across. The shift moves the shadow test, the noise, and the phase
   angle. A slice at place `s` lies at the raw depth `s ^ (1 / r)`, with `r` the `VOLI` sampling range
   factor.
2. **March.** Front to back, one dispatch per depth slice: each slice adds the one in front
   of it, so a cell holds its own slice and every slice before it. So 50, 70, or 90 dispatches.
3. **Apply.** One full-size pass reads the grid with linear filtering at the pixel's place
   on the screen and the slice place `min(raw depth, 0.9999) ^ r`. The power comes from a table of
   4,096 entries, so it is about the exact power of `depth - 1 / 8192`, and at most the last entry.
   The filter puts a cell's centre half a cell after the place the cell was filled at.
   There is no separate upsample. It blends with last frame's unblurred result through the
   motion vectors, with a history weight of up to 0.75
   ([the rule](post-effects.md#volumetric-light)), or 0 when temporal accumulation is off and
   on the first run after the game starts.
4. **Blur.** Two compute passes at full size, across and then down, with 5 taps at 0, ±6, and ±12
   pixels and the weights 0.222338, 0.210431, and 0.1784. Each pass takes 4 times the centre's raw
   depth minus the depths of its other 4 taps. Above 0.002, in size, the pixel keeps the value the
   pass read. A flat slope cancels out, so only a bend or an edge in depth stops the blur.
5. **Composite.** The blurred light, times its colour, is added to the HDR scene in one full-size pass,
   before the eye adaptation measure. It lies over water, particles, and the first-person arms.

The noise of the apply step is the standard 8×8 ordered dither pattern, with the values 0 to 63: 0 at
the screen's top-left pixel, 32 to its right, and 48 below it. Each value counts over 255, at most
about 0.247. So the noise takes between 0.0078 and 0.0001 from the light, and never adds to it.

INI settings change: the switch (on by default), the quality, the grid size per quality,
temporal accumulation and its factor, the switch that turns it off in interiors (on by
default), whether the weather updates it, and the fallback `VOLI` values.

## Ambient occlusion

Full size by default. The "SAO downscaled" INI option, off by default, makes the raw
occlusion and its blur half size. Pixel-shader passes, in this order:

1. A full-size linear depth pass, 32-bit float.
2. A depth mip chain, halving down to 1 x 1, at most 12 levels. Each texel keeps one texel of the
   level above, not an average. The level that is 16 pixels
   high or less also gives the focus weight of the view centre.
3. The raw occlusion. It swaps between two targets each frame and reads last frame's
   occlusion through the motion vectors, with
   [no off-screen test](ambient-occlusion.md#blend-with-last-frame).
4. A blur across, then a blur down, at the size of the occlusion.

The lighting composite then applies it.

## Eye adaptation

Each level is `ceil(previous / 4)` on each axis. Level 1 keeps the colour: the full frame to
a quarter, with a 4-tap downsample. Level 2 turns it into luminance, and each later level
takes 16 taps. At 1920 x 1080 the chain is 480 x 270, 120 x 68, 30 x 17, 8 x 5, 2 x 2.

It stops at 2 x 2 because the "multiple luminance references" option is on by default;
without it the chain goes on to 1 x 1. From the second frame on, the last downsample and the
adaptation are one pass that also reads last frame's adapted grid, which swaps between two
targets each frame.

## Bloom

1. The source is level 1 of the eye adaptation chain, the quarter-size colour, so the game
   builds that image once for both.
2. A bright pass and a blur across, at quarter size. The threshold is the `IMGS` bloom
   threshold plus an INI boost (0 by default), with the adapted luminance.
3. A blur down, at quarter size.
4. The tone map pass reads the quarter-size bloom and adds it.

The radius `n` is `clamp(trunc(IMGS bloom blur radius), 1, 7)`. The kernel has `2n + 1` taps,
one quarter-size texel apart, so it reaches `4n` screen pixels on each side at any screen
size. The weights are the normalised Gaussian rows of the
[depth of field table](post-effects.md#the-games-blur). Example: a radius of 3.6 gives
`n = 3`, 7 taps, a reach of 12 pixels, weights 0.2707, 0.2167, 0.1113, 0.03663.

## Steps after the tone map

| Step | Passes and sizes |
| --- | --- |
| Depth of field | A downsample to quarter size, 2 blurs at quarter size, a full-size composite |
| Radial blur | 1 full-size pass; the quality option picks one of three shaders |
| Full-screen blur | A downsample to quarter size, 2 Gaussian passes at quarter size, a full-size scale-up |
| Double vision | A full-size copy, two separable 5-tap blurs (4 passes), a full-size composite |

They run in this order, after the tone map and the temporal anti-aliasing, and each reads the
output of the step before it. The full-screen blur rounds its radius up to 1 to 7: a 3- to
15-tap Gaussian at quarter size, with the weights of two rows blended between whole radii
([blur effects](image-space.md#blur-effects)).
It runs only while the radius is above 0. Below a radius of 1, a full-size copy of the sharp
frame comes first, and the blurred image is blended over it. The depth of field uses its
depth-aware 5-tap blur while the "DOF bilateral blur" option is on, the default; the
`2r + 1` tap path runs only with it off.
