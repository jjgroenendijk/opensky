---
type: Subsystem
title: Danger avoidance
description: How OpenSky finds the threats a fighter dodges, and how the dodge step runs.
tags: [engine, ai, combat, explosions, projectiles]
---

# Danger avoidance

The game's rules are on [the Skyrim page](../../skyrim/ai/danger-avoidance.md).

One list of threats serves a whole combat step. It holds each projectile in flight, each flame and
beam, and each damaged object that may explode soon and has a body in the world. A damage event asks
the script bridge once what lies ahead of the object: its next explosive stages and the damage left
to them.

A fighter's dodge runs in the movement part of its combat step. While it sidesteps, its movement
loop starts over in each step. While it stands still for a shot, the state of the loop is kept, and
the same walk is asked for again afterwards. A walk to a weapon on the ground comes before a dodge.
A fighter that ran away before its sidestep looks for a new way to run.

A ward uses the same shapes, without beams
([a dangerous projectile](../../skyrim/combat/npc-casting.md#a-dangerous-projectile)).

`openskycli game state assist` shows the list under `danger.threats`, and under `danger.watches`
each fighter's last `score`, the `dodgePoint`, the `dodgeSeconds` left, the count of `dodges`, and
the count of `stands`.
