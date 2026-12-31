---
type: Subsystem
title: Sky and water
description: The procedural exterior sky, the flat per-cell water plane built from plugin data, and where both sit in the scene pass.
tags: [engine, rendering, sky, water, environment]
---

# Sky and water

The game's data for the sky and the water is on [the Skyrim page](../../skyrim/sky/water.md).

An exterior scene has one sky and at most one water plane per loaded cell. The record fields
are on the [water](../rendering/water-records.md) page. The renderer is on the
[Metal 4 renderer](../rendering/metal4-renderer.md) page.

## Sky

When scenes are merged, one sky is kept if any
of them has one. The sky is a full-screen triangle drawn first, before any depth-tested geometry.

With weather active, the sky uses the colors blended from the current weathers (see
[weather](weather.md)). The sun, the moons, the stars, and the aurora draw over it
([celestial sky](celestial-sky.md)). With no weather, the shader uses built-in night,
day, and twilight colors and a soft sun disc, from the time of day (default 13:00). The CLI
screenshot takes `--time-of-day 0...24`. 24 is the same as 0.

## Water plane

One cached 4096 x 4096 quad serves every cell. It is moved to
`(gridX * 4096, gridY * 4096, waterHeight)`. The plane's box joins the cell's bounds, so camera
framing and culling include it. Each cell owns its water item, even though the mesh is shared.

## Interior water

The same quad is scaled to the
XY box of the cell's placed geometry, plus 64 units on each side, and moved to the cell's
`XCLW` height. The walls stand at the edge of that box, so the plane does not show past them.
Placed water meshes are left out of that box.

The plane is drawn only when all of these hold:

- `DATA` has the "has water" flag and `XCLW` is a finite height, not the "no water" value.
- The height is not exactly 0.
- The height lies between the lowest and the highest placed geometry.
- No placed water mesh already lies at that height (within 1 unit).

The 0 rule is an OpenSky policy, taken from the data. So no vanilla interior draws a cell plane; a
plugin that sets a real height does.

A placed water-shader mesh takes the cell's water look when the cell has a plane, and the
fallback look otherwise.

## Draw order

Sky, sky objects (stars, aurora, sun glare, sun, moons), cloud layers, opaque objects, terrain,
alpha-tested objects, grass, water, then particles, rain and snow, and overlays.

Water has its own pipeline: straight alpha blending, depth test "less", no depth writes, no
culling. The shader mixes the shallow and deep water colors by distance, adds the reflection
color by a Fresnel term from the view angle, and moves cheap crossed sine ripples over time.

Every splash starts the same ring as one step of a wading actor, whatever its size, because the game
handles [the ripple of a splash](../../skyrim/rendering/water.md#rain-and-wading) as such a step. The
strength of that ring, 0.4, is OpenSky's choice.
