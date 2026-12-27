---
type: Game Behaviour
title: How bodies come to rest
description: When clutter and ragdolls stop being simulated, how slow bodies are braked, and what wakes them again.
---

# How bodies come to rest

A body that rests is not simulated: it keeps its pose and costs nothing. The rule is the same for
clutter, a severed head, and the ragdoll of an actor. One Havok metre is 69.99125 units.

## When a body is still

The test compares poses. It does not look at speeds. Each body has two checks. Each check stores one
pose, the centre of mass and the rotation, and counts its passes.

| | Fast check | Slow check |
| --- | --- | --- |
| Runs every | 4/60 s | 16/60 s |
| Largest move of the centre of mass | 0.02 m (1.4 units) | 0.08 m (5.6 units) |
| Largest distance between the two unit quaternions | 0.04 (about 4.6 degrees) | 0.16 (about 18.3 degrees) |
| Passes in a row needed | 6 | 6 |
| Shortest time | 0.4 s | 1.6 s |

- A pass adds 1 to the count. The stored pose stays, so a slow creep adds up and fails in the end.
- A failure sets the count to 0 and stores the pose of now. The first check of a body that moved
  fails.
- A body is still when either count is at least 6. It may shake at any speed inside the distance.
- The limits do not depend on the size or the mass.

## Which bodies rest together

The bodies that joints and touching contacts connect form an island. Fixed bodies connect nothing.
All bodies of an island must be still, and then they rest in the same step. So one shaking hand keeps
a whole corpse awake, and a second corpse that touches it too.

A body whose NIF [deactivator](../formats/nif-rigid-body.md) byte is 0 never counts as still. All
bodies of the vanilla actor skeletons hold 1.

## The brake on slow bodies

After each of the 4 solver iterations of a step, the solver tests each body on each of the three axes:

`share = abs(speed) / linear limit + abs(spin) / angular limit`

The spin is in the body's own frame. When the share is at most 1 on all three axes, both velocities
are multiplied by the factor. When it is also at most the stop share on all three, both become 0. The
NIF solver deactivation byte picks the row:

| Level | Linear limit | Angular limit | Factor | Stop share |
| --- | --- | --- | --- | --- |
| Off (1) | none | none | 1 | none |
| Low (2) | 0.0981 m/s | 0.0962 rad/s | 0.968 | 0.05 |
| Medium (3) | 0.1668 m/s | 0.1636 rad/s | 0.953 | 0.02 |
| High (4) | 0.1962 m/s | 0.1925 rad/s | 0.94 | 0.0133 |
| Max (5) | 0.2453 m/s | 0.2406 rad/s | 0.936 | 0.01 |

All bodies of the vanilla actor skeletons use Low. Example: a hand that creeps at 0.05 m/s keeps
0.968^4, or 88% of that speed after one step of 1/60 s. Under 0.005 m/s it stops at once. The damping
of the file is much weaker: 0.1 per second takes 0.2% in the same step.

## When the game puts bodies to rest itself

- A cell's physics starts: the game simulates 4 seconds before the player sees the cell. No body
  rests during that time, and at the end every island rests at once, moving or not. Bodies of a
  reference with the flag "Don't Havok Settle" (0x20000000) do not move.
- A save is loaded: in the player's physics world, an island rests at once when all its velocities
  are within 0.001 of 0.
- Nothing puts a corpse to rest after a time. In the first 5 seconds after a kill, a helper pushes
  bodies out of walls at 1.5 m/s and keeps only those awake.

## What wakes a body

Waking one body wakes its whole island and sets all its counts to 0:

- An impulse, or a new velocity, position, or rotation: a hit, a projectile, an explosion, a push, a
  script.
- The player grabs or drags it.
- A moving body that is awake touches it. The two islands become one.
- Water that lifts it.
- A change of its motion type, such as the start or the end of a ragdoll.
- It enters the physics world. A stored corpse pose starts awake, with no velocity.
