---
type: File Format
title: Image space records
description: Skyrim SE IMGS image spaces and IMAD image-space adapters with their keyframe channels.
tags: [format, plugin, rendering]
---

# Image space records

`IMGS` holds the post-process settings of a place or a weather: HDR, color grading, tint,
and depth of field. `IMAD` animates those settings over time, for example the flash of a
spell hit.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## IMGS

| Field | Size | Meaning |
| --- | --- | --- |
| `ENAM` | 56 | Older 14-float block, below |
| `HNAM` | 36 | HDR: eye-adapt speed, bloom blur radius, bloom threshold, bloom scale, receive-bloom threshold, white, sunlight scale, sky scale, eye-adapt strength |
| `CNAM` | 12 | Cinematic: saturation, brightness, contrast |
| `TNAM` | 16 | Tint: amount, then RGB |
| `DNAM` | 12 or 16 | Depth of field: strength, distance, range; the 16-byte form adds 2 unnamed bytes and a uint16 sky blur radius |

`ENAM` sets the same values as the newer fields: floats 0 to 3 are eye-adapt speed, bloom blur
radius, bloom threshold, and bloom scale; float 4 sets both the receive-bloom threshold and white;
float 5 is sunlight scale, float 6 sky scale, floats 7 to 9 the `CNAM` values, and floats 10 to 13
the `TNAM` values. Eye-adapt strength and depth of field keep their values. A later `HNAM`,
`CNAM`, or `TNAM` overrides it. Two vanilla records carry `ENAM`. OpenSky
reads `ENAM` in the same way.

505 records: `DNAM` is 12 or 16 bytes.

### Depth of field

The uint16 at offset 14 is the high half of a little-endian float32, and the 2 bytes before
it are its low half. The float is `2 + 4n` for a code `n` from 0 to 15, which matches the 16
values xEdit lists. The game reads the float's value as an integer of bits:

| Bits | Meaning |
| --- | --- |
| 0-1 | Sides: 0 both, 1 near only, 2 far only, 3 none |
| 2 | Keep the sky sharp: the Creation Kit's "No Sky" box |
| 3-6 | Blur radius, 0 to 7; 0 means 3 |
| 7 | Focus on the view centre |

So `n / 2` is the "Blur Radius" and an odd `n` is "No Sky". Sides value 2, far only, also picks
the far-only "distant" composite, which ignores bit 0 ([post
effects](../rendering/post-effects.md#the-games-blur)). When image spaces blend, the code does
not blend in a straight line: bits 0 to 2 and 7 up are ORed, and bits 3 to 6 are a weighted sum
cut to a whole number at each step. Example: 16736 is the float 14,
so `n` is 3: radius 1, No Sky. Every `2 + 4n` value has 2 in its two low bits, so every
vanilla code blurs only past the focus distance. The radius matters only on the game's
second blur path; its usual path ignores it
([post effects](../rendering/post-effects.md#the-games-blur)).

The install uses the codes 16384 (2.0, `n` 0), 16576 (6.0, `n` 1), 16736, 16784, 16816,
16848, 16880, 16904, 16920, 16936, 16952, 16968, 16984, and 17000 (58.0, `n` 14). 19 records
have the 12-byte form without the code; what the game uses for them is not known. The Creation
Kit wiki names both boxes but not their bits ([ImageSpace](https://ck.uesp.net/wiki/ImageSpace)).

## IMAD header

`DNAM` is 244 bytes in all 264 records.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | uint32 | Animatable |
| 4 | float | Duration |
| 8 | 34 uint32 | Keyframe counts of the 17 HDR channels, multiply then add |
| 144 | 8 uint32 | Counts of the 4 cinematic channels, multiply then add |
| 176 | uint32 | Tint count |
| 180 | 5 uint32 | Counts: blur radius, double vision, radial blur strength, ramp up, start |
| 200 | uint32 | Radial blur uses target; only the first byte counts, see below |
| 204 | 2 floats | Radial blur center |
| 212 | 3 uint32 | Counts: DoF strength, distance, range |
| 224 | uint8 | DoF uses target, see below |
| 225 | uint8 | DoF flags, used as the depth of field code: 0x01 front, 0x02 back, 0x04 no sky |
| 226 | 2 bytes | Unused |
| 228 | 4 uint32 | Counts: radial blur ramp down, down start, fade, motion blur |

With radial blur uses target 0, the blur centre is the record's centre X and Y. With 1, the
record's centre is ignored. The centre is the screen position of the centre of the target model's
world bounds, recomputed each frame, with each axis clamped to 0 to 1 and x snapped to an edge
when the point is behind the camera. It is the middle of the screen (0.5, 0.5) when the instance
has no target, which is always the case for magic effects and Papyrus `Apply`. 84 vanilla records
have 1.

With DoF uses target and a target, the straight-line distance in game units from the world
camera to the centre of the target's world bounds replaces both the DoF distance (`XNAM`) and the
DoF range (`YNAM`). With no target the distance is 0 and the range 1. The strength keeps its
curve value. The instance strength scales only the DoF strength, never the distance or the range.
Among the running modifiers the one with the largest scaled DoF strength wins, and it gives its
distance, range, and mode byte unchanged.

Byte 224 does not turn on the focus on the view centre. Bit 7 of the frame's code does, and it
comes from the image space's code or from a winning modifier's byte 225. The choice each frame:

1. Each running modifier offers its depth of field strength times its instance strength. One
   strictly larger than the best so far replaces the strength, distance, range, and flags; on a
   tie the first stays.
2. When no modifier offered a strength above 0, the image space's own four values and its code
   apply.
3. Otherwise the winning modifier's values apply whole, even when its strength is below the
   image space's. Its code is just byte 225, so the blur radius bits are 0 and the default
   radius 3 applies; the image space's radius and bit 7 are dropped.

## IMAD channels

Each channel field is a run of keyframes: time then value, 8 bytes each. `TNAM` (tint) and
`NAM3` (fade) hold 20-byte color keyframes: time then RGBA floats.

| Signatures | Channel |
| --- | --- |
| `BNAM`, `VNAM`, `RNAM`, `SNAM`, `UNAM`, `NAM1`, `NAM2` | Blur radius, double vision, radial blur strength, ramp up, start, ramp down, down start |
| `WNAM`, `XNAM`, `YNAM` | DoF strength, distance, range |
| `NAM4` | Motion blur strength |
| byte `0x00`-`0x10` then `IAD` | HDR channel 0-16, multiply |
| byte `0x40`-`0x50` then `IAD` | HDR channel 0-16, add |
| byte `0x11`-`0x14` then `IAD` | Cinematic channel 0-3, multiply |
| byte `0x51`-`0x54` then `IAD` | Cinematic channel 0-3, add |

The first byte of the counter signatures is often not printable. A channel whose keyframe
count differs from the header is tallied.

## Resolution

The baseline image space comes from the place the camera is in:

- A camera under water keeps the cell's or the weather's image space. The water type's
  `WATR` `INAM` image space, which the
  [Creation Kit](https://ck.uesp.net/wiki/WaterType#imagespace-modifier) describes as
  "applied when the player is under the water", gives only its depth of field
  ([water](../rendering/water.md#under-the-water)).
- An interior cell uses its own `XCIM` image space. A cell without one is neutral.
- An exterior uses `WTHR IMSP`: four image spaces, one per time of day (sunrise, day,
  sunset, night). OpenSky blends them by the time-of-day weights the sky colors use, and
  then by the weight of each weather in a weather transition.

Every link resolves relative to the plugin that holds the weather or the cell. The blend is
a weighted sum of each numeric field. A slot that names nothing counts as neutral, so a
weather that leaves one slot empty fades toward neutral at that time of day.

The game blends the same way. It uses the [time-of-day weights](../engine/weather.md#time-of-day-blend)
of the sky colours, times the transition share of each weather: the outgoing weather's slots
take `1 - share` of the same weights. Every numeric field is a plain weighted sum, the
`HNAM` values, saturation, brightness, and contrast included. The tint amount and the tint
colour are summed apart, so a strong grey night tint and a weak orange dusk tint mix into a
tint of middle strength and a mixed colour. An interior takes its image space with no hour
blend.

## Sampling

An `IMAD` channel is sampled linearly between its two nearest keys and is clamped to the
first and last key outside them. Keys need not be sorted.

The animatable flag (`DNAM` offset 0) decides whether the modifier moves along its curves. An
animatable modifier reads each curve at `t = elapsed / duration`, clamped to 0 to 1, and its
instance ends once the elapsed time passes the duration. A modifier that is not animatable
loads only the first key of each curve: its values stay constant, the duration does nothing,
and the instance runs until something removes it. The install has 80 such records, among them
`VATSImod` and `ISMExterior`. The elapsed time grows by the frame time only while no menu that
pauses the game is open, and the console is such a menu. The start time is set on the first
frame the instance applies. A duration under 0.1 s plays for 0.1 s, so a zero duration still
shows one frame.

Byte 225 is the depth of field code itself, with the same bit meanings as the `IMGS` code. Its
low two bits pick the sides: 0 blurs both sides of the focus distance, 1 (front) only the near
side, 2 (back) only the far side, and 3 (front and back) nothing.

A multiply channel scales the baseline value and an add channel adds to it. A strength
between 0 and 1 weighs both: multiply by `1 + (m - 1) * s`, then add `a * s`. Several
modifiers apply in start order. A one-shot start, which magic effects use, does
nothing while the same modifier runs: it neither restarts it nor stacks a second one.
