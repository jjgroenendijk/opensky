---
type: Subsystem
title: Image space pass
description: How OpenSky draws the image space pass: tile-memory grading, the gamma-space tone
  map, blending in linear light, the HDR display option, and the values it chose itself.
tags: [rendering, image-space, weather]
---

# Image space pass

The game's rules are on [the Skyrim page](../../skyrim/rendering/image-space.md).

The image space pass is the last full-screen pass of a frame. This page covers how OpenSky draws it.

## Data flow

Most grades read only the pixel they change. Those draw one fullscreen triangle inside the scene
pass, and the shader reads the pixel from tile memory, so the frame needs no copy and keeps its
depth [memoryless](metal4-renderer.md). Blur, radial blur, double
vision, and bloom read other pixels. For them the scene pass ends, the color is copied, and a second
pass grades the copy. The
[screen-space post effects](post-effects.md) use the same split, and the composite
also runs when only they are on.

## HDR tone mapping

OpenSky's pass first raises the linear scene colour to `1/2.2`, runs the game's tone map,
saturation, brightness, contrast, tint, and fade, and makes the result linear again. OpenSky
measures the eye adaptation by adding every 16th pixel in each direction to two GPU counters per
frame slot.

The launcher's graphics page holds the tone mapping switch. It turns the curve off; the grade and
the measurement still run.

## Blending

OpenSky's target holds linear colour, and a hardware blend there would mix linear light. For a dim
card with low alpha that gives a much brighter pixel. So each blended mesh pipeline turns hardware
blending off. Its fragment function reads the colour behind it from tile memory and writes:

```text
result = linear( mix( gamma(behind), gamma(source), alpha ) )
gamma(c) = c^(1/2.2)    linear(c) = c^2.2
```

Example: a grey card of stored value 0.6 at alpha 0.05 over black. Mixed in gamma space the
pixel is 0.03, about 8 out of 255. Mixed in linear light and then encoded, it is about 0.13,
about 33 out of 255.

An additive shape or particle adds its stored value the same way:

```text
result = linear( gamma(behind) + gamma(source) * alpha )
```

Example: a flame of stored value 0.5 at alpha 0.5 over a wall of 0.4 gives 0.65. The hardware sum of
linear light would give 0.52, so a stack of thin flames would stay dim. A product needs no such step,
because the product of two linear values is the linear value of the product.

OpenSky blends particles and ribbons in gamma space too, from tile memory. Its
window draws into a half-float target, so the mix is exact. An offscreen frame in an 8-bit
target adds up to half a level of noise to each mix before the store, so a step smaller than
one level still counts on average.

## Bloom and light scales

Bloom needs colour above 1, so it runs only in a float target. The game window always has one; an
8-bit offscreen frame has no bloom.

OpenSky averages the quarter-size bloom source in linear light, then raises it to 1/2.2 before the
threshold, so the bloom holds stored colour values as in the game.

At most 16 modifiers run at once. The oldest goes first. This is OpenSky's own limit.

## Triggers

OpenSky applies no modifier and no screen fade to the main menu and loading screen scenes.

## Low health

The launcher's "Low-health pulse" switch stands for the game's `bLowHealthIModEnabled`.

## HDR display

The game draws for a plain display, so white is the brightest colour it shows. The "HDR
display" option on the Graphics page is OpenSky's own and off by default. On a display with
headroom, such as an XDR display, macOS can show colours brighter than white (EDR, extended
dynamic range). The headroom is how many times brighter than white the screen can show now.

With the option on:

- The window's layer switches to extended linear sRGB, so a value above 1 reaches the screen.
- The tone map pass runs as before and then lifts each pixel by
  `1 + (headroom - 1) * over / (1 + over)`, where `over` is how far the pixel's luminance was
  above 1 before the curve. A pixel at or below white keeps its colour. The sun, a fire, or a
  spell, far above 1, move towards the headroom. A fade removes the lift.
- The HUD and menus draw after the pass at their own white, so the bright scene shows above
  them.

With the option off, or on a screen with no headroom (headroom 1), nothing changes.
`openskycli game state frame` shows `postEffects.hdrDisplay`: `enabled`, the
`screenHeadroom`, and the `headroom` the pass uses. `game debug setting
rendering.hdrDisplay=on` turns it on for one run. The lift curve is OpenSky's choice
([unverified values](../unverified-values.md)).

## Blur and fade choices

- The radial blur quality is the launcher's "Radial blur quality" option, 2 by default as in the
  game's default settings. The full-screen blur reuses the Gaussian rows of the
  [bloom](../../skyrim/rendering/image-space-chain.md#bloom); that the game uses the same rows is
  likely, not confirmed.
- Depth of field draws as a [post effect](post-effects.md#depth-of-field) when its game option is
  on.
- A cross-fade rises and falls linearly over its fade time. The curve is OpenSky's choice. Only one
  cross-faded modifier is held, as in the game, and a new one replaces it; the old one fades out
  over the new one's fade time.
