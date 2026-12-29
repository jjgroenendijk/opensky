---
type: Subsystem
title: Combat movement
description: Which parts of the game's combat movement OpenSky's NPCs run.
tags: [engine, combat, ai, navigation]
---

# Combat movement

The game's rules are on [the Skyrim page](../../skyrim/combat/movement.md).

## In OpenSky

Every fighter with a combat style runs one movement loop, `CombatMoveLoop`, beside its attacks and
its guard. A fighter without its own style has the default one, so the loop runs for all.

- `CombatMoveLoop` is pure. It gets `CombatBehaviorInputs` and gives a `CombatMoveOrder`: a goal, a
  pace, and when the move ends. The close, ranged, and flank branches each have a file of their own.
- `CombatLoopRuntime.FighterMoves` carries an order out. It asks the mover for a path that ends
  within the tolerance of the move, and tells the loop when the walk ends or fails.
- `CombatPlaceBook` keeps the places round one target. A fighter gives its place back when its
  branch or its target changes.
- `CombatFightArea` is the sphere every fighter stays in. A goal outside it is pulled back to its
  edge.
- The search for a location to shoot from asks the navmesh for spots through the `CombatGround`
  port, so a test can give its own ground.

An archer does not run to cover yet, which is the open part of the movement loop.

`openskycli game state assist` shows the branch and the move of each fighter under `closeMoves`.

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
