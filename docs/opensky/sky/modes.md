---
type: Subsystem
title: Sky modes
description: How OpenSky picks the sky mode when it builds a cell.
tags: [engine, sky, weather, lighting, interior]
---

# Sky modes

The game's sky modes are on [the Skyrim page](../../skyrim/sky/modes.md).

OpenSky picks the mode when it builds a cell. A sky dome or full sky interior gets the sky; the
full sky drops the cell's light, so the weather lights it. The streamer remembers the worldspace
the player was last outdoors in (`OutdoorWorldspace`) and gives it to each interior build. A loaded
game clears it.

An exterior cell of a worldspace with `LTMP` takes the template's light. In the sky dome mode the
renderer draws the sky, clouds, stars, and moons, but no sun disc or glare, and lights the scene
from the cell or the template.
Precipitation, the sun's light, and the weather's image space stay with the full sky. An interior
with a sky and an `XCCM` region hands that region to the weather when it loads; without one, the
weather keeps the outdoor region. In the no sky mode the weather stands still, and a weather
