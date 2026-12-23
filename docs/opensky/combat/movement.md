---
type: Subsystem
title: Combat movement
description: Which parts of the game's combat movement OpenSky's NPCs run.
tags: [engine, combat, ai, navigation]
---

# Combat movement

The game's rules are on [the Skyrim page](../../skyrim/combat/movement.md).

## In OpenSky

A melee NPC runs these parts of the close loop:

- the in-range moves ([close-range
  movement](../../skyrim/formats/combat-style.md#close-range-movement));
- the advance to a free place, and the reposition when it stands out of its place;
- the surround and the distant circle once its advance path has failed for more than 1 s, then the
  0.25 s wait.

A melee NPC whose style has the flanking flag runs the flanking loop in place of the advance and
the close moves.

An archer rolls the strafe every 0.25 s and strafes while it draws. It tries no cover, no
attack location, and no circle.

- Each move ends when the mover ends its walk, as the in-range moves do. A path that ends further
  from its point than the actor's radius or 64 units, whichever is larger, is refused.

## Unreachable targets

The game's rules are on
[combat paths](../../skyrim/ai/navigation-off-mesh.md#combat-paths).

- The mover refuses a fighter's path when the fighter or the goal stands in a cell without navmesh
  data. It also refuses one that stops short of the goal and ends within 64 units of the fighter.
- A refused advance asks again every 0.25 s while a navmesh triangle holds the fighter. After 1 s it
  fails and marks the target. While the mark is set, and for a fighter off the navmesh, the advance
  asks once and then waits for its next failure.
- `CombatLoopRuntime` keeps one mark for each fighter: the target and the advance's inner radius
  plus 0.75 of the weapon's reach. The game also adds the sizes of both bodies, but to both sides of
  each test, so the code leaves them out. The weapon choice treats a weapon that is out of range past
  the mark as out of reach, and the machine leaves out such a spell.
- Every 3 s the runtime asks the mover where a path to the target would end. The mark goes away
  when that is within both actors' radii of the target.

For example, a bandit with a sword and a bow is 600 units from a player on a rock. After 1 s its
advance fails. The sword keeps a tenth of its score, so at the next choice the bandit puts it away
and draws the bow.
