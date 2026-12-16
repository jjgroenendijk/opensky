---
type: Subsystem
title: Weather runtime
description: How a weather is chosen for a region or climate, how weathers cross-fade, how the
  time of day blends each weather, and how wind is published.
tags: [engine, weather, sky, environment, wind]
---

# Weather runtime

Exterior weather comes from the [weather records](../formats/weather.md) (`WTHR`, `CLMT`, `REGN`),
the worldspace climate (`WRLD` `CNAM`), and the cell regions (`CELL` `XCLR`). The runtime picks a
weather for the current worldspace. It cross-fades between weathers over time. It blends the four
time-of-day keyframes of each weather by the hour from the [game clock](game-clock.md).
The result drives the sky colors, fog, directional ambient light, and sun tint.

With no weather data, or no candidate for the worldspace, there is no weather. The renderer then
draws its procedural sky and camera lighting exactly as it would without this system.

## The weather store

The store decodes every `WTHR`, `CLMT`, and `REGN` once, and reads each worldspace's climate and
editor ID. It is built on the setup thread. After that it holds only immutable values, so the
render thread can read it while the cell builder reads the plugin on its own queue.

## Choosing candidates

The candidate pool for a worldspace and the current cell's regions follows the xEdit meaning of
`REGN`:

1. The regions that apply are the cell's `XCLR` regions with a weather area (`RDAT` type 3) whose
   `WNAM` is this worldspace, or is unset. They are sorted by weather priority. The highest wins.
2. The winning region's `RDWT` list is the pool.
3. If that area's override flag is clear, the worldspace climate's `WLST` list is added after it.
   If the flag is set, the region list stands alone.
4. With no region that applies, the pool is the climate list. With no climate, the pool is empty
   and there is no weather.

The pick is a draw weighted by chance, seeded from the worldspace FormID and a reroll counter. So
the same counter always picks the same weather. If every chance is 0, every candidate is equally
likely.

The Clear, Rain, and Snow shortcuts first look for a vanilla editor ID: `SkyrimClear`,
`SkyrimOvercastRainFF`, `SkyrimStormSnow`. If it is missing, they take the first weather, sorted
by editor ID, with the matching precipitation class. So the shortcuts also work with other data.

## Region changes

Cell streaming reports the regions of the exterior cell at the grid center when they change.
Selection then runs against the cell the camera is in. A changed region set rerolls at once,
unless a weather is forced.

Two cases keep the last region set:

- A center cell that has not loaded yet is skipped. A short loading gap must not drop the region
  weights.
- An interior sends no regions, so leaving a building resumes the same weather.

In the game an interior with a sky takes its weather from its `XCCM` region, else from the last
outdoor region, and a different region can roll a new weather
([sky modes](sky-modes.md#the-weather-of-an-interior-with-a-sky)).

[WARNING] OpenSky runs no weather in an interior, also not in one with a sky.

## The climate chance global

Each `CLMT` `WLST` entry has an optional `GLOB` beside its chance. No open source says what the
game does with it. UESP lists the field as `formid - Global`, and xEdit names it `'Global'`, both
without a comment.

OpenSky's choice: a global that resolves replaces the entry's chance. An entry with no global, or
a global the data does not define, keeps its written chance. The value is rounded half away from
zero and clamped to 0 or more, because the pick adds the weights.

Replacing was chosen over scaling. A scale factor has no documented neutral value, and a global
that defaults to 0 would silently delete the weather. With replacement the written number is the
fallback and the global is the override, like every other runtime value. Change this if a real
description is found.

The `REGN` `RDWT` global is ignored.

When a global changes, the system rerolls at once, so the weather follows it without waiting for
the next reroll time. See [runtime state](runtime-state.md).

## Transitions

The system holds a "from" weather, a "to" weather, and a progress from 0 to 1. A reroll, or a
forced change with a transition, stores the current look as "from", sets the new "to", and resets
progress to 0. Each frame, progress grows by the game hours that passed divided by the duration.
The blend uses a smoothstep of the progress. At 1, "from" becomes "to".

An automatic reroll happens after an interval set by the climate's volatility (`CLMT` `TNAM`
byte 4). The Creation Kit wiki page "Climate" (<https://ck.uesp.net/wiki/Climate>) says a higher
volatility changes the weather more often, but gives no formula. OpenSky uses
`6 * 50 / volatility` game hours:

| Volatility | Interval |
| --- | --- |
| 50 (`SkyrimClimate` in `Skyrim.esm`) | 6 game hours |
| 100 | 3 game hours |
| 0 (such as Blackreach) | never; only a region change or a script changes it |
| no climate | 6 game hours |

The hours come from how far the game clock moved since the last frame, not from the hour value
itself. So:

- Scrubbing forward ages the weather, up to one day per step.
- Scrubbing backward ages nothing.
- A clock that does not move (an offscreen render, the CLI, a paused game) never rerolls.

Pausing transitions stops only the cross-fade progress. A forced weather can still replace a "to"
weather that has not started. Frames and rain and snow particles keep running. Resuming continues
from the same progress.

## Transition duration

A transition takes `0.01 + d / 255 × 0.24` game hours (`fWeatherTransMin` 0.01 and
`fWeatherTransMax` 0.25, built-in settings that `Skyrim.esm` does not change), with `d` the `WTHR`
`DATA` "Trans Delta" byte of the incoming weather. So the shortest takes 0.01 game hours and the
longest 0.25: 1.8 to 45 real seconds at the default timescale of 20. Most `Skyrim.esm` weathers
store 125, such as `SkyrimClear`, `SkyrimFog`, `SkyrimCloudy`, and `HelgenAttackWeather`. That is
0.1276 game hours, 7.7 game minutes, about 23 real seconds.

The transition follows the game clock. The timescale changes its speed, it stops while the clock
stops, and waiting or resting in a bed finishes it in one step. It ends when the progress passes 1.

## The first weather

Entering a worldspace applies its climate and clears the weather. A worldspace with no climate
uses `DefaultClimate` (`0000015F`). The next update with no current weather takes the first of
these, and puts it in at once:

1. the override weather;
2. the region's weather, drawn by chance, with a chance of 0 skipped; an interior with a sky uses
   its cell's sky region;
3. the base weather;
4. the climate's weather list (`SkyrimClimate` lists `SkyrimCloudy` at 100);
5. `DefaultWeather` (`0000015E`).

## Time-of-day blend

The hour and the climate's `TNAM` sunrise and sunset windows give four weights: sunrise, day,
sunset, night. They always add up to 1. At most two neighbors are above 0 at once.

The game widens both windows by half an hour before it blends: the sunrise starts 0.5 hours
earlier (not before 00:00), and the sunset ends 0.5 hours later (not after hour 23.99). Each
window is then a straight-line tent:

| Hour | Weights |
| --- | --- |
| Before the widened sunrise start, or after the widened sunset end | night 1 |
| From the sunrise start to the window's middle | night falls to 0, sunrise rises to 1 |
| From the middle to the sunrise end | sunrise falls to 0, day rises to 1 |
| From the sunrise end to the sunset start | day 1 |
| From the sunset start to the window's middle | day falls to 0, sunset rises to 1 |
| From the middle to the widened sunset end | sunset falls to 0, night rises to 1 |

For example, `SkyrimClimate` has a sunset from 16:00 to 20:30. Widened, it ends at 21:00, and
its middle is 18:30. At 19:00 the weights are sunset 0.8 and night 0.2; from 21:00 on, night is 1.

The same four weights blend every field with four keyframes: sky colors, directional ambient, and
wind. So they all change together. Without `TNAM` the windows are 05:00 to 07:00 and 17:00 to
19:00. Timing that does not go forward (for example a sunset before the sunrise) also uses these
defaults.

One resolved weather holds:

- sky colors (`NAM0`): upper, lower, horizon, sun, sun glare, stars;
- fog (`FNAM`): near and far colors, and distances, power, and maximum blended between day and
  night;
- sunlight and ambient colors (`NAM0`);
- the six-direction ambient (`DALC`);
- wind;
- a precipitation state from the rainy and snow classes.

A missing field resolves to zero or "off" and does not throw. Two resolved weathers are blended
by linear interpolation during a transition, and the transition sets the precipitation strength.
See [precipitation volumes](../rendering/precipitation.md).

## Fog

The weather's `FNAM` gives the fog near and far distances, power, and maximum for day and for
night. The game blends them by a day weight: it rises over the widened sunrise (from the sunrise
begin less half an hour to the sunrise end), is 1 through the day, and falls over the widened
sunset. The weather change then blends the result. The near colour is `NAM0` index 1, the far
colour index 12. A far distance of 0 or less, or above 163,840, becomes 163,840; equal near and
far distances give no fog ([sky modes](sky-modes.md#fog-distances)).

The game fogs opaque surfaces in one full-screen pass after the lighting, with `z` the linear
depth:

- `f = min(saturate((z - near) / (far - near)) ^ power, maximum)`;
- fog colour = `lerp(near colour, far colour, f)`;
- result = `0.8333 x lerp(scene, fog colour, f)`.

Only pixels with a depth below 0.999999 take fog, so the sky never does, and near and far both
0 give no fog. Blended shapes, effects, and particles, which draw later, take the same `f` per
vertex, with the same 0.8333 scale and a clamp at 1. Their distance is the length of the
clip-space position, so it grows toward the edges of the screen. An additive shape takes
`rgb x (1 - f)`; other blends take `lerp(rgb, fog colour, f)`.

## Image spaces

A weather names four image spaces in `IMSP`, one each for sunrise, day, sunset, and night. They
blend by the same four time weights as the colours, and then with the outgoing weather by the
change. A missing one is `DefaultImageSpace` (`0x167`). Every field blends in a straight line
([image space](../rendering/image-space.md)), except the depth of field code, whose bits are ORed or
summed and cut ([depth of field](../rendering/post-effects.md#depth-of-field)). The sunlight scale
multiplies the sun colour, and the sky scale is added to the sky and the stars.

## Wind

Wind is a unit direction in XY, a speed from 0 to 1, and a range of meander in degrees, from
`WTHR` `DATA`. During a transition it blends as a velocity, direction times speed. So two opposite
winds pass through calm instead of flipping 180 degrees. The renderer publishes the current wind,
calm when there is no weather, for rain, particles, and grass.

## Renderer use

The weather applies only to exteriors. Interiors keep their `CELL` and `LGTM` lighting. In the
game the cell's sky mode decides which parts of the weather apply ([sky modes](sky-modes.md)).

- The weather sky colors drive the sky shader.
- Weather fog, ambient, sun tint, and directional ambient replace the camera fallback values.
- The sun direction and the light direction follow the sun path of the
  [celestial sky](celestial-sky.md). The weather sets only their colors.
- The textured sun and its glare replace the shader's drawn sun disc and glow once their
  textures load. With no weather, the sky takes the original procedural path, with a fixed sun.

## Clouds

Each enabled cloud layer of the current weather draws on its shape of the cloud dome
([weather record](../formats/weather.md)). A layer is skipped when its index is at or past `LNAM`,
when `NAM1` disables it, or when it has no texture. Its colour and alpha blend from `PNAM` and
`JNAM` by the same time-of-day weights as the sky.

The game draws one shape per layer index, also during a transition. The layer's colour is the
`PNAM` colours at the two time-of-day keys of the current weather, plus the two keys of the
incoming weather during a transition, mixed by four weights, divided by 255, and clamped to 0 to

1. There is no gamma step. The alpha is the `JNAM` alphas mixed by the same weights. When both
weathers use a layer index, the texture cross-fades in the same draw:
`lerp(old texture, new texture, p)` for the transition progress `p`. When only one weather uses
it, its alpha is multiplied by `p` for the new weather or by `1 - p` for the old one. With no
transition running, a lightning flash brightens layer 0 only ([thunder and
lightning](#thunder-and-lightning)).

Every vertex of `meshes\sky\clouds.nif` (29 shapes, one per layer index) has the colour
(255, 0, 0), and its alpha fades the layer's edges. A layer pixel is:

```text
rgb = 0.8333 x layer colour x texture.rgb + 0.8333 x sky scale
a   = texture.a x vertex alpha x layer alpha
```

The sky scale is the image space's, as on the [sky dome](celestial-sky.md). Nothing else scales
the colour: no sky colour, no storm darkening, and no fog. The UVs move by the scroll below.

A layer's texture moves `0.1 * fWeatherCloudSpeedMax * (raw / 127 - 1)` texture units per
second of real time, across by its `QNAM` byte and along by its `RNAM` byte. The setting is 0.1
and no vanilla plugin sets it, so a layer moves at most 0.01 units a second. A plugin that sets
it changes every layer's speed. Wind does not move clouds. Behaviour described from a
clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-11-06.

There is one texture offset per layer index, not per weather. During a transition both
weathers draw a layer index at that one offset, and it moves at the two weathers' speeds,
blended by the transition. So the old and the new cloud sheet of a layer move as one sheet
while they cross-fade. A layer index one weather does not use counts as still for it.
OpenSky wraps the offset at one texture repeat, so a long session keeps float precision.
`openskycli game state time` shows each moving layer's `velocity` and `offset` under
`sky.clouds`.

The dome draws right after the sky, with source-alpha over inverse-source-alpha blending and no
depth writes, at the far end of the depth range, into the same float scene target as the land.
The screen composite treats the clouds as sky: no fog, no composite 0.8333, and ambient
occlusion of 1; the tone map and the grade apply as to the land. The dome and the textures load
off the main actor; until they land, the sky draws without clouds. OpenSky's interiors draw no
clouds; in the game an interior with a sky draws them ([sky modes](sky-modes.md)).

## Weather sounds

Each `SNAM` entry of a weather plays while the [sky mode](sky-modes.md) is sky dome or full sky.
A precipitation entry (type 1) is skipped when precipitation is turned off in the game's
settings. Let `p` be the transition progress from 0 to 1. The new weather is in one slot, the old
weather in the other.

| Type | New weather volume | Old weather volume |
| --- | --- | --- |
| 0 default, 2 wind | `p` | `1 - p` |
| 1 precipitation | 0 while `p < b`, then `(p - b) / (1 - b)` | `1 - p / e` while `p < e`, then 0 |
| 3 thunder | as precipitation, with `DATA` byte 8 for `b` | as precipitation, with `DATA` byte 9 for `e` |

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
weathers. It reaches only shapes whose shader has the external-emittance flag. On those it replaces the
material's own emissive colour, which is added to the light sum and multiplied by the texture
colour. Other shapes are unchanged.

## Weather visual effect

A weather's `NNAM` is a visual effect played on the player and attached to the sky's weather
node. It runs only in the full sky mode. When a new weather starts, the running effect becomes
the old one. The new effect starts once `p` reaches the new weather's `DATA` byte 15 / 255. The
old effect stops once `p` reaches the old weather's `DATA` byte 16 / 255, or at once when there
is no old weather. All 108 weathers have `NNAM`.

Only the `RFCT` art plays; its effect shader is never applied for a weather. The effect has no
end time. The weather node moves to the camera position every frame, with no rotation, so the art
follows the camera, not the player's body. `RFCT` flag 0x04 makes the art turn with the camera;
without it the art keeps world orientation. Flags 0x01 and 0x02 are ignored.

To stop, the game sends the `StopEffect` event to the art's animation graph. When the graph
handles it, the art stays up to 3 s more and is then removed; otherwise it is removed at once.
With no transition the old art stops and the new art starts in the same frame, because `p` is
already 1. When a new transition starts while an older old effect still runs, that one is
removed at once.

## Scripts

The `Weather` natives reach the weather system through the script world adapter
(<https://ck.uesp.net/wiki/Weather_Script>):

- `ForceActive(bool abOverride = false)` puts the weather in at once. It drops a running
  transition and every waiting request, and resets rain, snow, and lightning. With the override,
  the weather goes into the override slot. Without it, the weather becomes the base weather and
  the override is cleared.
- `SetActive(bool abOverride = false, bool abAccelerate = false)` only records a request. With the
  override it replaces the override slot, so the last call wins, whichever script made it.
  Without it, it sets the base weather. When no weather is current yet, it acts as `ForceActive`.
- `ReleaseOverride()` clears the override. The next update chooses again, with a normal
  transition.
- `GetCurrentWeather()` returns the weather the sky shows or moves to.
- `FindWeather(int auiType)` returns the first candidate of the current regions with that
  classification: 0 pleasant, 1 cloudy, 2 rainy, 3 snow. `GetClassification()` reads the same
  codes from the `DATA` flags, and -1 for none.

Each frame the target is the override weather, else the region's weather, else the base weather.
A request never gets lost. While a transition runs it waits, and only the last request per slot
is kept:

```mermaid
flowchart TD
  call[SetActive] --> any{A weather is current?}
  any -- no --> force[Put in at once]
  any -- yes --> slot[Store in the override or base slot]
  slot --> frame[Each frame: target = override, else region, else base]
  frame --> same{Target is current?}
  same -- yes --> nothing[Nothing]
  same -- no --> running{Transition runs?}
  running -- yes --> frame
  running -- no --> start[Current becomes outgoing, target becomes current]
```

An override ends on its own when more than `1 + 22 × (255 − volatility) / 255` game hours have
passed since the last transition started. For `SkyrimClimate`, volatility 50, that is 18.7 game
hours. A change of climate clears every weather, the override too. Going into an interior keeps
the override. In an interior with no sky the weather stands still, and a change that starts there
is instant.

`abAccelerate` works only while a transition runs at the call. From then on the progress is `p0 + (p
− p0) × (fWeatherTransAccel + 1)`, with `p0` the progress at the call and `p` the normal progress.
`fWeatherTransAccel` is 16 in `Skyrim.esm` (4 built in), so the rest runs 17 times faster. A second
accelerate changes nothing, and the next weather fades at the normal speed.

OpenSky keeps a weather forced from the developer tools, such as `game debug weather`, until it
is released: only a script's override ends on its own.

## The opening

The opening's scripts change the weather several times (read from the install's scripts):

- `MQ101` stage 10 calls `ForceActive(true)` on `SkyrimClear`.
- `FXChargenFXScript`, on a reference near the cart road, runs once when the reference loads. It
  calls `SetActive(true, false)` on `SkyrimFog`, waits 10 s, applies the chargen image space
  modifier, and waits 75 s. It then calls `SetActive(true, false)` on `SkyrimCloudy`
  (`00012F89`), and 65 s later disables and deletes itself.
- `MQ101` stage 150 forces the attack weather.

Stage 10 runs its first log entry, whose condition is the global `MQQuickstart` at 0. Stage 30
also calls `ForceActive(true)` on `SkyrimClear`, but only in its second log entry, for
`MQQuickstart` 1; a new game runs the first entry, which has no weather call. So in a new game
the fog gives way to `SkyrimCloudy` about 85 s after the script starts, before the carts reach
Helgen.
