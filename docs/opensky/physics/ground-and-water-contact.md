---
type: Subsystem
title: Ground and water contact
description: How OpenSky moves a swimmer and a water walker by the game's rules.
tags: [engine, movement, collision, water, swimming, game-behaviour]
---

# Ground and water contact

The game's rules are on [the Skyrim page](../../skyrim/physics/ground-and-water-contact.md). The
capsule, the collision queries, and OpenSky's own values are on the [walk
mode](../world/walk-mode.md) page.

## Swimming depth

OpenSky moves every swimmer by these rules, with the camera pitch as the player's look pitch.
A jump counts as
at the surface up to a submersion of 0.71, because a resting swimmer sinks just past 0.7. A
swimming actor with the horse keyword never asks for a downward speed, so it keeps its depth.
