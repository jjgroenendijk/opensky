---
type: Game Behaviour
title: Weather runtime
description: How a weather is chosen for a region or climate, how weathers cross-fade, how the time of day blends each weather, and how fog, image spaces, wind, clouds, and the Weather scripts work.
tags: [engine, weather, sky, environment, wind]
---

# Weather runtime

Exterior weather comes from the [weather records](../formats/weather.md) (`WTHR`, `CLMT`, `REGN`),
the worldspace climate (`WRLD` `CNAM`), and the cell regions (`CELL` `XCLR`). The game picks a
weather for the current worldspace. It cross-fades between weathers over time. It blends the four
time-of-day keyframes of each weather by the hour from the [game clock](../world/game-clock.md).
The result drives the sky colors, fog, directional ambient light, and sun tint.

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

## Region changes

In the game an interior with a sky takes its weather from its `XCCM` region, else from the last
outdoor region, and a different region can roll a new weather
([sky modes](modes.md#the-weather-of-an-interior-with-a-sky)).

## Transitions

An automatic reroll happens after an interval set by the climate's volatility (`CLMT` `TNAM`
byte 4). The Creation Kit wiki page "Climate" (<https://ck.uesp.net/wiki/Climate>) says a higher
volatility changes the weather more often, but gives no formula.

The game compares the time since the last change with `1 + 22 × (255 − volatility) / 255` game
hours. A new weather can come only after that time, or in a different region. For `SkyrimClimate`,
volatility 50, that is 18.7 game hours.

## Transition duration

A transition takes `0.01 + d / 255 × 0.24` game hours (`fWeatherTransMin` 0.01 and
`fWeatherTransMax` 0.25, built-in settings that `Skyrim.esm` does not change), with `d` the `WTHR`
`DATA` "Trans Delta" byte of the incoming weather. So the shortest takes 0.01 game hours and the
longest 0.25: 1.8 to 45 real seconds at the default timescale of 20. Most `Skyrim.esm` weathers
store 125, such as `SkyrimClear`, `SkyrimFog`, `SkyrimCloudy`, and `HelgenAttackWeather`. That is
0.1276 game hours, 7.7 game minutes, about 23 real seconds.

## After an interior with no sky

An interior with no sky keeps the weather and the progress of its transition as they were. After the
player goes out, the old values stay until the first sky update. What that update does depends on
the case:

| Case | First update outside |
| --- | --- |
| Same climate, a transition was running | The progress is the game time since it started, divided by its length. After hours this is above 1, so it is cut to 1. The outgoing weather is dropped. No new weather starts in this update; it can come from the next one |
| Same climate, the transition was over | A new weather can start at once, with a progress near 0 |
| The outside has another climate | All weathers are cleared, and a new one is there at once, with a progress of 1 |

In the first case, [the condition functions](../scripting/condition-functions.md#weather) answer for
the incoming weather alone. Example: 5 hours in a cave are not enough for a new weather in the same
region, because `SkyrimClimate` needs 18.7 hours.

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

## Fog

The weather's `FNAM` gives the fog near and far distances, power, and maximum for day and for
night. The game blends them by a day weight: it rises over the widened sunrise (from the sunrise
begin less half an hour to the sunrise end), is 1 through the day, and falls over the widened
sunset. The weather change then blends the result. The near colour is `NAM0` index 1, the far
colour index 12. A far distance of 0 or less, or above 163,840, becomes 163,840; equal near and
far distances give no fog ([sky modes](modes.md#fog-distances)).

The game fogs opaque surfaces in one full-screen pass after the lighting, with `z` the linear
depth:

- `f = min(saturate((z - near) / (far - near)) ^ power, maximum)`;
- fog colour = `lerp(near colour, far colour, f)`;
- result = `0.8333 x lerp(scene, fog colour, f)`.

Only pixels with a depth below 0.999999 take fog, so the sky never does, and near and far both
0 give no fog. Blended shapes, effects, and particles, which draw later, take the same `f` per
vertex, with the same 0.8333 scale and a clamp at 1. Their distance is the length of the
clip-space position, so it grows toward the edges of the screen. An additive shape takes
`rgb x (1 - f)`; other blends take `lerp(rgb, fog colour, f)`. An effect that
multiplies the frame has [its own fog](../rendering/effect-shapes.md#fog-by-the-blend-pair).

Under water this fog still applies. The water's own fog goes on top of the tone-mapped image
later ([water](../rendering/water.md#under-the-water)).

## Image spaces

A weather names four image spaces in `IMSP`, one each for sunrise, day, sunset, and night. They
blend by the same four time weights as the colours, and then with the outgoing weather by the
change. A missing one is `DefaultImageSpace` (`0x167`). Every field blends in a straight line
([image space](../rendering/image-space.md)), except the depth of field code, whose bits are ORed or
summed and cut ([depth of field](../rendering/post-effects.md#depth-of-field)). The sunlight scale
multiplies the sun colour, and the sky scale is added to the sky and the stars.

## Wind

The sky keeps one wind angle and one wind speed.

**The angle** is drawn once for each weather change, at its start, and when a weather is set
directly or a save is loaded. It does not change while the weather stays. The base is direction
byte × 360 / 255 degrees, and the range is range byte × 90 / 255 degrees. The game draws four even
random angles between base − range and base + range, and keeps the one nearest to the base.

**In a weather change** the angle of the new weather counts from the first moment. Only the speed is
mixed: new speed × p + old speed × (1 − p), with p the progress of the change from 0 to 1. So the wind
first blows in the new direction with the old strength.

The parts of the game use the angle θ in different ways:

| User | Direction | Strength |
| --- | --- | --- |
| NIF particles | (−sin θ, cos θ), so 0 is +Y and 90 degrees is −X | [100 × speed](../rendering/particle-motion.md#wind), an acceleration |
| Rain and snow | (cos θ, sin θ), so 0 is +X and 90 degrees is +Y | [500 × speed](precipitation.md#the-box), a velocity |
| Grass | Always +Y | The smaller of 5 + 120 × speed and 60 |
| Trees | [Their own fixed wind](../world/trees.md), always +Y | Fixed |

So smoke and rain drift a quarter turn apart under the same weather. In an interior the wind on NIF
particles is 0.

## Clouds

Each enabled cloud layer of the current weather draws on its shape of the cloud dome
([weather record](../formats/weather.md)). A layer is skipped when its index is at or past `LNAM`,
when `NAM1` disables it, or when it has no texture. Its colour and alpha blend from `PNAM` and
`JNAM` by the same time-of-day weights as the sky.

The game draws one shape per layer index, also during a transition. The layer's colour is the
`PNAM` colours at the two time-of-day keys of the current weather, plus the two keys of the
incoming weather during a transition, mixed by four weights, divided by 255, and clamped to 0 to 1.
There is no gamma step. The alpha is the `JNAM` alphas mixed by the same weights. When both
weathers use a layer index, the texture cross-fades in the same draw:
`lerp(old texture, new texture, p)` for the transition progress `p`. When only one weather uses
it, its alpha is multiplied by `p` for the new weather or by `1 - p` for the old one. With no
transition running, a lightning flash brightens layer 0 only ([thunder and
lightning](weather-events.md#thunder-and-lightning)).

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
it changes every layer's speed. Wind does not move clouds.

There is one texture offset per layer index, not per weather. During a transition both
weathers draw a layer index at that one offset, and it moves at the two weathers' speeds,
blended by the transition. So the old and the new cloud sheet of a layer move as one sheet
while they cross-fade. A layer index one weather does not use counts as still for it.

In the game an interior with a sky draws the clouds ([sky modes](modes.md)).

Weather sounds, thunder, lightning, sky statics, and the weather visual effect are on
[weather events](weather-events.md).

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
