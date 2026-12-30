---
type: Subsystem
title: Precipitation
description: How OpenSky draws rain and snow: fallback records, the seeded grid, generated
  textures, roof occlusion through a depth view, and the choices it made itself.
tags: [rendering, precipitation, weather, particles, collision, metal]
---

# Precipitation

The game's rules are on [the Skyrim page](../../skyrim/sky/precipitation.md).

## Records

A frame that has rain or snow but no record, such as an offscreen test without game data,
draws fallback records with the values of vanilla `RainParticles` and `SnowParticlesMed`,
scaled by the rain and snow intensity.

## Weather changes

When both weathers name the same record, OpenSky draws it once, at the larger of the two densities;
that is its own choice.

## The box

- The grid comes from a seed made from the record's name, so a record looks the same every run.
- The particles stay in place in the world while the box moves with the camera. A particle that
  leaves the box on one side comes back on the other. This is OpenSky's reading of the wrap.

## Drawing

Until the record's `ICON` texture loads, and for a record without one, rain draws a generated streak
and snow a generated soft spot.

An interior, a world space with no sky, or turning precipitation off draws nothing.
`openskycli game state frame` shows the records drawn and the particle counts under
`precipitation`.

## Roof occlusion

OpenSky draws [the game's view](../../skyrim/sky/precipitation.md#the-view) into a second depth array
beside the sun cascades, built the first time an option needs it. The particle shader tests each
drop's own point, so rain still falls outside a window seen from under a roof.

The new weather's record aims the view. A script's record aims it only when the weather has none.
Grass is left out of the view, because the game's rule for it is not known.

When the GPU cannot make the depth array, one ray goes up from the camera, up to 4,096 units,
through the loaded [static collision](../physics/collision-world.md). Any hit clears the whole
volume until the ray is open again. When the option is off, rain falls through roofs, as in the
game.

## Ground contact

The occlusion view holds no land. A drop below the ground is hidden by the depth test of the scene,
and the drops are not stopped on the CPU.
