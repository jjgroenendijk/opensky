---
type: Subsystem
title: Interior lighting records
description: How OpenSky merges lighting templates, burns torches, fades and filters placed lights, and animates them.
tags: [format, plugin, cell, lighting, fog]
---

# Interior lighting records

The record layouts and the game's lighting rules are on
[the Skyrim page](../../skyrim/formats/lighting.md). This page holds what OpenSky does with
them.

## Lighting templates

When one source is missing a value, OpenSky uses the other source.

## Carried lights

OpenSky burns the player's torch by the game's rule. It sets the full time back on equip, when
a save loads, and when the player stops swimming.

Flag `0x002` marks a light that can be carried, such as a torch. OpenSky lists it as an
inventory item with its `FULL` name, value, and weight.

## Placed lights

OpenSky adds `XRDS` to the radius, skips a light with a dimmer below 0.05, and fades each light
by the camera distance as above; a reference with header flag `0x10000` does not fade. An
exterior's lights fade by its worldspace's lighting template, else by 3500 and 4000. While the
lighting of one room blends into the next, the two fade distances blend too. Each draw
takes at most 7 point lights. A
portal-strict light lights a draw only when the draw's room is the light's room or shares a
portal with it; a draw that spans rooms takes it. A reference with flag `0x20000` adds no light
to terrain. OpenSky draws every light except one that is off by default. A negative light takes its
colour away from the sum of a draw's lights, and the sum never goes below 0. A shadow spotlight
lights only its cone ([point light shadows](shadows.md#point-light-shadows)). A
light with one casts shadows, so it does not light an effect shape
([effect shapes](nif-materials.md#effect-shapes)).

## Light animation

OpenSky reads the period as seconds per cycle, and a slow flag doubles it. A flickering light
gets smooth random brightness and moves by up to the movement amplitude. A pulsing light follows
a sine wave. The brightness swings by the intensity amplitude, clamped to 0 to 1. [WARNING] The
curve shapes, the period unit, and the slow factor are OpenSky choices, not checked against the
game. The game clamps the stored period to 0 to 1, so seconds per cycle is likely wrong.

The light animation is the player setting `rendering.lightAnimation`, also on the launcher's
Graphics page.
