---
type: Game Behaviour
title: Image space pass
description: How the game turns the resolved image space and running modifiers into a post-process
  pass: tone mapping, blending, modifier rules, blur effects, bloom and light scales, triggers,
  and the low-health pulse.
tags: [rendering, image-space, weather]
---

# Image space pass

The image space pass is the last full-screen pass of a frame. It applies the color grade of
the current place: saturation, brightness, contrast, tint, and fade. The record layout is in
[image space records](../formats/image-spaces.md); this page covers the runtime.

## Data flow

1. The weather system or the interior cell names a baseline `IMGS` each frame, as section
   "Resolution" of the format page explains. A water's image space never becomes the
   baseline: under water only its depth of field is used.
2. Spells, explosions, and scripts start `IMAD` modifiers. Each one runs for its playback
   time, then ends; a looping one runs until it is stopped.
3. The pass reads the baseline with every modifier applied, clamps the values to a range the
   shader can show, and draws. A neutral result skips the pass, so a frame without an image
   space costs nothing.

## HDR tone mapping

The game tone maps and grades the colour values it stores, with no sRGB step. Its shaders work in
gamma space.

- **Measure.** The game takes a plain mean, not a log mean, of every pixel's luminance with
  the weights (0.2125, 0.7154, 0.0721), in stored values
  ([eye adaptation](image-space-chain.md#eye-adaptation)). The measured image is the one the
  tone map reads: it holds the fog, the sky, and the
  [volumetric light](post-effects.md#volumetric-light), but not the bloom.
- **Quarters.** The game measures the scene down to a 2 x 2 grid, so each screen quarter has
  its own mean, X, and Y. A pixel reads them blended, as a linear sampler reads a 2 x 2
  texture: one quarter's values up to its centre, then a mix towards the next quarter. So a
  bright sky does not darken the ground below it through the contrast pivot.
- **Adapt.** Two values, X and Y, follow the mean M. Each frame each moves by `(M - old) *
  rate`, at least 1/256 and never past M. With `S = speed * 2`, `K = strength * 0.4`, and
  `n = 30 * seconds`, X uses the rate `1 - (1 - 0.01 S / K)^n` and Y `1 - (1 - 0.01 S)^n`.
  The speed is a percent of the gap per 1/30 s, as the CK wiki says.
- X and Y follow the same mean; only their rates differ. There is no minimum, maximum, or
  key value, and a mean that is not a number keeps the old values.
- **Exposure** is `Y / X`. In a steady scene both equal M, so the exposure is 1. Adaptation
  only shows for a short time after the light changes, such as at a cave mouth. It never
  pushes a night scene towards a fixed brightness.
- **Curve.** On the pixel's luminance `L = max(luma, 0.00001)`, `x = L * Y / X` and
  `T = x * (1 + x / (1.1 white)²) / (1 + x)`. The colour is scaled by `T / L`. An INI option,
  off by default, uses a filmic curve instead: `t = max(x - 0.004, 0)`, then
  `T = (t(6.2t + 0.5) / (t(6.2t + 1.7) + 0.06))^2.2`, divided by the same curve at 1.4 white.
- **Bloom.** After the curve the game adds the bloom: `c = c * T / L + bloom *
  saturate(receiveBloomThreshold - T)`. The bloom is not tone mapped. So a dark pixel takes
  the most bloom: a black pixel gets it at the whole receive threshold, 0.45 in
  `ISSkyrimClearNIGHT`.

The grade follows, in this order: luminance `g` of the colour with the bloom; saturation, a mix
from `g` towards the colour; tint, a mix towards `g` times the tint colour by the tint amount;
brightness, a multiply; contrast, `contrast * (c - X) + X`, which pivots around the adapted
luminance X, not 0.5; a clamp to 0 to 1; the gamma, `c^(1 / gamma)`; and the fade, after the
gamma. The gamma is the game's display brightness setting: 1 by default, and its slider maps 0
to 1 onto 0.6 to 1.4. INI boost values are added to the saturation, the brightness, and the
contrast; all are 0 by default. On the world map the contrast gets -0.3 and the brightness
+0.25. Nothing else lifts dark tones: only the bloom, a contrast below 1, a gamma above 1, or
the tint can.

Example, a night in `ISSkyrimClearNIGHT` (saturation 1.4, brightness 1.25, contrast 1.5, tint
0.8 toward `g` x (0.514, 0.529, 0.518)), for the mapped colour (0.03, 0.10, 0.14) with X = 0.05
and no bloom. `g` is 0.088. The saturation gives (0.007, 0.105, 0.161), the tint (0.038, 0.058,
0.069), the brightness (0.047, 0.073, 0.086), and the contrast (0.045, 0.084, 0.104), about
(12, 21, 26) out of 255. Without the tint the same steps give (0, 44, 71) out of 255: the tint
turns 80 % of each pixel into a neutral grey, which raises the weakest channel.
An image space with no white point skips the curve.

## Blending

The game stores gamma-space colour, so the hardware mixes a translucent surface with the colour
behind it as stored values.

The game blends particles and ribbons the same way, on stored values, and an additive shape adds
its stored value ([effect shapes](effect-shapes.md#the-blend)). Their mix differs from an 8-bit
target only in precision: its main target is a float format. By default that is 11/11/10 float
(red and green 11 bits, blue 10, no alpha channel). With the game's 64-bit HDR target option,
which the Ultra preset turns on, it is 16-bit float RGBA. No scene shader applies a gamma power;
the only power is in the tone mapping.

The main menu smoke stacks many cards of very low alpha. Each card moves the stored value by less
than one step of an 8-bit target, so a gamma-space mix into 8 bits rounds every step away. In a
float target the steps add up.

## Combining modifiers

The [CK wiki "ImageSpace Modifiers"](https://ck.uesp.net/wiki/ImageSpace_Modifiers) page gives
two rules:

- The tint RGB is the average of every active tint, weighted by its alpha. The alpha is the
  highest alpha. The baseline `IMGS` tint takes part like a modifier. A modifier's alpha is
  multiplied by its strength first.
- The blur radius and the double vision are the highest value over the active modifiers.

The game also keeps the highest motion blur, which has no visible effect. The radial blur of
the strongest modifier wins with its whole shape: ramps, start points, and centre. The
modifier with the strictly largest depth of field strength replaces the base strength,
distance, range, and code, with no blend
([depth of field](post-effects.md#depth-of-field)).

## Blur effects

An animatable modifier's curves are read at `t = elapsed / duration`, clamped to 0 to 1, where
the duration is the second `DNAM` float. A modifier whose `DNAM` animatable value is 0 keeps
the first key of each curve, ignores `t`, and runs until something removes it
([sampling](../formats/image-spaces.md#sampling)). The clock stops while a menu that pauses
the game is open, the console included. The key times in every curve use the same 0 to 1 range.
The modifier's strength multiplies the radial strength, the blur radius, the double vision,
the depth of field strength, and the fade and tint alpha. It does not multiply the radial
ramps and start points, the centre, or the motion blur.

```mermaid
flowchart TD
    A[Active modifiers] --> B[Read each curve at t]
    B --> C[Blur radius: highest, clamped 0 to 7]
    B --> D[Motion blur: highest, never drawn]
    B --> E[Radial blur: the modifier with the highest strength gives all its values]
    E --> F{Strength above 0 and the radial blur option on?}
    F -- yes --> G[Radial taps per pixel]
    F -- no --> H[No radial blur]
```

- **Radial blur.** Each frame the active radial blur with the highest strength wins and gives
  all its values: strength, ramps, start points, and centre. A blur with the same strength as the
  one already chosen does not replace it. Besides the modifiers, two other sources enter this
  contest: a console command's global radial blur, and the kill cam's own blur, which always
  enters with strength 0 ([the zoom byte](../formats/camera-records.md#the-zoom-byte)). The
  centre of a modifier's blur is the `DNAM` centre, 0.5 and 0.5 (the screen centre) in the
  vanilla records. With the use-target flag the `DNAM` centre is ignored. The centre is the
  screen position of the centre of the target model's world bounds, projected each frame
  through the world camera (0 at the left and top, 1 at the right and bottom), and each axis is
  clamped to 0 to 1. When that point is behind the camera, x snaps to 1 (or to 0 if it was at or
  past the left edge) and y stays clamped. When there is no target, the centre is 0.5, 0.5. Only
  three game events give a target:
  - The player being hit by an attacker that is not the player starts the fixed modifier
    `GetHit` (0x162) at strength 1.5, a built-in setting, with no damage threshold. An
    unblocked hit targets the attacker. A blocked hit, any share blocked above 0, starts it
    with no target. An NPC victim never starts it.
  - A "HitShader" text key in a NIF controller sequence (embedded model animation), on any
    reference: actor, activator, static, projectile, or explosion. The key is matched on its
    first 15 characters, `Enum: HitShader`, in any case, and carries no argument. It starts
    `GetHit` with the reference as the target, at
    `0.1 + 4.9 × (1 − d / fImpactShaderMaxDistance)` for a player distance `d` up to
    `fImpactShaderMaxDistance` (5000), and not at all beyond. Example: `d` = 1000 gives 4.02.
  - An explosion that affects the player starts its own modifier, targeting the explosion, at
    `1 − (d / radius)²` with its scaled image space radius
    ([explosion effects](../combat/explosion-effects.md#the-explosions-own-image-space)), or 1 when
    that radius is 0 or less. The
    centre is the centre of the explosion model's world bounds, with the children merged in.

  Neither `GetHit` source starts while VATS runs, or on a reference with no 3D. Magic effects,
  Papyrus `Apply` and `ApplyCrossFade`, and the game's fixed modifiers give none. So Whirlwind
  Sprint's `MAGShoutSprint03` blurs about the screen centre. For a pixel at distance `d` from
  the centre, in screen units with no aspect correction:
  - `up = strength × (1 − 1 / (1 + rampUp × (d − start)))` when `d > start`, else 0;
  - `down = strength × (1 − 1 / (1 + rampDown × (d − downStart)))` when `d > downStart`,
    else 0;
  - `amount = max(up − down, 0)`; the step is the unit vector toward the centre times
    `amount / N`.

  The pixel averages taps at `k × step` for `k` from `−N` to `N`, all with the same weight.
  The radial blur quality option picks `N` = 2, 6, or 10: 5, 13, or 21 taps. So the last tap is
  `amount` away at every quality; more taps only make the streak smoother. The ramps are
  rates: a larger value reaches full strength sooner.
- **Full-screen blur.** The radius is the highest of the modifiers' curve values times their
  instance strengths, clamped to 0 to 7; the image space adds nothing. `n`, the radius rounded
  up to 1 to 7, picks a kernel of 3, 5, 7, up to 15 taps, on a quarter-size copy. Between whole
  radii the weights blend: each tap takes `w(n-1) + (w(n) - w(n-1)) x (radius - n + 1)`, where
  `w(k)` is the row for `k` and is 0 outside its taps. Example: radius 2.3 takes 70 % of the
  5-tap row and 30 % of the 7-tap row. Below a radius of 1 the 3-tap row blurs, and the blurred
  picture is mixed over the sharp one with the radius as weight. From 1 up it replaces the sharp
  picture. While some camera change holds, the kernel has at least 5 taps; the trigger is not
  known.
- **Motion blur.** The game keeps the highest `NAM4` value over the active modifiers each
  frame, not scaled by the instance strength. No rendering step reads it, so it gives no
  visible blur, with a still or a moving camera.

Worked example, Whirlwind Sprint (`MAGShoutSprint03`, 3 s). The radial strength goes from 0
to 0.9 at `t` = 0.02, to 0.6 at 0.13, and to 0 at 0.4. The ramp up falls from 0.2 to 0.1,
the start is 0.1, and there is no ramp down. The blur radius peaks at 2.0 at `t` = 0.04 and
is 0 by 0.46. At 0.06 s (`t` = 0.02), a pixel at the screen corner (`d` ≈ 0.71) gets
`up = 0.9 × (1 − 1 / (1 + 0.2 × 0.61)) ≈ 0.098`, so its taps reach 0.098 screen units to each
side: a strong streak. With 5 taps they lie 0.049 apart, with 21 taps 0.0098.

The VATS modifier (`VATSImod`) holds a radial strength of 0.125, a ramp up of 0.1, a start of 0.1, a
motion blur of 0.25, and a depth of field of strength 0.5 with the use-target flag on the far side
only. Its winning record, in `Update.esm`, is not animatable, so these values hold until the
modifier is removed. With no target its depth of field mixes half of the blurred copy into every
pixel, the centre and the sky included. Its blur radius is 0, so it draws no full-screen blur.

## Bloom and light scales

- **Bloom.** It needs colour above 1, so it runs only in a float target. The game takes the part
  above the
  bloom threshold of a quarter-size copy and multiplies it by the bloom scale in that bright
  pass. It blurs the result across and down with `2n + 1` taps for a radius `n` of 1 to 7, and
  adds it in the tone map pass, after the curve ([HDR tone mapping](#hdr-tone-mapping)). One radius
  step is 4 screen pixels at any screen size ([the game's chain](image-space-chain.md#bloom)).
- **Sunlight and sky scale.** The CK wiki calls both "non-imagespace". They apply with either
  target. The sun colour is multiplied by the sunlight scale; vanilla values are 2 to 2.7.
  The sky scale is added, not multiplied: the dome draws its weather colours times the scene
  scale 1/1.2 ([output clamp](surface-shading.md#output-clamp)), plus 1/1.2 times
  the sky scale, and the clouds add the same lift to their colour. Vanilla sky scales are
  small, such as 0.235 by day and 0.02 at night in clear weather, so the lift is a slight
  even brightening.

## Triggers

| Source | Strength |
| --- | --- |
| A cast by the player, at the [spell-fire event](../magic/held-spells.md#what-each-hit-sends) | 1, from the image-space modifier of the spell's `MGEF` |
| An explosion that targets the player | 1 − (d / r)², d the distance to the player and r the `EXPL` image-space radius, scaled as the [damage radius](../combat/explosion-effects.md#radius) is; a zero radius plays at 1. A close blast also swaps in a fixed modifier at 1 ([explosion effects](../combat/explosion-effects.md)) |
| `ImageSpaceModifier.Apply(float afStrength = 1.0)` or `PopTo(ImageSpaceModifier, float)` | The script's strength, clamped to 0 to 1 |
| `ImageSpaceModifier.ApplyCrossFade(float afFadeDuration = 1.0)` | Rises from 0 to 1 over the fade time, held until `Remove` or the global `RemoveCrossFade(float afFadeDuration = 1.0)`, which falls back to 0 over its own fade time |

A spell hit starts no modifier, also when it hits the player, and neither does a cast by another
actor.

The main menu and loading screen scenes do not use the world's image space. They draw through the
`LSIS` default object's image space ([loading screens](../ui/loading-screens.md)).

## Low health

The share is the player's health over its maximum. The game
reads it each time the health changes.

- At or below `fPlayerHealthHeartbeatSlow` (0.2) the default object `IMLH` (`LowHealthImod`)
  pulses: the first pulse starts at once, then one every `fLowHealthIModInterval` (2 s). Each
  pulse is a new one-shot start. Its strength runs in a straight line from
  `fLowHealthIModStrengthMin` (0.8) at a share of 0.2 to `fLowHealthIModStrengthMax` (1.5) at
  `fPlayerHealthHeartbeatFast` (0.1), and stays 1.5 below that, even at 0.
- Above 0.2 no new pulse starts; a running one plays to its end.
- The heartbeat sound `HSSD` plays from above 0.1 up to 0.2, and `HFSD` above 0 up to 0.1. A
  change between the two stops the old one at once and starts the new one at full volume.
  Leaving both bands, by healing or by death, fades the sound out over
  `iPlayerHealthHeartbeatFadeMS` (1,000 ms). A heartbeat that ended starts again on the next
  health change in its band.

Loading a save stops the heartbeat at once, and starting a new game fades it out; both make
the cues read the health afresh. The maximum leaves out temporary modifiers, so a
fortify-health effect does not change when the cues start.
