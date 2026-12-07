---
type: Subsystem
title: MetalFX upscaling
description: How the renderer draws the 3D scene at a lower size and lets the MetalFX
  temporal scaler rebuild the full frame, the conventions it depends on, and how to check it.
tags: [rendering, metal4, metalfx, performance]
---

# MetalFX upscaling

Upscaling draws the 3D scene at a smaller size, the input size, and lets MetalFX rebuild the
frame at the display size, the output size. Two MetalFX scalers can do it:

- The temporal scaler uses earlier frames. Each frame moves the camera by a sub-pixel
  offset, the jitter, so over a few frames the scaler sees more detail than one small frame
  holds. It also smooths edges, as temporal anti-aliasing does.
- The spatial scaler uses the current frame alone. It needs no jitter, motion, or history,
  and costs less, but it keeps the jagged edges of the input.

Reference: Apple, "MetalFX" framework documentation (`MTLFXTemporalScalerDescriptor`,
`MTL4FXTemporalScaler`), and the WWDC 2022 session "Boost performance with MetalFX Upscaling".

## The render scale

The render scale is the input size as a share of the output size: off, 50, 59, 67, 75, 85,
or 100 percent. Off draws at full size and creates no scaler. 100 percent keeps the size but
still runs the scaler, which then works as temporal anti-aliasing. The game's `[Display] bUseTAA`
option picks that setup when the render scale is off: 100 percent with the temporal scaler. A
render scale the player chose wins over it. MetalFX on Apple silicon
upscales at most two times on each axis, so 50 percent is the lowest choice.

The player settings `rendering.renderScale` and `rendering.upscaler` store the choices, so the next
launch starts with them. Upscaling is off by default, because on the M1 it measured slower than
native rendering (see When it pays). The launcher's Graphics page writes the same settings before
the game starts.

## When it pays

Upscaling saves only the work that grows with the pixel count: the scene's fragment shading
and the image-space grade. Shadow maps, vertex work, and culling cost the same at any size.
The scaler itself costs time at the output size. On a small GPU with a light scene, the
scaler can cost more than the smaller scene saves. On the M1 at 2560 x 1600, the benchmark
view took 7.84 ms of GPU time native, 11.93 ms with the temporal scaler at 67 percent, and
8.71 ms with the spatial scaler at 67 percent. Measure with the benchmark before turning it
on.

## One frame

The steps of a temporal frame. A spatial frame skips the jitter and the motion passes.

1. Before the scene pass, the renderer picks this frame's jitter from a Halton sequence in
   bases 2 and 3, eight frames per cycle, and shifts the projection by it. Frustum culling
   uses the unshifted projection.
2. The scene and its image-space grade draw into the input-size color and depth targets.
3. A motion pass writes a motion vector per pixel: where the pixel was in the last frame. A
   full-screen pass gets it from depth and the camera alone. A second pass redraws each
   moving object with this frame's and last frame's matrices (and bone poses for skinned
   meshes), because camera motion alone would leave a moving object smeared. A third pass
   redraws the trees and grass the wind moves, with this frame's and last frame's wind.
4. While the animation clock runs, a mask pass writes the reactive mask: a value from 0 to 1
   per pixel that tells MetalFX to trust this frame over its history. Water and blended
   surfaces get 1, and each particle draws again with its cover (see Reactive mask).
5. The scaler reads color, depth, motion, and the mask, and writes the output-size color.
6. The thin-feature hold blends still pixels with last frame's result (see The hold).
7. A composite pass copies that into the frame target. The SWF menus and the UI then draw on
   top at full size, so text stays sharp.

## Conventions

MetalFX takes jitter and motion in its own units, and Apple's documentation does not pin
the signs down. OpenSky checked each sign choice against native frames of the same pose,
in `RendererUpscaleTests`. The other choices lost 2 to 8 dB of peak signal-to-noise ratio
(PSNR).

| Input | OpenSky passes |
| --- | --- |
| Jitter | The offset in input pixels, x right and y down, as the projection was moved |
| Motion | Last frame's texture position minus this frame's, in texture units |
| Motion scale | The input size, so MetalFX reads the motion in pixels |
| Depth | Not reversed: near is 0, far is 1 |

The scene's depth is drawn with the jittered projection. So every pass that rebuilds a position
from that depth, such as ambient occlusion, indirect light, and the image-space composite, uses
the jittered projection too, and last frame's jittered one for its history. With the plain
projection, the rebuilt positions and history lookups move with the jitter each frame.

## Reactive mask

Some pixels change without a motion vector: a particle moves across a still background, and
water, waterfalls, and foam animate their textures in place. MetalFX would blend their old look
into the frame, as a trail or a smear. The reactive mask, an `r8Unorm` texture at the input
size, marks them:

- Water, and the shapes of the blended list, set a stencil bit in the scene pass. A full-screen
  draw that passes only where the bit is set writes 1. The game's TAA does the same: inside its
  water mask it shows the current colour with no blend ([anti-aliasing in the game](temporal-aa.md#the-blend)).
- Each particle and ribbon of the scene pass draws again with the scene depth, writing its
  alpha. An additive particle writes its brightness times its alpha, because the dark part of
  its card adds nothing to the frame. The mask keeps the largest value per pixel.

In a pause the animation clock stands still, so these surfaces do not change. The mask then stays
empty, and the hold treats them like any other still pixel.

## The hold

MetalFX lets part of the jitter through on a still image: a thin or high-contrast detail moves
on and off a pixel, and the pixel changes from frame to frame. The hold runs the game's TAA weight
on the scaler's output, in a compute pass at the output size:

- A pixel is thin when fewer than 4 of its 8 neighbours have a luma within 0.2 of its own. The
  count is `0.95 × last + 0.25 × thin`, kept within 0 ... 1, as in the game. The luma is the
  game's `(R + 2G + B) / 4` on gamma values.
- The history is first clamped into the range of the 3×3 output pixels. The game skips the
  clamp above a count of 0.9025. Here that kept a moving pole's colour on the ground it left.
- `change` rises from 0 to 1 as the largest step of one gamma channel between the clamped
  history and the output grows from 0.02 to 0.08. The jitter moves a pixel by about 0.03, and a
  larger step is a real change, such as a moving shadow. The game has no such term.
- The weight is `lerp(0.8, 0.99, count) × still × (1 − change)`, and the result is
  `output + weight × (history − output)`.
- `still` falls from 1 to 0 as the pixel's motion grows to 0.125 output pixels. It is 0 on the
  reactive mask's surfaces while the clock runs, and falls with the mask's value for a particle.
  The game lets `still` fall over 1.28 pixels, because its TAA is the only blend. Here MetalFX
  has already blended a moving pixel with its history, and a second blend left a trail behind
  a moving crate and a swaying tree.

The history is the hold's result of last frame, read where the pixel was. Its alpha keeps the
count times `still`, as the game stores the count times its speed factor. Measured in Whiterun,
paused, at 1580 x 848: 0.17 to 0.23% of the pixels changed by more than 8/255 between frames
without the hold, and 0.045 to 0.072% with it, at 100% and at 85%.

On the benchmark tour at 1920 x 1080 with the scaler at 100%, the hold added 1.7 ms on average to
the `upscale` pass and the reactive mask took 0.26 ms. The hold reads five textures and writes one
per output pixel, about 30 bytes, so its cost follows the output size and the memory speed. A
threadgroup tile that converts each pixel's luma once in place of nine times measured no faster.

## Building the scaler

MetalFX builds the temporal scaler and the frame interpolator through the Neural Engine
compiler, a system service. The first build of a size takes seconds, and the service can stop
answering for hours ([environment](../tools/environment.md)). So the renderer never builds a
scaler inside a frame:

1. A frame that needs a scaler it does not have starts a `@concurrent` build task and draws the
   scene at full size.
2. Later frames keep drawing at full size. Frame interpolation reports that it waits for the
   scaler.
3. The task stores the scaler when MetalFX returns. The next frame takes it, makes the input
   and output textures, and starts upscaling with a fresh history.

A change of render scale, scaler, frame interpolation, or window size starts a new build, and
the frame draws at full size until it lands. A stuck service leaves the game at full size.

## History resets

The scaler and the hold forget their history when a loading screen opens or closes, the output
size changes, the render scale, scaler, or frame interpolation changes, or the camera cuts. A cut
is a move of more than 1024 units or a turn of more than 60 degrees in one frame. Without a reset,
the first frames after a cut would show a ghost of the old view.

Cells, LOD, and grass that stream in do not reset it. They change the scene every few frames, and
each reset showed one raw, jittered frame, which looked like flickering grain. MetalFX rejects a
new surface per pixel from its depth and motion. The game's own TAA also resets only at a loading
screen ([anti-aliasing in the game](temporal-aa.md#resets)).

## Limits

- A moving shadow on still ground has no motion and is in no mask. The scaler keeps the old
  shadow within its own clamp for a few frames; the hold lets go once the step passes 0.08.
- A GPU without the chosen MetalFX scaler draws at full size. So does a size MetalFX refuses.
- The spatial scaler rejects an sRGB input with a non-sRGB output, so its output uses the
  scene's color format. The temporal scaler writes 16-bit float.

## Checking it

`make benchmark ARGS='--set rendering.renderScale=67%'` measures the GPU time against a native run,
and `--set rendering.upscaler=spatial` picks the other scaler ([benchmark](../tools/benchmark.md)).
