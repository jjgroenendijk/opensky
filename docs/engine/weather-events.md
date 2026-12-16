---
type: Subsystem
title: Weather events
description: The sounds, thunder, lightning flash, sky statics, and visual effect a weather
  brings, and how each fades in a transition.
tags: [engine, weather, sound, thunder, sky]
---

# Weather events

A [weather](weather.md) brings more than colours and fog. It plays sounds, rolls thunder with a
lightning flash, shows sky statics, and can play a visual effect at the camera. Each one follows
the weather transition. The record fields are on [weather records](../formats/weather.md).
Below, `p` is the transition progress from 0 to 1 ([transitions](weather.md#transitions)).

## Weather sounds

Each `SNAM` entry of a weather plays while the [sky mode](sky-modes.md) is sky dome or full sky.
A precipitation entry (type 1) is skipped when precipitation is turned off in the game's
settings. Let `p` be the transition progress from 0 to 1. The new weather is in one slot, the old
weather in the other.

| Type | New weather volume | Old weather volume |
| --- | --- | --- |
| 0 default, 2 wind | `p` | `1 - p` |
| 1 precipitation | 0 while `p < b`, then `(p - b) / (1 - b)` | `1 - p / e` while `p < e`, then 0 |
| 3 thunder | as precipitation, `DATA` byte 8 for `b` | as precipitation, `DATA` byte 9 for `e` |

For precipitation, `b` is the new weather's `DATA` byte 6 / 255.25, and `e` is the old weather's
`DATA` byte 7 / 255.25 + 0.001. For thunder, `b` = byte 8 / 255.25 and `e` = byte 9 / 255.25 +
0.001 in the same way. When both weathers list the same sound, the louder share drives it.

A sound that ends is started again, at most once a second, except thunder. The volume is set
again when it changes by more than 0.01. All weather sounds stop and start again when the sky
mode changes. A weather's sounds stop when it leaves both slots.

Example: rain fades in with `DATA` byte 6 = 128, so `b` is about 0.5. At `p` = 0.75 the rain
plays at (0.75 - 0.5) / 0.5 = 0.5.

## Thunder and lightning

Each thunder entry of the sky's current sound list rolls on its own, about every 30 ms of real
time. An entry does not roll while its own sound plays. The chance of a roll is
`1 / (DATA byte 10 of that entry's weather × N)`, where `N` counts the thunder entries of both the
new and the old weather. A `DATA` byte 10 of 0 would divide by zero. A hit plays that entry's sound
when its volume from the table above is above 0.0001. The game does not pick among the entries;
the sound descriptor picks the file as for any sound. Thunder is a sound with no position: vanilla
thunder uses the `SOMStereo` output model.

A hit also starts a lightning flash at strength 1, whatever the volume. The strength then falls as
`1 - t / fWeatherFlashDuration`, a straight line to 0 after 0.25 s. Another entry can strike while
a flash fades and set it back to 1. A change of sky mode sets the flash to 0.

The flash adds one grey amount `a = min(k × flash, 1)` to the red, green, and blue of a colour.
While `a > 0`, each channel is then clamped to between 0 and the current weather's lightning
colour (`DATA` bytes 12 to 14 / 255). So a channel above the cap is pulled down to it: a base of
0.6 with a lightning channel of 0.5 gives 0.5. Without a flash the clamp is the usual 0 to 1. The
lightning colour itself is never added.

| Colour | `k` | During a transition |
| --- | --- | --- |
| Sunlight | `fWeatherFlashDirectional` (1.0) | no flash |
| Ambient | `fWeatherFlashAmbient` (0.3) | no flash |
| Region emittance | 1.0 | flash |
| First cloud layer only | 1.0 | no flash |

The three settings are built-in game settings; `Skyrim.esm` sets none of them.

## Sky statics

When the weathers are set up, each `STAT` in any weather's `TNAM` list becomes a sky static. A
placed reference of such a static is joined to the sky when its 3D loads. Its emittance colour
follows the live sky statics colour (`NAM0` component 13). Its fade is
`(1 - p) × old + p × new`, where `old` and `new` are 1 when that weather lists the static and 0
when not, and `old` is 0 with no outgoing weather. Below 0.01 the reference is hidden. The fade is
updated every frame of a transition and once on any weather change, not otherwise. While both
weathers are set, the material alpha is written only for a fade strictly between 0 and 1, while
the hidden flag is always set. So after a transition a static keeps its last in-between alpha,
such as 0.98; a newly loaded reference or a weather set directly gets the exact value. 87 of the
108 weathers in the load order have `TNAM`.

The reference stays where it was placed. It draws in the normal scene, with depth, fog, and
lighting like any other object, and does not follow the camera. The fade sets the material alpha
of every shape in the model; below 1 the shapes draw in the blended pass. The emittance colour
is the live sky statics colour, so during a transition it is the time-of-day blend of both
weathers. It reaches only shapes whose shader has the external-emittance flag. On those it
replaces the material's own emissive colour, which is added to the light sum and multiplied by
the texture colour. Other shapes are unchanged.

OpenSky fades a sky static with its screen-door dissolve, the pattern it uses for every fade,
not with alpha blending.

## Weather visual effect

A weather's `NNAM` is a visual effect played on the player and attached to the sky's weather
node. It runs only in the full sky mode. When a new weather starts, the running effect becomes
the old one. The new effect starts once `p` reaches the new weather's `DATA` byte 15 / 255. The
old effect stops once `p` reaches the old weather's `DATA` byte 16 / 255, or at once when there
is no old weather. All 108 weathers have `NNAM`, but only 3 name an effect: `SkyrimOvercastSnow`,
`SkyrimMQ206weather`, and `DLC02VolcanicAshStorm01`. The others hold a null FormID.

Only the `RFCT` art plays; its effect shader is never applied for a weather. The effect has no
end time. The weather node moves to the camera position every frame, with no rotation, so the art
follows the camera, not the player's body. `RFCT` flag 0x04 makes the art turn with the camera;
without it the art keeps world orientation. Flags 0x01 and 0x02 are ignored.

To stop, the game sends the `StopEffect` event to the art's animation graph. When the graph
handles it, the art stays up to 3 s more and is then removed; otherwise it is removed at once.

OpenSky removes the old art at once; it does not send `StopEffect` or wait the 3 s.
With no transition the old art stops and the new art starts in the same frame, because `p` is
already 1. When a new transition starts while an older old effect still runs, that one is
removed at once.

OpenSky removes the old art at once; it does not send `StopEffect` or wait the 3 s.
