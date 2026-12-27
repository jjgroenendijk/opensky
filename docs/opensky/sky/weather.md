---
type: Subsystem
title: Weather runtime
description: How OpenSky chooses a weather for a region or climate, cross-fades weathers, blends the time of day, publishes wind, and runs the Weather scripts.
tags: [engine, weather, sky, environment, wind]
---

# Weather runtime

The game's rules are on [the Skyrim page](../../skyrim/sky/weather.md).

Exterior weather comes from the [weather records](weather-records.md) (`WTHR`, `CLMT`, `REGN`),
the worldspace climate (`WRLD` `CNAM`), and the cell regions (`CELL` `XCLR`). The runtime picks a
weather for the current worldspace. It cross-fades between weathers over time. It blends the four
time-of-day keyframes of each weather by the hour from the [game clock](../world/game-clock.md).
The result drives the sky colors, fog, directional ambient light, and sun tint.

With no weather data, or no candidate for the worldspace, there is no weather. The renderer then
draws its procedural sky and camera lighting exactly as it would without this system.

## The weather store

The store decodes every `WTHR`, `CLMT`, and `REGN` once, and reads each worldspace's climate and
editor ID. It is built on the setup thread. After that it holds only immutable values, so the
render thread can read it while the cell builder reads the plugin on its own queue.

## Choosing candidates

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

## An interior with no sky

`WeatherSystem.holdStill` runs in place of `update` there. The transition stands still and its hours
add up. The first update outside moves the transition by all of them. A forced weather without a
running transition changes at once.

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

The pick of the sky's weather ignores the `REGN` `RDWT` global. The weather that each region holds
for its [emittance](../../skyrim/rendering/effect-shapes.md#region-emittance-in-the-game) uses it.

When a global changes the chance of a weather in the list, the system rerolls at once, so the
weather follows it without waiting for the next reroll time. Any other global leaves the weather
alone. See [runtime state](../saves/runtime-state.md).

## Transitions

The system holds a "from" weather, a "to" weather, and a progress from 0 to 1. A reroll, or a
forced change with a transition, stores the current look as "from", sets the new "to", and resets
progress to 0. Each frame, progress grows by the game hours that passed divided by the duration.
The blend uses a smoothstep of the progress. At 1, "from" becomes "to".

An automatic reroll happens after an interval set by the climate's volatility (`CLMT` `TNAM`
byte 4). The Creation Kit wiki page does not give a formula. OpenSky uses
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

The transition follows the game clock. The timescale changes its speed, it stops while the clock
stops, and waiting or resting in a bed finishes it in one step. It ends when the progress passes 1.

## Time-of-day blend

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
See [precipitation volumes](precipitation.md).

## Wind

The renderer publishes the current wind, calm when there is no weather, for rain, particles, and
grass.

## Renderer use

The cell's sky mode decides which parts of the weather apply ([sky modes](modes.md)). An interior
with no sky keeps its `CELL` and `LGTM` lighting. In an exterior or a full sky interior:

- The weather sky colors drive the sky shader.
- Weather fog, ambient, sun tint, and directional ambient replace the camera fallback values.
- The sun direction and the light direction follow the sun path of the
  [celestial sky](celestial-sky.md). The weather sets only their colors.
- The textured sun and its glare replace the shader's drawn sun disc and glow once their
  textures load. With no weather, the sky takes the original procedural path, with a fixed sun.

## Clouds

OpenSky wraps the offset at one texture repeat, so a long session keeps float precision.
`openskycli game state time` shows each moving layer's `velocity` and `offset` under
`sky.clouds`.

The dome draws right after the sky, with source-alpha over inverse-source-alpha blending and no
depth writes, at the far end of the depth range, into the same float scene target as the land.
The screen composite treats the clouds as sky: no fog, no composite 0.8333, and ambient
occlusion of 1; the tone map and the grade apply as to the land.

The dome and the textures load off the main actor; until they land, the sky draws without clouds.

## Scripts

OpenSky keeps a weather forced from the developer tools, such as `game debug weather`, until it
is released: only a script's override ends on its own.
