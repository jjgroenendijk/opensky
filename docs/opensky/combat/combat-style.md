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

An actor whose template chain names no style, and whose package names none, fights by the
default object `CSTY`, which is `DefaultCombatstyle` in the vanilla game. So every actor runs the
moves and loops below.

## What OpenSky builds

OpenSky rolls the attack chance every 0.25 s in reach, with the staggered-target and last-attack
terms. A melee actor runs the in-range moves: back off, circle, and fall back,
with their chances, angles, distances, and waits. The surround, distant circle, places,
reposition, and strafe are built ([combat movement](movement.md#in-opensky)).

A move ends when the NPC mover ends its walk. The machine reads the point the walk heads for, and
from it ends a circle or cancels a fallback early, as the
[Skyrim page](../../skyrim/formats/combat-style.md#close-range-movement) says. The per-fighter
distance is the sum of both actors' radii, and a target moves away above 1 unit a second
([unverified combat values](unverified-values.md)).

Every actor runs the block loop and bashes
([combat blocking](blocking.md#in-opensky)).

The flanking flag runs the [flanking loop](movement.md#in-opensky).

`openskycli game state assist` lists each fighter's move under `closeMoves`, and its guard
and bashes under `guards`.
