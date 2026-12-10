---
type: Subsystem
title: Precipitation
description: Rain and snow as the game draws them - a fixed grid of particles from each SPGD
  record, in layers by density, scrolling through a box ahead of the camera, the weather change
  fade, storm sky darkening, and per-drop roof occlusion.
tags: [rendering, precipitation, weather, particles, collision, metal]
---

# Precipitation

Rain and snow follow the game's own scheme ([game world effects](game-world-effects.md#rain-and-snow)):
each `SPGD` record a weather names draws a fixed grid of particles that scrolls through a box
ahead of the camera. There is no particle simulation and no spawn rate.

## Records

The weather names its record in `WTHR MNAM` ([SPGD](../formats/environment-shading.md#spgd)).
Type 0 is rain and type 1 is snow; any other type draws nothing. The record gives the fall
speed, the spin speed and starting spin range, the size, the centre offset range, the texture
and its grid of cells, the box size (4096 when left out), and the density (0 counts as 1).

The record draws whatever the weather's classification says. So the vanilla fog weathers draw
`FogParticles`, a slow snow of 50-unit quads, and a Cloudy weather with a record draws it too.

A frame that has rain or snow but no record, such as an offscreen test without game data,
draws fallback records with the values of vanilla `RainParticles` and `SnowParticlesMed`,
scaled by the rain and snow intensity.

## Weather changes

During a change with progress `t`, the new weather's record has density
`(t - begin) / (1 - begin) x density` once `t` passes its fade-in begin, and the old weather's
has `(1 - t / (end + 0.001)) x density`. `begin` and `end` are the `WTHR DATA` precipitation
fade-in and fade-out bytes over 255. When both weathers name the same record, OpenSky draws it
once, at the larger of the two densities; that is its own choice.

A script's record (`ShaderParticleGeometry.Apply`) draws beside the weather's, at its density
times its fade ([session natives](../engine/papyrus-session-natives.md)). At most four records
draw at once.

## Rain and snow intensity

The rain and snow intensities still come from the `WTHR` `DATA` classification and the weather
change: Rainy means rain 1, Snow means snow 1. They drive the rain rings on water, the weather
sounds, and the storm sky darkening, not the particles.

At full rain or snow, the sky's upper and lower colors, horizon, sun, and glare darken by up to 35
percent. Authored fog, sunlight, ambient, and `DALC` do not change.

## The box

Each record keeps one grid for as long as the weather draws it:

- 1000 particles on a 10 x 10 x 10 grid in the box, each moved by up to half a cell, with a
  random turn in the spin range, a random centre offset, and a random texture cell.
- 10 layers, each with its own random offset of up to one box.
- The grid comes from a seed made from the record's name, so a record looks the same every run.

Each frame:

- The velocity is the wind (500 x the weather's wind speed, along its wind direction) plus the
  fall speed downwards. The scroll moves by the velocity and wraps by the box size. The spin
  moves by the spin speed.
- The box centre sits half a box ahead of the camera along the view.
- A weather draws `ceil(density)` layers, at most 10. Layer `i` has alpha
  `saturate(density - i)`.
- The particles stay in place in the world while the box moves with the camera. A particle
  that leaves the box on one side comes back on the other. This is OpenSky's reading of the
  wrap.

The centre offset moves each particle away from its grid point, by up to the offset range,
in the direction of its turn plus the spin. So a snow flake circles its point as it falls. The
game turns the offset along the quad's own turned axis; OpenSky turns it in the ground plane.

## Drawing

- Rain draws each particle as a streak from the particle back along the velocity by 1/15 of a
  second, made longer at each end by the record's size Y. It is twice the size X wide and
  faces the eye. It shows one cell of the texture, with the texture's V along the streak.
- Snow draws a quad that faces the eye, turned by the particle's turn. Its half size is the
  mean of size X and size Y; the vanilla records are square.
- The colour is the texture times 1/1.2, and the alpha is the texture alpha times the layer
  alpha. Nothing lights or tints it. The game's own fog still applies.
- Until the record's `ICON` texture loads, and for a record without one, rain draws a generated
  streak and snow a generated soft spot. The game uses a soft smoke texture for a record without
  one.

An interior, a world space with no sky, or turning precipitation off draws nothing.
`openskycli game state frame` shows the records drawn and the particle counts under
`precipitation`.

## Roof occlusion

The game's `[Display] bUsePrecipitationOcclusion` turns roof occlusion on
([graphics options](../engine/graphics-options.md)). While rain or snow falls, the shadow pass draws
one more depth view: it looks along the direction the rain falls on a 4,096-unit square around
the camera, from 8,192 units above the camera to 8,192 below, at 512 texels a side, so 8 units a
texel. Its centre moves in steps of 32 units. It keeps the highest caster over each texel, so
slanted rain still stops at a roof edge. The square, the depth range, the step, and the slanted
view are the game's ([game world effects](game-world-effects.md#rain-and-snow)). The game puts
the square half a box ahead of the camera, because its box sits there. OpenSky keeps the
square around the camera; it is larger than every vanilla box, so it covers the box too.

The fall direction is the velocity of the record with the largest density. The view slants at
most one unit across for each unit down, which is OpenSky's own choice.
Actors are left out. The view lives in a second depth array beside the sun cascades,
built the first time an option needs it.

The particle shader compares each drop with that depth. A drop more than a little below the
highest surface is under a roof and is discarded. So rain still falls outside a window seen from
under a roof.

When the GPU cannot make the depth array, one ray goes up from the camera, up to 4,096 units,
through the loaded [static collision](../engine/collision-world.md). Any hit clears the whole
volume until the ray is open again. When the option is off, rain falls through roofs, as in the
game.

## Ground contact

The occlusion view holds the terrain as well as the roofs. So a drop below the ground is
discarded the same way as a drop below a roof, and rain stops at a roof edge. The drops are not
stopped on the CPU.

The game data names no splash and no snow cover. The `SPGD` `DATA` field has no splash or
ground field ([UESP SPGD](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SPGD)), and the
install has no rain splash mesh. Snow on the ground is authored: snow textures, the directional
snow material, and drift meshes such as `effects\fxsnowdriftflat01.nif`. So OpenSky draws no
splashes and builds up no snow. The reference game has not been checked for this yet.
