---
type: Subsystem
title: Bump reactions
description: How OpenSky reads the bump reaction settings, its touch margin, and its timers.
tags: [engine, ai, packages, dialogue]
---

# Bump reactions

The game's rules are on [the Skyrim page](../../skyrim/combat/bump-reactions.md).
The CK wiki names the settings without a use, so the order of the steps is OpenSky's reading.

## What counts as a bump

The two capsules overlap on the ground with 4 units of room (OpenSky's).

The player's mount bumps for the player while the player rides.

## The steps

The timers run on the scene
clock: game seconds over the timescale. A reaction is not saved; a load drops it.
