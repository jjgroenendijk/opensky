---
type: Subsystem
title: Celestial sky
description: The sun path and its light, the moons and their phases, the turning stars, and the
  aurora, with the settings and records they read and where OpenSky guesses.
tags: [engine, rendering, sky, weather]
---

# Celestial sky

Outdoors, with weather active, the sky draws the sun, its glare, Masser and Secunda, the stars,
and the aurora. The same sun path sets the direction of the sunlight and the shadows. Interiors
and frames without weather keep the fixed camera sun.

Sources:

- UESP "Skyrim Mod:Mod File Format/CLMT"
  (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CLMT>): the sun and glare textures
  (`FNAM`, `GNAM`), the night sky model (`MODL`, always `Sky\Stars.nif`), and `TNAM`, whose last
  byte holds the phase length in days (mask `0x3F`) and the Masser (`0x40`) and Secunda (`0x80`)
  flags.
- UESP "Skyrim Mod:Mod File Format/WTHR"
  (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/WTHR>): the aurora model (`MODL`), the
  sun glare amount in `DATA`, and the `DATA` flag `0x10`, "Always Visible".
- The Creation Kit settings list (<https://ck.uesp.net/wiki/Category:Settings>): the names and
  default values of the settings below. It does not say what they mean.

`SkyrimClimate` in `Skyrim.esm` has sunrise 05:30 to 10:00, sunset 16:00 to 20:30, a moons byte
of `0xC3` (a 3-day phase, both moons), `Sky\Sun.dds`, `Sky\SunGlare.dds`, and `Sky\Stars.nif`.
The `_A` weathers, such as `SkyrimClear_A`, carry an aurora model.

## Settings

| Setting | `Skyrim.esm` | Used as |
| --- | --- | --- |
| `fSunXExtreme` | 400 | East-west reach and midday height of the sun's path, in sky units |
| `fSunYExtreme` | 40 | The path's offset to the north |
| `fSunZExtreme` | -150 | The fixed height of the light's source, negated |
| `fSunDirXExtreme` | 200 | East-west reach of the light's source |
| `fSunAlphaTransTime` | 0.5 | Game hours the sun disc fades in and out, centred on the horizon hours |
| `fSunMinimumGlareScale` | 0.25 | Lowest glare size; the weather's `DATA` sun glare raises it |
| `iMasserSize`, `iSecundaSize` | 90, 40 | Half the moon card's width, in sky units; the card stands 512 units out |
| `fMasserAngleFadeStart`, `...End` | 35, 20 | Degrees of height along the moon's path where it starts and ends fading; Secunda's are the same |
| `fMasserSpeed`, `fSecundaSpeed` | 0.25, 0.3 (CK default) | Times 60: degrees the moon moves along its path per game hour |
| `fMasserZOffset`, `fSecundaZOffset` | 35, 50 (CK default) | Degrees the moon's path tilts east |
| `fStarsRotateDays` | 1.0027 | Days for one turn of the stars |
| `fStarsRotateXAxis`, `Y`, `Z` | -0.09, 0.35, 1 | The axis the stars turn about |
| `fAuroraFadeInStart`, `fAutoraFadeIn` | 19, 20 | Hours the aurora fades in |
| `fAuroraFadeOutStart`, `fAutoraFadeOut` | 5 (CK default), 6 | Hours the aurora fades out |
| `fWeatherTransAccel` | 16 | See [weather scripts](weather.md#scripts) |

Two settings are spelled "Autora" in the game.

## Sizes

The sky objects are cards around the eye. Each size is a half width, so a card is twice as
wide:

| Object | Half width | Distance |
| --- | --- | --- |
| Moon | `iMasserSize` 90 or `iSecundaSize` 40 | 512 |
| Sun disc | 425, from the weather section's INI setting for the sun's size | The sun path, about 402 at noon and at the horizon, 285 halfway |
| Sun glare | 600, from the weather section's INI setting, times the sun's visibility `v` (0.25 to 1) | The same |
| Sky dome | A mesh, `Meshes\Sky\Atmosphere.nif`, radius about 498, top at height 270 | |

So Masser covers about 19.9 degrees of the sky and Secunda about 8.9 degrees. The built-in
moon size is 94, but `Skyrim.esm` sets 90 and 40.

The sun's visibility `v` comes from a GPU occlusion query on a card 0.04 times the disc's size.
The query gives `r`, the share of that card that is hidden, and the target is `(1 - r)^2`. When
`r` is 1 or more, or the target is below `fSunMinimumGlareScale` (0.25), `v` falls by 4 per
second; the step that would take it below 0.25 sets it to 0 at once, which hides the glare. A
target below `v` otherwise is taken at once, and a target above it is reached at 4 per second.
The rate 4 is built into the game. `v` scales the glare card only. The test never hides the
disc. OpenSky draws the test card after the opaque world and counts its samples twice, once
with no depth test and once with it; the glare reads the counts one frame later.
`openskycli game state time` shows `sky.sunVisibility` and `sky.sunGlare`.

## The sun path

Behaviour described from a clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-11-06
(only the behaviour was reported, no code). With `t` the game hour, `R` and `S` the middles
of the climate's sunrise and sunset windows, and `h` half of `fSunAlphaTransTime`:

```text
start = R - h, end = S + h, day = end - start
day:   s = 1 - 2 (t - start) / day                 (1 east, 0 overhead, -1 west)
night: s = 2 (hours since end) / (24 - day) - 1     (runs back from west to east)
disc  = (fSunXExtreme * s, fSunYExtreme, |fSunXExtreme| - |fSunXExtreme * s|)
light source = (disc.x * D / X, fSunYExtreme * D / X, -fSunZExtreme)
```

`X` is `fSunXExtreme` and `D` is `fSunDirXExtreme`, so with `Skyrim.esm` the source is
`(x / 2, 20, 150)`. The disc moves on a triangle, not a circle: it climbs in a straight
line from the east horizon to overhead at the middle of the day and falls to the west. By
night it runs back east above the horizon, hidden by its alpha: 0 outside `start` to `end`,
rising to 1 over `fSunAlphaTransTime` from `start`, and falling to 0 at `end`. The light
keeps a fixed height, so it never comes from lower than about 37 degrees, and by night it
swings back east with the disc. OpenSky still keeps the light above 10 degrees for settings
that would put it lower.

The reference game agrees: the sun rose at azimuth 80 to 84 and set at 276 to 281, north of
east and west, as `atan(40 / 400)` predicts (observed 2026-11-05). `GetSunPositionX/Y/Z` and
the sun gaze of `OnPlayerBowShot` read the same sun direction.

## Moons

Each moon shows when the climate's flag is set. The texture is
`textures\sky\<moon>_<phase>.dds`, for example `masser_three_wan.dds`.

### Path

A moon moves on a circle tilted east by its z offset. With `z` the offset and `a` the angle along
the path, its direction is `(sin z, cos z cos a, cos z sin a)`, with +X east, +Y north, and +Z
up. So Masser rises at azimuth 35 (north of east), is highest due east at 55 degrees, and sets at
azimuth 145. Secunda's path is lower: 40 degrees at most.

The game keeps the angle as a running value. It is not in the save.

- A moon is made when the sky takes a climate that shows it and no such moon exists yet. It is
  removed when the climate does not show it. The sky itself lasts for the whole program run, so
  a save load or a cell change does not make a new moon.
- A new moon starts at 90 degrees with a last hour of 0.
- Each sky update: `delta = hour of day - last hour`, plus 24 when negative. Then
  `a += speed * 60 degrees * delta`, wrapped into 0 to 360.
- Only the hour of day counts. A jump of whole days adds nothing, and a jump back in time counts
  as a jump forward.
- The moons do not update while the player is in an interior. On the way out the hour
  difference is applied in one step.

So after the first update a moon stands at `speed * 60 * hour + 90` degrees. Masser (speed
0.25) moves 15 degrees an hour, a full turn a day, so it is highest at every midnight whatever
happens. Secunda (0.3) moves 18 degrees an hour, 432 degrees a day, so it comes up 4 hours
earlier each day. A skipped day costs Secunda 72 degrees.

Example: the game starts and loads a save at 20:00. Secunda stands at
`0.3 * 60 * 20 + 90 = 450`, so 90 degrees: at its top. The player waits 24 hours. The hour of
day is 20:00 again, so the delta is 0 and Secunda is still at its top. A player who watched the
whole day pass sees it 72 degrees further.

The reference game showed the steady motion through the bridge's `sky` state on 2026-11-05:
over four game days in 2-hour steps, the angle grew by exactly 30 and 36 degrees per step, and
the east part of each direction stayed at 0.574 and 0.766.

### Phase

The phase index is `(whole days passed mod (8 * phase length)) / phase length`, with integer
division, in the order full, three waning, half waning, one waning, new, one waxing, half
waxing, three waxing. Day 0 of the game clock is a full moon. A phase length of 0 never
changes. The reference game agreed on days 25, 30, and 33 (full, half waning, one waning, with
a phase length of 3).

The game checks the index when the whole-day count passes the day of the last check, and on
every sky update while a save loads. A new index does not show at once:

```mermaid
stateDiagram-v2
    [*] --> Shown
    Shown --> Pending: day check finds a new index
    Pending --> Shown: moon alpha is 0 and its mask alpha is 0
    Shown --> Shown: new index during a save load, or the sky<br/>turns from interior to exterior (swap at once)
    Pending --> Pending: a check during a save load or on the way out<br/>of an interior finds the same index
```

- The moon alpha is the fade below. It is 0 at a path angle of at most the fade end (20
  degrees), at 180 minus the fade end or more, and below the horizon.
- The mask is the shadow card that hides the stars behind the moon. Its alpha follows the
  same ramp shifted half a degree lower, from 19.5 to 20 degrees, and is at most the star
  alpha [likely].
- So the texture changes at a path angle of at most 19.5 or at least 160.5 degrees. In the
  half degree between 19.5 and 20, and between 160 and 160.5, it changes only while the stars
  are hidden, which is by day.
- "A new index" means an index other than the one the moon shows or already waits for. So a
  load or a trip into an interior does not show a waiting phase early.

The reference game showed this through the bridge's `sky` state on 2026-11-30, in Riverwood
with the phase length of 3:

- A save loaded at 8.33 put Masser at 215.02 and Secunda at 240.02 degrees, as
  `speed * 60 * hour + 90` gives. A jump of 3 hours and a load of the same save in the same
  run put Secunda at 312.02: the load kept the running angle and added 21 hours.
- Day 27 started while Masser stood at 94 degrees. Masser kept its full texture, so the new
  phase waited. It still waited after a trip into the Sleeping Giant Inn and back, and after a
  save and a load of that save. Secunda, below its fade end, showed three waning at once.

### In OpenSky

OpenSky keeps the same running angle and shown phase for each moon, for the whole run of the
app. A load, a new game, and the way out of an interior show a phase they find new at once. "Stars
hidden" means the weather's star colour is black. A render without a running game, such as an
offscreen frame, places the moons as on the first update of a new sky.
`openskycli game state time` shows each moon's `pathDegrees` and `phase` under `sky.moons`.

### Fade

A moon fades by its angle along its own tilted path: hidden below the fade end (20 degrees),
full above the fade start (35 degrees), linear in between, and the same on the way down to
180 degrees less the fade end. Its height above the horizon is
lower, because the path tilts. This was measured in the Windows reference game on 2026-11-05
through the bridge's `sky` state (`.logs/issue-1678/`, local only):

| Moon | Elevation | Path height | Alpha in the game | Rule |
| --- | --- | --- | --- | --- |
| Masser (tilt 35) | 18.3 | 22.6 | 0.173 | 0.17 |
| Masser | 24.3 | 30.2 | 0.674 | 0.68 |
| Secunda (tilt 50) | 17.0 | 27.0 | 0.475 | 0.47 |

The fade does not depend on the sun. A moon high on its path shows by day: Secunda stood at
full alpha at 17:00 in clear weather. Day moons look faint because of their colour, below.

## Stars and aurora

The stars are the climate's night sky model. They turn about the star axis, the normalised
(`fStarsRotateXAxis`, `Y`, `Z`), by the angle `2 pi x fmod(days + hour / 24, fStarsRotateDays) /
fStarsRotateDays`. So a star on the east horizon climbs. Their colour is the weather's stars
colour (`NAM0` index 6), blended by the hour and the weather change. It is black by day in the
vanilla weathers, and a black colour hides the stars.

The game shades a star pixel this way:

- `rgb = (texture rgb x stars colour + 0.8333 x sky scale) x 1.5`, with the sky scale of the
  image space.
- `alpha = texture alpha x time fade x height fade`.
- The blend adds: source alpha, one.
- The vertex colour and the vertex alpha of the stars model are not used.

The height fade is `saturate((vertex height - eye height) / 17)`. The stars model has a radius of
16, so this is about `0.94 x sin(elevation)`: 0 at the horizon, 0.47 at 30 degrees, and 0.94
straight up.

The time fade uses the climate's sunrise and sunset windows and a widening `E` of 0.5 hours, an
INI default:

- It is 1 until the sunrise begin minus `E`, then falls in a straight line to 0 at the middle
  between that point and the sunrise end.
- It stays 0 through the day, until the middle between the sunset begin and the sunset end plus
  `E` (at most 23.99).
- It then rises in a straight line to 1 at the sunset end plus `E`.

Clouds, the sun's place, and cloud cover do not change it. The stars look faint at night because
the height fade halves every star below 30 degrees, most of the texture alpha is low, the night
cloud layers of `SkyrimClear` have alpha 1 and draw over the stars, and the night image space
(`ISSkyrimClearNIGHT`: tint 0.8 toward (0.51, 0.53, 0.52), saturation 1.4, brightness 1.25,
contrast 1.5) works on them. Its sky scale is only 0.02.

Each weather of the blend that has an aurora model draws it, faded by its blend weight and by the
hour: in from 19:00 to 20:00, out from 05:00 to 06:00. "Always Visible" (`DATA` flag `0x10`)
keeps it at full strength by day. Two weathers with the same model add their weights. For
"Follows Sun Position" (`0x20`), OpenSky turns the model about the up axis by the sun's bearing
from east; that reading of the flag is a guess. `DLC1Eclipse` is the vanilla weather with it.

## The game's sky dome

The game draws the sky as a fixed mesh, `Meshes\Sky\Atmosphere.nif`. The weather colours
reach it through the vertex colours: red, green, and blue are the weights of the horizon colour
(`NAM0` 8), the sky-lower colour (7), and the sky-upper colour (0). The vertex alpha is the
opacity. The colour is linear between the vertices.

A pixel is `0.8333 x (red x horizon + green x lower + blue x upper) + 0.8333 x sky scale`, plus a
dither of `n / 32 - 1 / 128`, where `n` (0 to 1) comes from a noise texture that repeats every
8 pixels. So the dither runs from -1/128 to +3/128, the same form as the glare dither. The blend
is source alpha over inverse source alpha. The sky takes no fog. Nothing is drawn below the
horizon.

The rings, with the weights out of 255:

| Elevation | Horizon | Lower | Upper | Alpha |
| --- | --- | --- | --- | --- |
| 0 | 255 | 0 | 0 | 0 |
| 0.47 | 255 | 0 | 0 | 56 |
| 1.48 | 255 | 0 | 0 | 205 |
| 2.09 | 255 | 0 | 0 | 255 |
| 3.58 | 238 | 18 | 0 | 255 |
| 5.63 | 205 | 56 | 0 | 255 |
| 9.67 | 125 | 146 | 0 | 255 |
| 14.51 | 40 | 232 | 0 | 255 |
| 18.00 | 5 | 255 | 4 | 255 |
| 19.39 | 2 | 255 | 5 | 255 |
| 26.84 | 0 | 196 | 78 | 255 |
| 34.92 | 0 | 120 | 149 | 255 |
| 47.0 | 0 | 47 | 212 | 255 |
| 59.06 | 0 | 16 | 240 | 255 |
| 73.9 | 0 | 3 | 251 | 255 |
| 90 | 0 | 0 | 255 | 255 |

So the horizon colour is pure up to about 2 degrees, the sky-lower colour is strongest at 18
degrees, and the sky-upper colour is whole only straight up.

## Drawing

The sky gradient goes by the height of the view ray above the horizon, not by the place on
the screen. It mixes the weather's horizon, sky-lower, and sky-upper colours with the weights of
the [game's dome rings](#the-games-sky-dome), in a straight line between two rings. Below the
horizon it keeps the horizon colour, where the game draws no sky; that is OpenSky's choice. So
the horizon colour meets the fogged far land at the true horizon, also when the camera looks
down. OpenSky draws the dome fully opaque, without the low rings' alpha.

The sky objects draw after the sky gradient and before the cloud layers, so clouds cover them.
The game draws the clouds with source-alpha over inverse-source-alpha blending and no depth
write ([clouds](weather.md#clouds)).
They follow the camera. The sun disc and the glare are cards that face the camera. The glare
uses no depth test. The sun disc is depth tested, with no
depth write, so a hill in front of it hides it. The order is stars, aurora, sun glare, sun, moons.
Stars, aurora, sun, and glare add light; a moon covers what is behind it. A star or aurora
shape shades as any effect mesh does: base colour, greyscale palette, view-angle falloff, and
vertex colour and alpha ([NIF materials](../formats/nif-materials.md)). The stars instead use the
game's star shading ([stars and aurora](#stars-and-aurora)): no vertex colour, the sky scale
term, and the time and height fades. The time fade is the night weight of the time-of-day
blend. A moon card is `iMasserSize` or `iSecundaSize` wide on each side at 512 units. It skips the
soft fade and
the scene light, since nothing lies behind the sky. Before each moon,
`textures\sky\moonshadow.dds` paints the sky colour back where the moon will be, so stars do
not show through its dark side. Its colour is the weather's sky-upper colour.

The models and textures load off the main actor. Until they land, that object does not draw.
`openskycli game state time` shows the sun, the light, the moons, the auroras, and the drawn object
count under `sky`. `openskycli render --weather <WTHR> --time-of-day <hour>` prints the same in its
`[INFO] sky` line.

A sky mesh's shader controllers play on the renderer's animation time, so the aurora streaks
scroll ([shader property controllers](../formats/nif-controllers.md#shader-property-controllers)).

The moon texture is added in the weather's moon glare colour (`NAM0` index 16) times the
moon's alpha, over its shadow card. In `SkyrimClear` that colour is (255, 165, 125) at night
and (68, 48, 38) by day. So a night moon is bright, and a day moon is a faint mark lighter than
the sky. The game reports exactly this colour on the moon's shape, and the reference captures
show no halo around either moon by day or by night (observed 2026-11-05). A weather without
index 16 adds the moon in white. A black moon glare colour hides both moons. The weather's
`NAM2` field, when present, sets this colour ([weather records](../formats/weather.md)).
`openskycli game state time` shows the colour as `sky.moonGlare`.

The sun glare is coloured by `NAM0` index 15, times 2 from an INI multiplier. A weather's `NAM3`,
when present, sets that colour. The glare's alpha is the `DATA` sun glare byte / 255, blended by
the weather transition, times the sun's time fade `s` ([the sun path](#the-sun-path)). It adds
light (source alpha, one), with the climate's glare texture, `Sky\SunGlare.dds`, and a small
dither of `n / 32 - 1 / 128` from blue noise. No other pass brightens the sky around the sun: the
wide glow is this one large card.

The sun disc's colour is `NAM0` index 5 times an INI boost of 1. Before its alpha, its rgb gets
`0.8333 x` the image space sky scale added. Its alpha is `s` times the texture alpha, and it adds
light (source alpha, one).

Worked example, 17:30 under `SkyrimClear`: `s` is 1, and the glare alpha is 0.749. The colour
keys weigh sunset 0.6 and day 0.4, so the glare colour is (0.575, 0.273, 0.054). The disc sits at
about x -327 and z 73, about 12.5 degrees high, 337 units away, so the glare card spans about 60
degrees on each side of the sun.

The sun disc and its glare are hidden in the sky dome mode: in an interior with a sky but
without sky lighting, and in a worldspace with interior lighting ([sky modes](sky-modes.md)).
Moons, stars, and clouds still draw there.
