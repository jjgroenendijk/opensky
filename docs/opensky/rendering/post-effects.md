---
type: Subsystem
title: Screen-space post effects
description: How the image-space composite draws the game's screen-space effects from the scene
  colour and depth, which launcher option turns each one on, and the values OpenSky chose.
tags: [rendering, image-space, metal]
---

# Screen-space post effects

The game's rules are on [the Skyrim page](../../skyrim/rendering/post-effects.md).

The [image space pass](image-space.md) also draws the game's screen-space effects.
Each one is a game option on the launcher's graphics page
([graphics options](graphics-options.md)). They all read pixels around the one they
change, and most read the scene depth. So when any of them is on, the composite uses its split
path: the scene pass ends, the colour and the depth are copied, and one fullscreen triangle
reads both copies. The grade (tone mapping, tint, fade) runs after the effects, in the same
shader.

The shader rebuilds a pixel's world position from its depth with the inverse of the frame's
view-projection matrix. On an upscaled frame the matrix holds the sub-pixel jitter. A frame with
no perspective projection, or in a render debug view, draws no effect.

## FXAA

- The brightness of a pixel is the square root of its linear luminance.
- Where the pixel and its 4 diagonal neighbours differ by less than 0.0312, or less than 1/8
  of the brightest, the pixel stays as it is.
- Otherwise the neighbours give the edge direction. Two taps at 1/6 of the step average to a
  near result, and two more at 1/2 widen it. The wide result wins unless its brightness
  leaves the neighbours' range.

With an upscaler on, FXAA runs on the smaller scene image, before the upscaler.

## Ambient occlusion

OpenSky follows [the game's steps](../../skyrim/rendering/ambient-occlusion.md#the-games-occlusion-steps)
at full size, in compute passes between the opaque surfaces and the water. The result then darkens
the scene in tile memory.

- The normal comes from the depth of the four neighbours. Each axis takes the shorter of its two
  steps, so an edge does not bend the normal.
- The colour under the fog is darkened, and the fog part of the pixel stays as it is. A pixel with
  snow is left unchanged ([snow ground](../world/terrain.md#snow-ground)).
- The history restarts after a resize or a frame without occlusion.
- The per-frame turn comes from a hash of the frame counter.

## Indirect light

"Screen-space indirect light" on the launcher, off by default as in the game. OpenSky follows the
game's rule at full size.

- The blur weights are a Gaussian of deviation 7 / 3; the game's table is not known.
- The per-frame turn comes from a hash of the frame counter.
- Pyramid level `L` holds the depth of the top-left pixel of each `2^L` square, a point sample, and
  a tap rebuilds its position, normal, and colour from that pixel.

A tap past the radius, or one whose `|v . N| × |v|` cannot pass the bias, has weight 0, so the
trace skips its normal and its colour. `state frame` shows the switch under
`postEffects.indirectLight`.

## Volumetric light

OpenSky follows [the game's steps](../../skyrim/rendering/image-space-chain.md#volumetric-light).

- One dispatch fills the grid: a thread per column walks the slices and writes the running sum. With
  shadows off, every slice counts as lit.
- The density noise is value noise from a hash, with the game's period of 32 cells. The content of
  the game's noise volume is not known.
- The random shares of the noise movement come from a seeded generator, and the noise stands still
  while the world is paused.
- The history keeps 1 minus the raw depth, which stays precise far away in 16 bits.

## Depth of field

OpenSky finds the focus `f` as the camera distance at the screen centre mixed with 8 points on a
ring around it, at 5 percent of the screen from the centre; the ring is OpenSky's. OpenSky mixes
with the game's blurred copy, made by the usual 5-tap path. `state frame` shows `usesTarget`,
`focusesCentre`, and the `centreWeight` under `postEffects.depthOfField`.

## Screen-space reflections

Each opaque lit pixel stores its reflection mask in the scene alpha as `1 + mask`; snow stores
OpenSky's own value, below 0.5. A half-size compute pass traces each pixel with a mask, as [the
game's trace](../../skyrim/rendering/game-screen-effects.md#screen-space-reflections) says, and
blends with last frame. The composite then adds `min(max(rgb × 0.64, 0), 0.4 × scene)`. `state
frame` reports the switch under `postEffects` as `reflections`.

## Image-based lens flare

OpenSky runs the game's steps in compute passes on the scene copy, and the composite adds the result
after the volumetric light.

The game works on its stored colour values. OpenSky's scene colour is linear, so the first
step turns it into gamma values, and the composite adds the flare in gamma values too. Only
a colour above 1 passes the threshold. Lit surfaces are clamped to 1
([output clamp](surface-shading.md#output-clamp)), so the streaks come from effects such as
flames and from the sky. `state frame` reports the switch as `imageFlare`.
