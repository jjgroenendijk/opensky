---
type: Subsystem
title: Celestial sky
description: How OpenSky draws the sun, moons, stars, and aurora, how it reads the sun visibility test, and where it guesses.
tags: [engine, rendering, sky, weather]
---

# Celestial sky

The game's rules are on [the Skyrim page](../../skyrim/sky/celestial-sky.md).
Interiors and frames without weather keep the fixed camera sun.

## The sun's visibility

OpenSky draws the test card after the opaque world and counts its samples twice, once
with no depth test and once with it; the glare reads the counts one frame later.
`openskycli game state time` shows `sky.sunVisibility` and `sky.sunGlare`.

## Moons

OpenSky keeps the same running angle and shown phase for each moon, for the whole run of the
app. A load, a new game, and the way out of an interior show a phase they find new at once. "Stars
hidden" means the weather's star colour is black. A render without a running game, such as an
offscreen frame, places the moons as on the first update of a new sky.
`openskycli game state time` shows each moon's `pathDegrees` and `phase` under `sky.moons`.

## Stars and aurora

For "Follows Sun Position" (`0x20`), OpenSky turns the model about the up axis by the sun's bearing
from east; that reading of the flag is a guess.

## Drawing

The sky gradient goes by the height of the view ray above the horizon, not by the place on the
screen. It mixes the weather's horizon, sky-lower, and sky-upper colours with the weights of the
[game's dome rings](../../skyrim/sky/celestial-sky.md#the-games-sky-dome), in a straight line
between two rings. The alpha of the lowest rings blends the gradient into black, and below the
horizon the sky is black, also when the camera looks down. The sky draws before the land, so land
and water cover it.

A star or aurora shape shades as any effect mesh does: base colour, greyscale palette, view-angle
falloff, and vertex colour and alpha ([NIF materials](../rendering/nif-materials.md)). The stars
instead use the game's star shading, as the Skyrim page describes.

A moon card skips the soft fade and
the scene light, since nothing lies behind the sky.

The models and textures load off the main actor. Until they land, that object does not draw.
`openskycli game state time` shows the sun, the light, the moons, the auroras, and the drawn object
count under `sky`. `openskycli render --weather <WTHR> --time-of-day <hour>` prints the same in its
`[INFO] sky` line.

A sky mesh's shader controllers play on the renderer's animation time, so the aurora streaks
scroll ([shader property controllers](../rendering/nif-controllers.md#shader-property-controllers)).

`openskycli game state time` shows the moon glare colour as `sky.moonGlare`.
