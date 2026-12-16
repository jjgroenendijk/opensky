---
type: Subsystem
title: Sky modes
description: How a cell's sky flags and a worldspace's lighting template pick what the sky draws,
  where the light and fog come from, and which weather an interior with a sky shows.
tags: [engine, sky, weather, lighting, interior]
---

# Sky modes

The game puts the sky in one of three modes for the cell the player is in. The mode decides
what the sky draws, whether the weather runs, and where the light and fog come from. The record
fields are on [world records](../formats/world-records.md#cell) and
[weather records](../formats/weather.md).

| Mode | Used by |
| --- | --- |
| No sky | An interior without `CELL` `DATA` `0x80`; a worldspace with `LTMP` and `DATA` `0x20` |
| Sky dome | An interior with `0x80` but not `0x100`; an exterior cell of a worldspace with `LTMP` |
| Full sky | An exterior cell; an interior with `0x80` and `0x100` |

`0x100` (use sky lighting) without `0x80` (show sky) changes nothing. An interior with both flags
inside a worldspace that has `LTMP` follows the worldspace rule below.

```mermaid
flowchart TD
  cell{Interior cell?} -- yes --> show{DATA 0x80?}
  show -- no --> none[No sky]
  show -- yes --> skyLight{DATA 0x100?}
  skyLight -- no --> dome[Sky dome]
  skyLight -- yes --> world
  cell -- no --> world{Worldspace has LTMP?}
  world -- no --> full[Full sky]
  world -- yes --> noSky{Worldspace DATA 0x20?}
  noSky -- yes --> none
  noSky -- no --> dome
```

## What each mode draws

| | No sky | Sky dome | Full sky |
| --- | --- | --- | --- |
| Sky, clouds, stars, moons | no | yes | yes |
| Sun disc and sun glare | no | no | yes |
| Weather chosen and moving on | no | yes | yes |
| Weather sounds | no | yes | yes |
| Wind, precipitation, weather visual effect | no | no | yes |
| Light, fog, sun direction | cell | cell or template | weather |
| Image space | cell | cell | weather |

"Cell" light means the cell's `XCLL`, or its lighting template (`LTMP`) when the cell has no
`XCLL`. It gives the sunlight and ambient colours, the fog colours and distances, the
directional ambient, and the sun direction. "Cell" image space is the cell's `XCIM`, else
`DefaultImageSpace` (`0x167`). The weather's image space is not used.

In the sky dome and full sky modes, all 17 time-of-day colours of the weather, blended by the
hour, colour the sky: sky upper, lower, and horizon, the sun, the stars, the cloud layers, and the
moons. In the sky dome mode only the sunlight, ambient, fog colours and distances, and directional
ambient come from the cell or the template; effect lighting follows that sunlight. Moons, stars,
and clouds follow the game time as they do outdoors. Fog never applies to the sky itself, because
the sky writes no depth.

In the full sky mode indoors, the interior uses the weather's image space and fog, and rain or snow
falls inside. Precipitation, wind, and the weather visual effect run only in the full sky mode.

With no sky the weather stands still. A weather change that starts there is instant. The sun
direction is a fixed pitch of -45 degrees when there is neither a cell nor a template to give it.

## A worldspace with interior lighting

A worldspace with `LTMP` puts its exterior cells in the sky dome mode. The template gives
sunlight, ambient, the fog colours, fog near and far, fog power and maximum, directional ambient,
and the sun direction. The sky dome, clouds, stars, moons, and weather sounds still play. The sun
disc, the sun glare, precipitation, wind, and the weather visual effect do not.

With `DATA` `0x20` (no sky) as well, the sky is hidden fully, as in the no sky mode. Without
`LTMP`, `0x20` has no effect on the light. The game reads `LTMP` and `0x20` from the worldspace
itself and never from its parent. 18 worldspaces have `LTMP`, for example the Labyrinthian worlds,
`MossMotherCavernWorld`, and `BlindCliffCaveWorld`.

## Fog distances

The same two rules apply to fog from `XCLL` and from a lighting template:

- A far distance of 0 or less, or above 163,840 units, becomes 163,840.
- A near distance of 0 or less, or above the far distance, becomes far × 0.17. A near equal to
  the far distance stays, and NaN passes through unchanged.

The no sky mode uses a near of 163,840 and a far of 163,841. Example: an `XCLL` with near 0 and far
5000 gives near 850 and far 5000.

## The weather of an interior with a sky

There is one sky, so an interior with a sky shares its weather with the outdoors. The weather
comes from the region list of the [weather runtime](weather.md#region-changes):

1. The cell's `XCCM` region.
2. Without `XCCM`, the last region the player stood in outdoors. The game clears and rebuilds that
   region each time the player enters an exterior cell. An interior does not change it.
3. Without any region, the climate's weather list. If that fails too, `DefaultWeather` (`0x15E`).

An interior whose region differs from the outdoor one rolls a new weather by the normal rules:
the forced weather, the volatility timer, and a transition.

Example: `LabyrinthianMaze` sets `0x80` and `0x100`, the only cell with `0x100`, so it shows the
full weather, with rain and the sun. The 271 interiors with `0x80` alone show the sky dome lit by
their own `XCLL`.

## What OpenSky does

OpenSky picks the mode when it builds a cell. A sky dome or full sky interior gets the sky; the
full sky drops the cell's light, so the weather lights it. An exterior cell of a worldspace with
`LTMP` takes the template's light. In the sky dome mode the renderer draws the sky, clouds,
stars, and moons, but no sun disc or glare, and lights the scene from the cell or the template.
Precipitation, the sun's light, and the weather's image space stay with the full sky. An interior
with a sky and an `XCCM` region hands that region to the weather when it loads; without one, the
weather keeps the outdoor region. In the no sky mode the weather stands still, and a weather
change that starts there ends at once. An interior inside a worldspace with `LTMP` is treated as
one without it.
