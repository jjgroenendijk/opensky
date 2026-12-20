---
type: Subsystem
title: Combat movement
description: Which parts of the game's combat movement OpenSky's NPCs run.
tags: [engine, combat, ai, navigation]
---

# Combat movement

The game's rules are on [the Skyrim page](../../skyrim/combat/movement.md).

## In OpenSky

A melee NPC with a combat style runs these parts of the close loop:

- the in-range moves ([close-range movement](../../skyrim/formats/combat-style.md#close-range-movement));
- the advance to a free place, and the reposition when it stands out of its place;
- the surround and the distant circle once its advance path has failed for more than 1 s, then the
  0.25 s wait.

A melee NPC whose style has the flanking flag runs the flanking loop in place of the advance and
the close moves.

A styled archer rolls the strafe every 0.25 s and strafes while it draws. It tries no cover, no
attack location, and no circle.

- Each move has arrived within 32 units of its point and fails after 5 s, as the in-range moves do.
