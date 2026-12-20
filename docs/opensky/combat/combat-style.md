---
type: Subsystem
title: Combat style records in OpenSky
description: How OpenSky uses combat styles in close-range movement, attack, and block loops.
tags: [format, plugin, combat]
---

# Combat style records in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/combat-style.md).

## Actors

Through a template, an actor follows the "Use AI Data" template flag (0x0010) for its combat
style. The Creation Kit shows Combat Style on the AI Data tab of the actor window, so OpenSky
uses that flag. This choice is not confirmed against the running game.

## What OpenSky builds

OpenSky rolls the attack chance every 0.25 s in reach, with the staggered-target and last-attack
terms. A melee actor with a combat style runs the in-range moves: back off, circle, and fall back,
with their chances, angles, distances, and waits. The surround, distant circle, places,
reposition, and strafe are built ([combat movement](movement.md#in-opensky)).

A move has arrived within 32 units of its point, and fails after 5 s; a target moves away above
1 unit a second. These values are OpenSky's
([unverified combat values](unverified-values.md)).

A styled actor runs the block loop and bashes
([combat blocking](blocking.md#in-opensky)).

The flanking flag runs the [flanking loop](movement.md#in-opensky).

`openskycli game state assist` lists each styled fighter's move under `closeMoves`, and its guard
and bashes under `guards`.
