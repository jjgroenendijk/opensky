---
type: Game Behaviour
title: Screen-space post effects
description: The screen-space effects the game draws from the scene colour and depth - FXAA,
  ambient occlusion, indirect light, screen-space reflection, volumetric light, depth of field,
  and lens flare - and the values behind them.
tags: [rendering, image-space]
---

# Screen-space post effects

The game draws screen-space effects after the scene: FXAA, ambient occlusion, indirect light,
screen-space reflection, volumetric light, depth of field, and lens flare. Each one is a game
option. They all read pixels around the one they change, and most read the scene depth.

## FXAA

`[Display] bFXAAEnabled`. FXAA (fast approximate anti-aliasing) smooths stair-step edges. It runs
first, on the colour the other effects start from.

## Ambient occlusion

`[Display] bSAOEnable`. Ambient occlusion darkens creases and corners, where less light from
the sky reaches.
[The game's steps](ambient-occlusion.md#the-games-occlusion-steps) have their own page.

## Indirect light

Screen-space indirect light is off by default. Lit surfaces bounce some of their colour onto the
surfaces that face them. The game traces it at full size, blends it with last frame, blurs it, and
adds it to the scene colour before tone mapping.

```mermaid
flowchart TD
    A[Trace: 15 taps per pixel] --> B[Blend with last frame's unblurred trace]
    B --> C[Fade out by distance]
    C --> D[Keep as next frame's history]
    C --> E[Blur: 15 taps across, then 15 down]
    E --> F[Composite: scene colour + light]
```

All lengths are game units, and $`z`$ is the pixel's linear view depth. A half-size option exists
and is off by default. The defaults are:

| Value | Default |
| --- | --- |
| strength $`s`$ | 50 |
| radius $`R`$ | 100 |
| base bias | 2.5 |

### Indirect light trace

$`v`$ runs from the pixel to the tap. The pixel's normal $`N`$ comes from the normal buffer; the
tap's normal $`N_t`$ comes from the 2 x 2 derivatives of the tap positions. $`i`$ is the tap, 0 to
14.

| Term | Formula | Notes |
| --- | --- | --- |
| Tap distance, in pixels | $`\frac{100 R}{z} \cdot \frac{i + 0.5}{15}`$ | The 100 is fixed: it does not follow the field of view or the screen size. Nothing caps the spread. |
| Tap angle, in radians | $`(i + 0.5) \cdot 3.349334 + \varphi_{pixel} + \varphi_{frame}`$ | |
| $`\varphi_{pixel}`$ | $`10 \cdot (3 p_x \oplus (p_x + 1) p_y)`$ | In wrapping 32-bit integers with $`p_x`$ and $`p_y`$ the pixel's column and row, then read as radians. It does not change between frames. |
| $`\varphi_{frame}`$ | a new random angle from 0 to π each frame | Only pixels with $`z`$ up to 3500 add it. |
| Depth pyramid level | $`\mathrm{clamp}(\lfloor \log_2 h \rfloor - 3, 0, 4)`$ | $`h`$ is the tap's distance in pixels. The tap rebuilds its position from the pixel it lands in. |
| Tap weight | $`\max\left(\frac{(v \cdot N)(v \cdot N_t) - b}{\lvert v \rvert^4 + 0.01}, 0\right) \cdot \max(R^2 - \lvert v \rvert^2, 0)^3 \cdot \left(1 - \frac{\lvert v \rvert}{R}\right)`$ | A tap adds its scene colour times this. There is no minus sign before either dot product. |
| Bias $`b`$ | $`2.5 + 5 (x^2 + y^2) + 10 \max\left(\min\left(\frac{z}{7000}, 1\right) - 0.3, 0\right)`$ | $`x`$ and $`y`$ are the pixel's place on the screen from -1 to 1. |
| Light | $`\max\left(\frac{\mathrm{sum}}{R^6} \cdot \frac{s}{3}, 0\right)`$ | Nothing else clamps a tap, the sum, or the light. |

Because $`(v \cdot N)(v \cdot N_t)`$ is at most $`\lvert v \rvert^2`$, a tap nearer than about 1.6
units is rejected, and one tap's $`((v \cdot N)(v \cdot N_t) - b) / \lvert v \rvert^4`$ is at most
$`1 / (4b)`$, 0.1 at the centre bias. So at the default strength one tap adds at most
$`0.1 \cdot 50 / 3`$, about 1.7 times its colour, and the blur spreads it.

### Indirect light blend and blur

| Step | Formula | Notes |
| --- | --- | --- |
| Blend with last frame | $`\mathrm{out} = \mathrm{cur} + w \cdot (\mathrm{history} - \mathrm{cur})`$ | |
| History weight $`w`$ | $`0.3 \cdot \max(1 - 200 \lvert d_n - d_{n,last} \rvert, 0) \cdot \sum \max(1 - 0.7 \lvert \Delta c \rvert, 0)`$ | The sum runs over the three colour channels. $`w`$ is 0 when last frame's point is within 1 percent of the screen edge. |
| Depth share $`d_n`$ | $`\min\left(\frac{z}{7000}, 1\right)`$ | The history holds $`d_n`$ in 8 bits. |
| Distance fade | the smoothstep of $`\frac{10000 - z}{10000}`$ | That faded, unblurred value, with $`d_n`$, is next frame's history. |

Last frame's point is the current place plus the pixel's own
[motion](temporal-aa.md#motion-vectors). No term of $`w`$ looks at the motion itself.

The blur is the game's plain separable blur: 15 taps at -7 to +7 pixels across, then 15 down,
with no depth test. The composite adds the blurred light to the scene colour; it does not
multiply it by the albedo or the occlusion. The sky gets no light because the distance fade is 0
there.

## Volumetric light

`[Display] bVolumetricLightingEnable` and `iVolumetricLightingQuality`. Sun light that falls
through the air between the camera and a surface makes shafts where shadows break it. By
default the game draws none in interiors.

Each weather names 4 `VOLI` volumetric lighting records in `WTHR` `HNAM`, one per time of
day ([UESP VOLI](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/VOLI)). They blend with
the same time-of-day and weather-transition weights as the sky colours. An interior, or a
weather without the link, uses the fallback values in brackets below. Each field maps to the
shader like this:

| `VOLI` field | Use | Fallback |
| --- | --- | --- |
| `CNAM` intensity | scales the summed light | 2 |
| `DNAM` custom colour contribution $`c`$ | $`\mathrm{light} = \mathrm{sun} \cdot (1 - c) + \mathrm{colour} \cdot c`$ | 0 |
| `ENAM` to `GNAM` colour | as above | 1, 1, 1 |
| `HNAM` density contribution $`d`$ | $`\mathrm{density} = 1 + d \cdot (\mathrm{noise} \cdot \mathrm{fade} - 1)`$ | 0 |
| `INAM` density size | the noise repeats every $`80 \cdot \mathrm{size}`$ units, over 32 cells | 10 |
| `JNAM` wind speed | each frame the noise moves along the wind by $`\mathrm{speed} \cdot \mathrm{size} \cdot \mathrm{wind} \cdot \mathrm{seconds} \cdot u`$, with wind the wind strength and $`u`$ a random 0 to 1 | 0 |
| `KNAM` falling speed | each frame the noise falls by $`\mathrm{speed} \cdot \mathrm{size} \cdot \mathrm{seconds} \cdot u`$, with $`u`$ a random 0 to 1 | 0 |
| `LNAM` phase contribution $`p`$ | $`\mathrm{phase} = 1 + p \cdot (\mathrm{HG} - 1)`$, with HG the Henyey-Greenstein value | 1 |
| `MNAM` phase scattering $`g`$ | the Henyey-Greenstein asymmetry | 0.6 |
| `NNAM` sampling range factor $`r`$ | the slices are even in $`\mathrm{depth}^r`$ | 40 |

The vanilla records all use colour 1, 1, 1, custom colour 0, density 0.3, size 10, wind 15,
falling 0.3, and range 40. Intensity runs 1 to 4, and $`p`$ and $`g`$ run 0.7 to 0.85.

### Volumetric light steps

```mermaid
flowchart TD
    A[Sum lit x density x phase over the slices] --> B[Read the sum at the pixel's depth]
    B --> C[Scale by intensity / slice count]
    C --> D[Add the fixed noise]
    D --> E[Blend with last frame's unblurred value]
    E --> F[Keep as next frame's history]
    E --> G[Blur across, then down]
    G --> H[Multiply by the light colour]
    H --> I[Add to the fogged scene colour]
```

| Term | Formula | Notes |
| --- | --- | --- |
| Slices | even in $`\mathrm{depth}^r`$ | The air between the near plane and the far plane is cut into slices. $`\mathrm{depth}`$ is the 0 to 1 depth buffer value. |
| Slice value | $`\mathrm{lit} \cdot \mathrm{density} \cdot \mathrm{phase}`$ | $`\mathrm{lit}`$ is one tap of the [sun cascades](shadows.md#the-sunbeams), and 1 past the last cascade. |
| Henyey-Greenstein | $`\frac{1 - g^2}{4 \pi (1 - g \cos \theta)}`$ | With $`\theta`$ the angle between the view ray and the sun. |
| $`\mathrm{fade}`$ | $`1 - 0.75 \cdot \mathrm{smoothstep}(h)`$ | Weakens the noise above the camera. $`h`$ is the height above the camera over 150 units, from 0 to 1. So from 150 units up the noise counts for a quarter. |
| Pixel value | $`\frac{\mathrm{intensity} \cdot \mathrm{sum}}{\mathrm{slice\ count}}`$ | A pixel takes the slices in front of it; the sky takes all but about the last one. The noise and the history work on this value. |
| Fixed noise | $`\frac{\mathrm{noise}}{32} - \frac{1}{128}`$ | Added to each pixel's value. The noise is an 8×8 texture that repeats over the screen with no filter and never changes ([its values](image-space-chain.md#volumetric-light)). |
| History weight | $`0.75 \cdot (1 - \mathrm{smoothstep}(\min(100 \lvert \mathrm{depth}_{now} - \mathrm{depth}_{last} \rvert, 1)))`$ | With the 0 to 1 depth buffer values. It counts only where last frame's place is at least 0 and below 1 on both axes. |

With $`r`$ = 40 almost all slices lie far away, so the light shows as bright haze on distant land
and on the sky.

Last frame's value is read at the pixel's own [motion](temporal-aa.md#motion-vectors). The sky keeps
its history, because both depths are 1. Last frame's light and depth are both read with a linear
filter and clamped to the edge. The history is the image before the blur.

After the blur the value is multiplied by the light colour and added to the scene colour, with no
clamp, so where there is no light the noise can darken the scene a little [likely]. The light joins
after the fog and before the luminance measure, the bloom, and the tone curve, so the eye adaptation
sees it.

## Depth of field

`[ImageSpace] bDoDepthOfField`. The current image space's `DNAM` gives a strength, a focus
distance, a range, and a code for the sides, the sky, and the blur radius
([image space records](../formats/image-spaces.md#depth-of-field)). Weather and cell image
spaces blend the strength, distance, and range by weight. The code does not blend that way:
its low 3 bits (sides and sky) and its bits from 7 up are ORed over every image space in the
blend, whatever its weight. Its radius part, from bit 3 up, is a weighted sum cut to a whole
number after each add, so the radius can drop during a transition. The strongest running
modifier with a depth of field strength above 0 replaces all four values, with no blend
([image space records](../formats/image-spaces.md#imad-header)). A use-target modifier with
no target, as the console, Papyrus, and magic effects start them, uses a distance of 0 and a
range of 1, so every pixel past 1 unit gets the whole strength.

### The game's blur

The game makes one blurred copy of the frame and mixes it with the sharp frame. Each pixel's
blur amount, 0 to 1, sets the mix.

```mermaid
flowchart TD
    A[Scene colour] --> B[4 x 4 box downsample to a quarter of the size]
    B --> C[Depth-aware 5-tap Gaussian across, then down]
    A --> E[mix sharp and blurred by the amount]
    C --> E
    D[Scene depth] --> F[Blur amount per pixel]
    F --> E
    E --> G[Composite]
```

#### The blur amount

| Term | Formula | Notes |
| --- | --- | --- |
| Pixel's amount | $`\mathrm{saturate}(\mathrm{ramp}) \cdot \mathrm{strength} \cdot (1 - 0.5 \cdot \mathrm{sky\ share})`$ | With no other scale. The strength is not clamped. |
| Far ramp | $`\frac{z - \mathrm{distance}}{\mathrm{range}}`$ | From 0 at the focus distance to 1 at the focus distance plus the range. |
| Near ramp | $`\frac{\mathrm{distance} - z}{\mathrm{range}}`$ | From 0 at the focus distance to 1 at the focus distance minus the range. |

The range is the width of the ramp, not a distance from the camera. A depth of 0.00001 or less never
blurs.

The code picks the sides:

| `code & 3` | Near blur | Far blur | Composite |
| --- | --- | --- | --- |
| 0 | yes | yes | normal |
| 1 | yes | no | normal |
| 2 | no | yes | "distant" |
| 3 | no | no | normal |

Every vanilla image space code is $`2 + 4n`$, so the distant composite always runs and an image
space alone never blurs the foreground. Near blur comes only from a modifier's front flag or from
the focus on the view centre. A modifier's code is its `DNAM` flags byte, read the same way.

The depth of field runs while the game option is on, its internal switch is on (the default), and
the blended strength is above 0, or the camera is under water and the under-water image space has a
strength above 0. Fully under water, that image space's four values replace the others.

Example: strength 0.7, distance 0, and range 10,000, as in the fog image spaces.

| Pixel | Amount |
| --- | --- |
| A tree 2,500 units away | $`0.7 \cdot 0.25 = 0.175`$, so its pixels are 17.5 percent the blurred copy |
| A mountain past 10,000 units | 0.7 |

#### The blurred copy

The 4 x 4 box makes a quarter-size image: 480 x 270 for a 1920 x 1080 frame. All the blur
steps count in its texels, so the blur scales with the screen size.

| | Usual path | Other path |
| --- | --- | --- |
| When | an INI switch that is on by default | that switch is off, or the compute blur fails |
| Kind | depth-aware compute blur at quarter size, across and then down | separable Gaussian, one quarter-size texel apart |
| Taps | 5 | $`2r + 1`$ |
| Radius | ignores the blur radius in the code | `r = (code >> 3) & 15`, 0 meaning 3 and at most 7 |
| Weights, from the centre out | 0.38774, 0.24477, 0.06136 | the table below |
| Reach, in full-size pixels | about 8, plus the box | $`4r`$, plus the box |

The usual path shares its launcher with the volumetric light blur, but it is its own shader: the
volumetric light blurs one channel with its own kernel.

Its Gaussian is depth-aware, in each pass:

| Term | Formula | Notes |
| --- | --- | --- |
| $`s`$ | 4 times the centre's raw hardware depth minus that of the taps at ±1 and ±2 | |
| $`w`$ | $`\min(25 \lvert s \rvert, 1)`$ | |
| Move back toward the unblurred centre | $`0.5 \cdot \mathrm{smoothstep}(w)`$ | So a depth step keeps at most half its sharpness. |

The weights of the other path, from the centre out:

| $`r`$ | Weights |
| --- | --- |
| 1 | 0.787, 0.1065 |
| 2 | 0.4026, 0.2442, 0.05449 |
| 3 | 0.2707, 0.2167, 0.1113, 0.03663 |
| 4 | 0.2042, 0.1802, 0.1238, 0.06628, 0.02763 |
| 5 | 0.164, 0.1514, 0.1191, 0.07981, 0.04559, 0.02219 |
| 6 | 0.137, 0.1297, 0.1097, 0.08311, 0.05633, 0.03417, 0.01854 |
| 7 | 0.1177, 0.113, 0.09997, 0.08151, 0.06125, 0.04242, 0.02708, 0.01593 |

The copy is blurred from the whole frame, with no mask for sharp pixels. So a sharp shape in
front of a blurred background spreads a halo into the background around it; the depth-aware
step halves that halo at most. The background never covers the sharp shape, because the
shape's own amount is near 0.

### What the depth holds

The effect reads the frame's hardware depth as it is when the image space steps run, not the
linear camera-Z target. That depth holds
the nearest of:

- opaque shapes and terrain;
- the kept texels of alpha-tested shapes: tree leaves and branches, grass, and decals;
- object LOD and tree LOD;
- the first-person arms and weapon, in their own depth range of 0 to 0.01;
- distant LOD terrain, and the sky at the far value.

Alpha-blended shapes test depth and never write it, and most vanilla effects and particles do
not write it either. So a see-through surface takes the blur of what is behind it. A shape
whose NIF clears the depth write flag never reaches this depth.

| Raw depth $`d`$ | Read as | Distance |
| --- | --- | --- |
| up to 0.01 | first-person | stretched by 100 and turned into a distance with the first-person camera's near and far planes |
| larger | the world | $`d' = 1.01 d - 0.01`$, then $`z = \frac{n f}{f - d' (f - n)}`$ with the world camera's near and far planes |
| above 0.999999 | sky | see below |

The arms are near, so a far-side blur reaches them only when the focus distance is near 0.

Without the sky flag, the sky gets the full far blur. With it, a sky pixel reads 9 depths on a 3 x 3
grid, 3 pixels apart:

```mermaid
flowchart TD
    A[Sky pixel] --> B{Sky flag set?}
    B -->|no| C[Full far blur]
    B -->|yes| D{All 9 depths are sky?}
    D -->|yes| E[Stays sharp]
    D -->|no| F[Average depth, times 1 - 0.5 x sky share]
```

So the horizon gets about half the blur.

Water, alpha-blended shapes, particles, the sun glare, and the first-person colour draw
before the effect and blur with the scene. The screen blood and the whole interface draw
after it and never blur.

### Focus on the view centre

Bit 7 (0x80) of the frame's final depth of field code focuses on what the view centre shows.
The code is the winning modifier's `DNAM` byte 225, or the image space's own code when no modifier
has a strength above 0 ([image space records](../formats/image-spaces.md#depth-of-field)). No
vanilla image space code sets the bit. A modifier's "Use Target" (byte 224) only sets the
distance and range from its target. With the bit on, dynamic INI values replace the strength,
distance, and range, and the menu's depth of field blur slider scales the strength:

| Term | Value |
| --- | --- |
| Focus $`f`$ | the camera distance at the screen centre, found on the GPU with a centre weight; sky and far points count as 50,000 units |
| Mix $`t`$ | $`\mathrm{clamp}\left(\frac{f - 100}{900}, 0, 1\right)`$ |
| Range | 100 units at $`t`$ = 0, 10,000 units at $`t`$ = 1 |
| Strength | 0.8 at $`t`$ = 0, 0.56 at $`t`$ = 1 |

The range and the strength are each a mix of a near-focus value and a far-focus value by $`t`$. The
blur grows over the range on both sides of $`f`$, unless the modifier's flags pick a side; the side
choice still applies with this focus.

The weight of the centre against each ring point changes with the view:

```mermaid
stateDiagram-v2
    Moving: View moves, weight 0.6
    Easing: Weight eases over 1 second on a quarter sine
    Still: Weight 1.6 outdoors, 1.0 indoors
    [*] --> Moving
    Moving --> Easing: turned less than 2 degrees and moved less than 5 units for 0.5 seconds
    Easing --> Still
    Easing --> Moving: turn or move
    Still --> Moving: turn or move
```

## Screen-space reflections

The game's screen-space reflection option turns on the reflection of lit surfaces, as well as the
water's own reflection ([water](water.md)).

## Lens flare

The sun's lens flare comes only from the weather's lens flare link, `WTHR` `GNAM`. No vanilla
weather has one, so the vanilla sun shows no flare, no ghost discs, and no halo.

## Image-based lens flare

`[Display] bIBLFEnable`. Bright parts of the frame bleed into soft streaks along the screen axes.
[Game screen effects](game-screen-effects.md#image-based-lens-flare) has the game's steps and
values.
