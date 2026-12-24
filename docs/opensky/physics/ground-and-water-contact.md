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
Gravity and the push on a water walker take one fixed step of 1/120 s, not one frame. A swimming
actor with the horse keyword never asks for a downward speed, so it keeps its depth.

A water walker counts as grounded while the water carries it, so nothing treats it as in the air:
its graph walks, and it can rest and travel. An NPC water walker looks level, so it keeps its
depth above the 10-unit line.
