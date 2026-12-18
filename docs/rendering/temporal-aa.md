---
type: Subsystem
title: Anti-aliasing and upscaling in the game and in OpenSky
description: How Skyrim SE smooths edges and scales the frame - FXAA, temporal anti-aliasing
  with its jitter table, luma-only history, weights, and resets, and dynamic resolution - and how
  OpenSky does the same work with MetalFX.
tags: [rendering, anti-aliasing, taa, metalfx]
---

# Anti-aliasing and upscaling in the game and in OpenSky

Skyrim SE smooths edges in two ways. FXAA (fast approximate anti-aliasing) blurs stair-step edges
in one frame. Temporal anti-aliasing (TAA) moves the camera by a part of a pixel each frame, the
jitter, and blends the new frame with the frames before it, the history. The Medium, High, and
Ultra presets turn TAA on and FXAA off; the Low preset turns FXAA on and TAA off. Both can run at
once, FXAA first.

| Part | The game | OpenSky |
| --- | --- | --- |
| FXAA | `[Display] bFXAAEnabled`, before TAA | The same option and rule, before the upscaler ([post effects](post-effects.md#fxaa)) |
| TAA | `[Display] bUseTAA`, with the rules on this page | The MetalFX temporal scaler at full size ([how OpenSky does it](#how-opensky-does-it)) |
| Smaller scene size | Dynamic resolution, off by default; a resize to the screen after TAA | A fixed render scale of 50 to 100%, rebuilt by a MetalFX scaler ([upscaling](upscaling.md)) |

Dynamic resolution and why OpenSky leaves it out are on the
[graphics options](../engine/graphics-options.md#picture-features-opensky-leaves-out) page.

## Jitter

The jitter comes from a fixed table of the Halton sequence, base 2 for x and base 3 for y, entries
1 to 8:

| Entry | x | y |
| --- | --- | --- |
| 1 | 1/2 | 1/3 |
| 2 | 1/4 | 2/3 |
| 3 | 3/4 | 1/9 |
| 4 | 1/8 | 4/9 |
| 5 | 5/8 | 7/9 |
| 6 | 3/8 | 2/9 |
| 7 | 7/8 | 5/9 |
| 8 | 1/16 | 8/9 |

A counter steps by one each rendered frame, wrapping after 8, before the entry is read. It starts
at 0, so the first frame uses entry 2. The offset in pixels is `h − 0.5`, so within ±0.5 pixel.
In clip space it is `(2h − 1) / width` and `(2h − 1) / height`, with the current render size, so
the jitter follows a dynamic resolution. With TAA off the offset is 0 and the counter stands
still. The jitter does not stop in a pause or a menu while the world still draws behind it.

## The blend

The game keeps no colour history. The input is the 8-bit target the tone mapping writes, in gamma
values, and every luma and threshold below works on those values. Between frames it keeps, per
pixel, in an 8-bit target, so each value is rounded to steps of 1/255:

- the history luma, with luma `(R + 2G + B) / 4`;
- a thin-feature count;
- the pixel's speed: the length of its motion in texture units, times the target width, divided by
  128, kept within 0 ... 1. Both axes count in width units.

Each pixel then runs these steps:

1. **Motion.** The motion vector comes from the nearest surface of the 3×3 pixels around it: the
   smallest depth value, with near at 0. A tie keeps the centre. The history is read with a
   linear filter and no mips where the pixel was last frame: the current position plus the
   motion, in texture units. The 9 current pixels, the motion, and the depth are read with a
   point filter.
2. **Unjitter.** The unjittered colour is a bilinear sample of the centre and the three pixels on
   the side the image was moved: the right column for a positive x jitter, and the row above for a
   positive y jitter, because clip-space y points up. With `p` the jitter in pixels on one axis,
   the neighbour weighs `|p|` and the centre `1 − |p|`; the four weights are their products.
3. **History colour from luma.** Among the 9 raw current pixels, not unjittered values, take the
   darkest one with a luma at or above the history luma, the high end, and the brightest one
   below it, the low end. The
   history luma is clamped into the range of the 9, and the history colour is the blend of the two
   ends at that luma, `t = (history − low) / (high − low)`. Ends within 0.01 of each other blend
   half and half. A missing end takes the pixel that exists. A tie keeps the pixel tested first:
   the centre, the row neighbour on the unjitter side, the column neighbour on that side, the
   diagonal on that side, the opposite row and column neighbours, then the other diagonals. So
   the history colour always comes from the current 3×3 pixels.
4. **Reject.** A previous position at or below 0, or at or above 1, on either axis, or an effect
   mask whose second channel is above 0.1, rejects the history: the stored speed counts as 0, the
   history luma becomes the centre luma, and the unjittered colour and the history colour become
   the raw centre. The thin-feature count still comes from the history. Where the 3×3 is inside
   the water mask, all but the diagonal opposite the unjitter side, and the effect mask's first
   channel is at most 0.1, the output is the current colour with no blend and no sharpen. Its
   luma, the count, and the speed are stored as usual.
5. **Speed change.** With `Δ = |new speed − stored speed|`, `a = max(0, 1 − 20Δ)` and
   `b = max(0, 1 − 100Δ)`. They reach 0 at about 6.4 and 1.3 pixels of change. The current colour
   is `unjittered + a × (centre − unjittered)`. So at rest the raw, jittered centre pixel enters
   the blend.
6. **Weight.** `w = lerp(min(a, lerp(0.8, 0.5, speed)), 0.99, count × b)`, with this frame's
   updated count. The result is `current + w × (history colour − current)`, kept within 0 ... 1.
   At rest that is 80% history and 20% current.
7. **Sharpen.** With `u` the unjittered colour: `s = r + 0.21 × (r − u)`, kept within 0 ... 1,
   then `s + 0.21 × (u − s)`, kept within 0 ... 1. Together that is about `0.956 r + 0.044 u`.
8. **Store.** `d = w × (history luma used − centre luma)`, with the raw centre's luma and the
   clamped history luma. If `|d| < 0.01` the centre luma is stored, else the centre luma plus `d`.
   The stored luma is then multiplied by `1 −` the effect mask's second channel and kept within
   0 ... 1. At `w = 0.8`, a history luma within 0.0125 of the centre luma is replaced by this
   frame's jittered centre luma.

A pixel is thin when fewer than 4 of its 8 neighbours have a luma strictly within 0.2 of its own.
The count is `0.95 × last + 0.25 × thin`, kept within 0 ... 1, and the game stores `count × b`, so
a speed change cuts the stored count too. From a new count of 0.9025, before the multiply by
`b`, the history luma is no longer clamped: a
missing end of step 3 then takes a stand-in white (luma and colour 1.001) or black (−0.001), and
the blend may reach past the 9 pixels. So a still, thin, high-contrast detail holds its history
much harder than 0.8.

At rest the history gives only a luma. The output colour comes from the current jittered 3×3
alone, so the game's own image still changes a little from frame to frame at edges: about 20% of
the jitter's change in the centre pixel goes straight to the screen.

The constants 0.5, 0.8, 0.21, and the tap scale 1 are fixed in the program. The game's INI keys
with the same defaults are never read; only a debug console command changes them.

Example: a still edge pixel whose history luma is 0.6, with neighbours of luma 0.4 and 0.7, keeps
the luma 0.6 and gets a colour two thirds of the way from the 0.4 neighbour to the 0.7 one.

## Resets

A reset clears the history to zero. It happens at the first use after start, and when the loading
screen opens and when it closes. Nothing else resets it: not a camera cut, not a switch between
first and third person, not a menu, a fade from black or the fader overlay, and not a large
camera move. The only guard against motion is per pixel, in the steps above. Objects drawn inside
a menu keep their own history.

In the opening the reset comes when the loading screen closes, about 0.25 s before the titles. The
14 s of black and the 15 s fade in then build on the same history. Because the colour always comes
from this frame's 3×3 pixels and only the luma is kept, a fade leaves no colour trail. The one
place the game itself can trail is a thin, high-contrast detail, such as a branch against the sky,
seen from a cart at a steady speed: its count can build up the 0.99 weight with no clamp.

Motion vectors are written per pixel into a two-channel half-float target. A rigid object uses last
frame's object transform and last frame's eye position, so a moving object gets its own motion.
The tree leaf shader also gets last frame's clock, and the grass shader last frame's wave time.
Some geometry types use the camera's motion only.

## Order in the frame

1. Full-screen effects: the world map, refraction, FXAA, depth of field, one more, radial blur,
   full-screen blur, and the hit effect.
2. A copy, or the HDR pass.
3. TAA.
4. Depth of field, radial blur, full-screen blur, and the hit effect, when they are held back
   until after TAA. That is the default.
5. Upscaling from the dynamic-resolution size to the screen size, when the two differ.

## How OpenSky does it

OpenSky does not run the game's TAA rules. It hands TAA to the MetalFX temporal scaler, which
Apple ships with macOS. `bUseTAA` with the render scale off picks that scaler at 100%: the scene
draws at full size, and the scaler only anti-aliases. A render scale below 100% uses the same
scaler, which then also upscales. The inputs it takes, and their signs, are on the
[upscaling](upscaling.md#conventions) page.

The two paths differ in these ways:

- **History.** MetalFX keeps a full colour history, which can trail where the game cannot
  ([#2819](https://github.com/jjgroenendijk/opensky/issues/2819)). The game keeps only a luma,
  so 20% of its jittered centre pixel reaches the screen each frame. A still image therefore holds
  steadier in OpenSky than in the game. OpenSky keeps MetalFX for that reason, and because the
  scaler is part of the system.
- **Jitter.** The same Halton table, bases 2 and 3, eight entries. OpenSky's first frame uses
  entry 1, the game's entry 2.
- **Motion.** OpenSky writes a motion vector for the camera, for each moving object, for skinned
  meshes by their bone poses, and for tree and grass vertices that the wind moves, the bones of
  skinned trees included. The wind pass draws them again with last frame's wind and tree clock,
  so a swaying branch does not smear.
- **Resets.** Like the game, a loading screen resets the history, and cells that stream in do
  not. MetalFX also resets on a camera cut, a move of more than 1024 units or a turn of more than
  60 degrees in one frame, because its colour history would show a ghost of the old view. A
  change of render scale, scaler, frame interpolation, or window size resets it too.
  `openskycli game state frame` lists each reset by cause under `upscale`.
- **Masks.** While the animation clock runs, OpenSky passes MetalFX a reactive mask: water and
  the blended shapes take the current frame alone, as inside the game's water mask, and each
  particle marks its cover. The game has no particle mask. OpenSky has no effect mask
  ([upscaling](upscaling.md#reactive-mask)).
- **Hold.** After MetalFX, OpenSky runs the game's weight on still pixels: 0.8 of the history,
  toward 0.99 for a thin detail, with the game's thin rule and count. The game cuts the weight
  when a pixel's speed changes; OpenSky cuts it when the pixel moves, by up to 1.28 output pixels,
  because MetalFX already handles motion ([upscaling](upscaling.md#the-hold)).
- **Order.** The scaler runs after the scene and its image-space pass and before the menus and
  the HUD. So depth of field and the blurs run before it, where the game runs them after TAA.
