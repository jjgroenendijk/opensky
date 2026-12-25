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

`EffectsHeldLightsAdapter` draws the light that an actor has equipped, by
[the game's rules](../../skyrim/formats/lighting.md#a-light-in-a-hand). The model is one of the
effect models, so its flame runs as any effect's does, and it casts no shadow. The light joins the
lights that move. A draw takes only those that reach it, before the lights of the cell. The player
has one held light, on the body in view. `openskycli game state frame` lists the held lights under
`projectileVisuals.heldLights`.

Flag `0x002` marks a light that can be carried, such as a torch. OpenSky lists it as an
inventory item with its `FULL` name, value, and weight.

## Placed lights

The light of a placed `LIGH` stands on
[the node of its model](../../skyrim/formats/lighting.md), and its shadow cone turns with that
node. A cell build resolves a `LIGH` as any other base, so its
[model](../../skyrim/formats/lighting.md#the-model-of-a-placed-light) draws, collides, and fades like
a placed object's. `puttingOutLights` marks the lights that the game switches off itself, from the
water boxes of the cell. The mesh library keeps the model of a light that is off under a cache key
of its own.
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

When a node controller moves that node or one above it, the light follows. `NodeControllerRig`
finds this out once for each mesh. The coordinator that poses the mesh then publishes the node's
place to a `LightMount`, and the scene moves the light before the frame draws. A light on a node
that stands still has no mount and costs nothing in a frame.

## Light animation

Flickering and pulsing lights follow [the game's rules](../../skyrim/formats/light-animation.md).
The renderer keeps the phases of every animated light in the scene and steps them once per frame. A
light that leaves the scene starts again when it comes back. In free flight the camera stands in for
the player. A render at a fixed time starts every phase again and takes one step of that length, so
two such renders give the same light.

The light animation is the player setting `rendering.lightAnimation`, also on the launcher's
Graphics page.
