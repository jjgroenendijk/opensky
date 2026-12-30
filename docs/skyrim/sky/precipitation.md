---
type: Game Behaviour
title: Precipitation
description: Rain and snow as the game draws them - a fixed grid of particles from each SPGD
  record, in layers by density, scrolling through a box ahead of the camera, the weather change
  fade, and per-drop roof occlusion.
tags: [rendering, precipitation, weather, particles, collision]
---

# Precipitation

Rain and snow follow the scheme on [game world
effects](../rendering/game-world-effects.md#rain-and-snow): each `SPGD` record a weather names draws
a fixed grid of particles that scrolls through a box ahead of the camera. There is no particle
simulation and no spawn rate.

## Records

The weather names its record in `WTHR MNAM` ([SPGD](../formats/environment-shading.md#spgd)).
Type 0 is rain and type 1 is snow; any other type draws nothing. The record gives the fall
speed, the spin speed and starting spin range, the size, the centre offset range, the texture
and its grid of cells, the box size (4096 when left out), and the density (0 counts as 1).

The record draws whatever the weather's classification says. So the vanilla fog weathers draw
`FogParticles`, a slow snow of 50-unit quads, and a Cloudy weather with a record draws it too.

## Weather changes

During a change with progress `t`, the new weather's record has density
`(t - begin) / (1 - begin) x density` once `t` passes its fade-in begin, and the old weather's
has `(1 - t / (end + 0.001)) x density`. `begin` and `end` are the `WTHR DATA` precipitation
fade-in and fade-out bytes over 255.

A script's record (`ShaderParticleGeometry.Apply`) draws beside the weather's, at its density
times its fade ([session natives](../scripting/papyrus-session-natives.md)). At most four records
draw at once.

## Rain and snow intensity

The rain and snow intensities still come from the `WTHR` `DATA` classification and the weather
change: Rainy means rain 1, Snow means snow 1. They drive the weather sounds, not the particles.
The sky keeps the weather's own colours in rain and snow: the game darkens a storm sky only
through the colours the weather record holds.

## The box

Each record keeps one grid for as long as the weather draws it:

- 1000 particles on a 10 x 10 x 10 grid in the box, each moved by up to half a cell, with a
  random turn in the spin range, a random centre offset, and a random texture cell.
- 10 layers, each with its own random offset of up to one box.

Each frame:

- The velocity is the wind (500 x the weather's wind speed, along its
  [wind direction](weather.md#wind)) plus the fall speed downwards. The scroll moves by the velocity
  and wraps by the box size. The spin moves by the spin speed.
- The box centre sits half a box ahead of the camera along the view.
- A weather draws `ceil(density)` layers, at most 10. Layer `i` has alpha
  `saturate(density - i)`.
The centre offset moves each particle away from its grid point, by up to the offset range, in the
direction of its turn plus the spin. So a snow flake circles its point as it falls. The game turns
the offset along the quad's own turned axis.

## Drawing

- Rain draws each particle as a streak from the particle back along the velocity by 1/15 of a
  second, made longer at each end by the record's size Y. It is twice the size X wide and
  faces the eye. It shows one cell of the texture, with the texture's V along the streak.
- Snow draws a quad that faces the eye, turned by the particle's turn. Its half size is the
  mean of size X and size Y; the vanilla records are square.
- The colour is the texture times 1/1.2, and the alpha is the texture alpha times the layer
  alpha. Nothing lights or tints it. The game's own fog still applies.
The game uses a soft smoke texture for a record without an `ICON` texture.

## Roof occlusion

The game's `[Display] bUsePrecipitationOcclusion` turns roof occlusion on ([graphics
options](../rendering/graphics-options.md)). The shadow stage then draws one more depth view, every
frame while the current or the last weather has rain or snow. With the option off, the map is
cleared once and hides no drop.

### The view

`S` is the box size in the weather's rain or snow record, 4,096 when left out.

- It looks along the falling rain: the wind plus the fall speed downward, at length 1. When the
  sizes of the three parts add up to less than 0.001, it looks straight down.
- The fall speed and `S` come from the current weather's record, or the last weather's when the
  current one has none. In a transition both switch at once, while the wind changes smoothly.
- Its first sideways axis is the cross product of the fall and north, and its second that of the
  first axis and the fall. For rain straight down they point east and north.
- It has no perspective and covers `S` × `S` units, on 512 × 512 texels: 8 units a texel by default.
- The eye is at the camera, plus `S / 2` along the camera's forward, minus `2 S` along the fall. It
  follows the camera, not the player. The near plane is at 1 and the far plane at `4 S`.
- The eye is rounded down to steps of `S / 128` on each of the view's own three axes, 32 units by
  default.

The map keeps the nearest caster along the fall direction, so slanted rain still stops at a roof
edge.

### The test

- A drop is hidden when it lies deeper than the map. The test has no bias and reads one texel with no
  filter. That the map is drawn with no depth bias either is [likely].
- The depth is taken at the drop's own anchor point, once for all its corners. So a roof edge hides
  or shows a whole streak or flake, and never cuts it.
- A drop outside the map is hidden [likely].
- The same test hides the pixels of a drop that lie below the water line on the screen.

### What stops the rain

Lit shapes that write depth, from the same loaded scene as the main view, distant objects included.
An alpha-tested shape keeps its holes. The `Cast_Shadows` flag plays no part.

These do not stop rain:

- land and distant land;
- actors and other skinned shapes [likely];
- trees with wind animation [likely], and distant tree LOD;
- decals, refraction shapes, and shapes with the eye or the anisotropic lighting flag [likely];
- effect shader shapes, water, and the sky.

Whether grass stops rain is [unknown].

## Ground contact

The game data names no splash and no snow cover. The `SPGD` `DATA` field has no splash or
ground field ([UESP SPGD](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SPGD)), and the
install has no rain splash mesh. Snow on the ground is authored: snow textures, the directional
snow material, and drift meshes such as `effects\fxsnowdriftflat01.nif`.
