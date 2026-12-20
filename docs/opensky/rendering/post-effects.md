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
view-projection matrix, which leaves out the sub-pixel jitter of upscaled frames. A frame with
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

- The surface normal comes from the depth of the four neighbours. Each axis takes the shorter
  of its two steps, so an edge does not bend the normal. A compute pass writes it once a frame
  for this trace and the indirect light trace.
- It runs in three compute passes after the scene copy: a trace, then a blur along each screen
  axis. The composite reads the blurred result.
- 5 taps sit on a spiral around the pixel, out to the game's radius of 250 world units, at
  the game's angles `(i + 0.5) × 2.512` radians. A per-pixel noise angle turns them, and the
  turn moves by the golden ratio each frame, so the blend over time averages several turns.
  The game also takes 5 taps and turns them each frame.
- Each tap adds the game's term `max(R² - |v|², 0)³ × max((v . N - b) / (|v|² + 0.01), 0)`,
  where `v` is the vector to the tap in world units and `N` the normal. The bias `b` is
  `2.5 + 2 × (x² + y²) + 10 × max(d / 7000 - 0.3, 0)`, with `x` and `y` the pixel's place in
  clip space and `d` its camera distance. So the bias grows toward the screen edge and far
  away.
- The game's contrast curve: `A = max(1 - sum × 15 / R⁶, 0)`, then `ao = A^0.22`, from the
  game's contrast value 0.11 (`A^(2 × 0.11)`). The sky is not changed.
- Blend over time: the trace keeps each pixel's occlusion and camera distance. Next frame it
  finds the same world point in that history through last frame's view, and
  `ao = ao + w × (history - ao)`. The weight is the game's two ramps multiplied:
  `max(1 - 200 × |Δd| / 7000, 0)` for the distance change, and
  `clamp(1 - 0.3 × |Δao|, 0, 1)` for the occlusion change. So a steady pixel keeps its
  history, and a change fades it out. After a resize or a frame without occlusion, the new
  value stands alone.
- Blur: the game's 7 taps at 0, ±2, ±4, and ±6 texels, with weights 0.153, 0.445, 0.423, and
  0.393, first along x, then along y. A tap whose camera distance differs from the pixel's by
  5 percent or more counts for nothing, so the blur does not cross an edge.
- It multiplies the whole lit colour by `ao`: the sun, point lights such as torches, the
  ambient light, and glow alike. The game does the same: its scene colour holds all the
  light in one target, and the occlusion step multiplies that colour (clean-room read of the
  game's shaders in `Skyrim - Shaders.bsa`, 2026-11-06, behaviour only). The game keeps
  the snow mask in its own target. A switch, on by default, turns occlusion off where the mask
  is above zero; whether the occlusion shader then also raises `ao` by a bias on snow is not
  confirmed. OpenSky leaves a pixel with snow unchanged
  ([snow ground](../world/terrain.md#snow-ground)).
- It darkens the colour under the fog, as the game's fog variant does. The fog part of the
  pixel, `fog colour × fog amount`, stays as it is, and only the rest is multiplied by `ao`.
- The effect fades out between 2,048 and 4,096 units from the camera. Far away, depth
  precision makes the normals noisy, and the noise would darken the whole distant view.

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

OpenSky fills the game's grid for the quality
([sizes](../../skyrim/rendering/image-space-chain.md#volumetric-light)) in one dispatch: a thread
per column samples each slice and writes the running sum. The sample moves through 8 steps of the
slice, one per frame. A full-size pass reads the grid at the pixel's share of the slices, the sky
the whole column, and blends it with last frame's at the same world point, 0.75 to last frame. The
occlusion's depth-aware blur follows, across and then down. With shadows off, every slice counts as
lit.

The noise scales from `VOLI` fields to world units are OpenSky's reading of the field names. The
noise drifts along X, because no wind direction is known.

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
