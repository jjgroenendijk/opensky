---
type: Subsystem
title: Anti-aliasing and upscaling in OpenSky
description: How OpenSky does the work of FXAA, temporal anti-aliasing, and dynamic resolution
  with MetalFX.
tags: [rendering, anti-aliasing, taa, metalfx]
---

# Anti-aliasing and upscaling in OpenSky

The game's rules are on [the Skyrim page](../../skyrim/rendering/temporal-aa.md).

FXAA uses the same option and rule as the game, before the upscaler ([post
effects](post-effects.md#fxaa)). Dynamic resolution is left out; the [graphics
options](graphics-options.md#picture-features-opensky-leaves-out) page says why. A fixed
render scale of 50 to 100% is rebuilt by a MetalFX scaler ([upscaling](upscaling.md)).

## How OpenSky does it

OpenSky hands TAA to the MetalFX temporal scaler, which
Apple ships with macOS. `bUseTAA` with the render scale off picks that scaler at 100%: the scene
draws at full size, and the scaler only anti-aliases. A render scale below 100% uses the same
scaler, which then also upscales. The inputs it takes, and their signs, are on the
[upscaling](upscaling.md#conventions) page.

- **History.** MetalFX keeps a full colour history, which can trail
  ([#2819](https://github.com/jjgroenendijk/opensky/issues/2819)). OpenSky keeps MetalFX because the
  scaler is part of the system.
- **Jitter.** The same Halton table, bases 2 and 3, eight entries.

- **Motion.** OpenSky writes a motion vector for the camera, for each moving object, for skinned
  meshes by their bone poses, and for tree and grass vertices that the wind moves, the bones of
  skinned trees included. The wind pass draws them again with last frame's wind and tree clock,
  so a swaying branch does not smear.
- **Resets.** Like the game, a loading screen resets the history, and cells that stream in do not. A
  change of render scale, scaler, frame interpolation, or window size resets it too. `openskycli
  game state frame` lists each reset by cause under `upscale`.
- **Masks.** While the animation clock runs, OpenSky passes MetalFX a reactive mask: water and the
  blended shapes take the current frame alone, as inside the game's water mask, and each particle
  marks its cover ([upscaling](upscaling.md#reactive-mask)).
- **Hold.** After MetalFX, OpenSky runs the game's weight on still pixels: 0.8 of the history,
  toward 0.99 for a thin detail, with the game's thin rule and count. OpenSky cuts the weight when
  the pixel moves, down to 0 at 0.125 output pixels, because MetalFX already handles motion
  ([upscaling](upscaling.md#the-hold)).
- **Order.** The scaler runs after the scene and its image-space pass and before the menus and the
  HUD.

## Commands

- `openskycli game state frame` lists each reset by cause under `upscale`.
