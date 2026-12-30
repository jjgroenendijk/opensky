---
type: Game Behaviour
title: Ambient occlusion
description: The steps of the game's ambient occlusion - its taps, contrast, blend with last frame,
  and blur - and what it covers.
tags: [rendering, image-space]
---

# Ambient occlusion

`[Display] bSAOEnable`. Ambient occlusion darkens creases and corners, where less light from
the sky reaches.

## The game's occlusion steps

```mermaid
flowchart TD
    A[5 taps per pixel] --> B[Contrast curve]
    B --> C[Average inside each 2x2 block]
    C --> D[Blend with last frame's unblurred value]
    D --> E[Keep as next frame's history]
    D --> F[Blur: 7 taps across, then 7 down]
    F --> G[Multiply the lit scene colour, before the fog]
```

$`z`$ is the linear depth along the view axis in game units, and $`d = \min(z / 7000, 1)`$. A place
is a point on the screen in texture units: 0 to 1, with y down. The defaults are:

| Value | Default |
| --- | --- |
| intensity | 15 |
| radius $`R`$ | 250 game units |
| bias | 2.5 |
| contrast $`k`$ | 0.11 |
| history difference factor | 0.3 |

The other numbers below are fixed. The effect runs at full size; a half-size option is off
by default.

### Taps

$`v`$ is the view-space vector from the pixel to the tap. $`i`$ is the tap, 0 to 4.

| Term | Formula | Notes |
| --- | --- | --- |
| Tap distance, in pixels | $`0.2 (i + 0.5) \cdot \frac{100 R}{z}`$ | So the last tap is $`22500 / z`$ pixels away. The field of view and the screen size do not change this, and nothing caps it. |
| Tap angle, in radians | $`(i + 0.5) \cdot 2.512 + \varphi_{pixel} + \varphi_{frame}`$ | The same $`\varphi_{pixel}`$ and $`\varphi_{frame}`$ as [indirect light](post-effects.md#indirect-light-trace). Only pixels with $`z`$ up to 3,500 add $`\varphi_{frame}`$. |
| Depth pyramid level | $`\mathrm{clamp}(\lfloor \log_2 h \rfloor - 3, 1, 4)`$ | $`h`$ is the tap's distance in pixels. Level 1 is half size. |
| Tap value | $`\max\left(\frac{v \cdot N - b}{\lvert v \rvert^2 + 0.01}, 0\right) \cdot \max(R^2 - \lvert v \rvert^2, 0)^3`$ | |
| Bias $`b`$ | $`2.5 + 10 \max(d - 0.3, 0) + 2 (x^2 + y^2)`$ | Grows with depth and toward the screen edge, with $`x`$ and $`y`$ in clip space. |

Each pyramid level keeps one texel of the level above and does not average. The depth is read with a
linear filter. The tap's position uses the pixel plus the offset, cut to whole pixels.

A tap nearer than the view depth of a hardware depth of 0.01 adds nothing. That is about 1.01 times
the near distance, so this only stops the first-person arms from darkening the world.

### Contrast and average

| Step | Formula | Notes |
| --- | --- | --- |
| Occlusion | $`A = \max\left(1 - \frac{15 \cdot \mathrm{sum}}{R^6}, 0\right)`$ | The sum is not divided by the tap count. |
| Contrast, $`k`$ below 0.5 | $`A' = A^{2k}`$ | With the default, $`A' = A^{0.22}`$. |
| Contrast, else | $`A' = A^{1 / (2 - 2k)}`$ | |

Then each 2×2 block averages across: where $`z`$ changes by less than 0.02 units, the two pixels of
a row take their mean. The same follows down, on the result. The game uses coarse screen
derivatives, so the top row's difference, and its depth test, also serve the bottom row [likely].

### Blend with last frame

The motion of a pixel is last frame's place minus this frame's place, without the jitter of either
frame ([motion vectors](temporal-aa.md#motion-vectors)). The history is read at the current place
plus the pixel's own motion, with a linear filter. A place off the screen is clamped to the edge;
there is no other test.

| Term | Formula | Notes |
| --- | --- | --- |
| Result | $`\mathrm{out} = A' + w \cdot (\mathrm{history} - A')`$ | |
| Weight $`w`$ | $`m \cdot a \cdot q`$ | |
| Motion term $`m`$ | $`\max(1 - 200 \lvert \mathrm{motion}_{here} - \mathrm{motion}_{ahead} \rvert, 0.2)`$ | $`m`$ reaches 0.2 at a difference of 0.004. |
| Value term $`a`$ | $`\mathrm{clamp}(1 - 0.3 \lvert A' - \mathrm{history} \rvert, 0, 1)`$ | |
| Depth term $`q`$ | $`\max(1 - 200 \lvert d - d_{history} \rvert, 0)`$ | |

"Ahead" is the current place plus 0.055 times the motion's direction, clamped to the edge. It lies
toward last frame's place. The direction is normalised in texture units, with no correction for the
screen's shape. For a motion of exactly 0 the direction has no value, and "ahead" becomes the
top-left corner of the screen [likely]. With a still camera and nothing moving in that corner,
$`m = 1`$.

Example: a person walks over still ground. Where a leg meets the ground, "here" and "ahead" move
differently, so the history counts for a fifth of its normal share, and the shading does not trail.

The history keeps the value in 8 bits, and $`d`$ in 16 bits over two 8-bit channels. The rounding
makes a stored $`d`$ of about 0.504 or more too small by about 0.0039. So past about 3,527 units
$`q`$ is at most about 0.22, even at rest. In the first frame the history is 0, so $`q`$ is 0.

A pixel with $`z`$ of 7,000 units or more outputs 1. There is no fade before that.

### Blur

7 taps, across and then down:

| Tap, in pixels | 0 | ±2 | ±4 | ±6 |
| --- | --- | --- | --- | --- |
| Weight | 0.15317 | 0.444893 | 0.422649 | 0.392902 |

Each tap but the centre is multiplied by $`\max(1 - 2000 \lvert d_{tap} - d_{centre} \rvert, 0)`$,
which is 0 from 3.5 units on. The sum is divided by the used weights plus 0.0001.

### What the occlusion covers

The occlusion runs after the opaque surfaces and the decals. The first-person arms, particles, and
other blended surfaces draw after it, so it never darkens them. The screen-space reflection is added
before the multiply, so the occlusion darkens it too. With the improved snow shader on, a setting is
added to the occlusion of snow pixels, capped at 1. Its default is 1, so snow gets no occlusion.

The item-crafting menu can switch to a version with no history: 15 taps, a step of 3.349334 radians,
a reach divided by 15, no $`\varphi_{frame}`$, and a sum divided by 3.
