---
type: File Format
title: Movement types
description: Skyrim SE MOVT records, how an actor picks one, and how its speeds become the
  actor's walk, run, and turn rates.
tags: [format, plugin, actors, movement]
---

# Movement types

A `MOVT` record holds the speeds of one way of moving, such as `NPC_1HM_MT`. Fields: `EDID`,
`MNAM` (a name), `SPED`, `INAM`, `OBND`, and `VMAD`. The `SPED` values are in the record; the
rules for using them are below.

## SPED

11 float32 values, in this order:

| Index | Value | Default |
| --- | --- | --- |
| 1, 2 | Left walk, left run | 100, 500 |
| 3, 4 | Right walk, right run | 100, 500 |
| 5, 6 | Forward walk, forward run | 100, 500 |
| 7, 8 | Back walk, back run | 100, 500 |
| 9, 10 | Rotate in place walk, run | pi |
| 11 | Rotate while moving run | pi |

Speeds are game units per second. Rotations are radians per second, stored as they are: the
install holds values such as 3.142, 6.283, and 1.571. A record of form version 27 or lower has
10 floats, and rotate while moving run takes the rotate in place run value. `SphereDefault_MT`,
`AtronachStorm_Default`, and `NPC_Magic_MT` are such records.

`INAM` holds three thresholds: directional, movement speed, and rotation speed. Each defaults to
"none", the largest float. The game keeps them with the actor's movement data, and no reader is
known. Almost every vanilla record leaves them at none. Wolf and dog set 0.785 radians and 100,
and horses set 100 on the speed threshold.

## Which movement type an actor uses

1. The actor's behaviour graph has an integer variable `iState`. Its value picks a name from the
   graph's list of movement names.
2. That name is matched exactly against every `MOVT` `MNAM`.
3. When the race has an `MTYP` + `SPED` pair for that `MOVT`, the race's `SPED` replaces the
   record's speeds. The record's `INAM` is kept.
4. When no name matches, the game falls back by state to the race's `WKMV`, `RNMV`, `SWMV`,
   `FLMV`, `SNMV`, or `SPMV`: walk, run, swim, fly, sneak, or sprint. Without one, it uses the
   matching default object, "Default MovementType: Walk" and so on. This fallback copies the
   record's speeds without the scaling below.

A race `MTYP` counts only when a `SPED` follows it; a lone `MTYP` is dropped at load.

In the swimming state the movement vector keeps its vertical part and is turned by the actor's
pitch. The built-in swim
speed multiplier setting has no effect: only code that nothing calls reads it.

## The actor's speed table

- The eight linear speeds are multiplied by the actor's scale (the reference scale times the
  `NPC_` height), then by SpeedMult (actor value 30) / 100. A SpeedMult of 0 counts as 100.
- The rotations are not scaled.
- An over-encumbered player, whose inventory weight is above the carry weight after the carry weight
  entry point, runs at the walk speeds: each run speed takes its walk value, and rotate in place run
  takes rotate in place walk. An NPC is never over-encumbered.
- Otherwise each run speed is `max(walk, run * f)`, with
  `f = 1 - effect * (min(w, fMoveWeightMax) + fMoveWeightMin) / (fMoveWeightMax - fMoveWeightMin)`.
  `effect` is `fMoveEncumEffect` (0.3) with a weapon drawn, else `fMoveEncumEffectNoWeapon`
  (0.15). `fMoveWeightMax` is 115 and `fMoveWeightMin` is 0. `w` is the worn weight of the actor.
- The test whether an actor [runs](../combat/hit-reactions.md#a-bash) uses the speeds of this table,
  so after SpeedMult and the carried weight.
- An actor can strafe only when all four left and right speeds are above 0.

## Direction

A move in any direction mixes the four directional speeds. Normalise the direction; `x` is its
side part and `y` its forward part. The side speed is the right speed when `x >= 0`, else the
left speed. The forward speed is the forward speed when `y >= 0`, else the back speed. Then:

`speed = (|x| * side + |y| * forward) / (|x| + |y|)`

The weights are the absolute parts, not an angle. Example: a move half forward and half right,
with forward 370 and right 250, gives `(0.707 * 250 + 0.707 * 370) / 1.414 = 310` units per
second. Walk and run each use their own four speeds.

A second form starts from a wanted velocity of length `L`. Each part is clamped to its
directional speed, `min(|x| * L, side)` and `min(|y| * L, forward)`, and the result is
`(side part + forward part) / (|x| + |y|)`.

## Normalized speed

Paths and the AI ask for a speed `n` on a scale where 1 is walk and 2 is run. With walk `W` and
run `R` in the direction of travel:

| `n` | Units per second | Turn rate |
| --- | --- | --- |
| below 1 | `n * W` | `n * rotate walk` |
| 1 to below 2 | `(2 - n) * W + (n - 1) * R` | the same blend of rotate walk and run |
| 2 and above | `R` | `(n - 1) * rotate run` |

An NPC in a fight asks for walk 1, fast walk 1.33, jog 1.66, or run 2 ([combat
movement](../combat/movement.md#moving-while-something-else-runs)). An attack, a block, a cast, or a
drawn bow changes only the movement type, and so `W` and `R`. It does not change `n`.

Example: with `W` 80 and `R` 370, `n = 1.5` is 225 units per second, and `n = 3` is 370. A turn
rate below 1 degree per second counts as no turn.

## Acceleration

The race's `DATA` acceleration `A`, deceleration `D`, and angular acceleration `G` are times in
seconds ([RACE DATA](race-data.md)):

- acceleration = `max(R, speed) / A`, in units per second squared;
- deceleration = `max(R, speed) / D`;
- angular acceleration = `max(|turn rate|, T) / G`, in radians per second squared.

`T` is rotate in place run when the requested speed is below 5 units per second, or when the
actor can strafe and its graph allows it; otherwise it is rotate while moving run. A value
within 0.0001 of zero counts as 1. So a larger value ramps more slowly. The path code uses the
same numbers: it predicts a stop in `|v| / deceleration` seconds over `v^2 / (2 * deceleration)`
units.

| `A` | Acceleration with `R` = 370 | Time to run speed | In combat pathing |
| --- | --- | --- | --- |
| 1 | 370 units/s² | 1 s | 0.5 s |
| 4 | 92.5 units/s² | 4 s | 2 s |

Each frame the actor's velocity moves toward the wanted velocity:

- The velocities it can reach this frame have a speed between `speed - deceleration * dt` (at
  least 0) and `speed + acceleration * dt`, and a direction within the turn rate times `dt` of
  the current direction of travel.
- The new velocity is the current one moved in a straight line, in velocity space, toward the
  wanted one, as far as the line stays inside that set.
- With a fixed direction this is `speed = clamp(target, speed - deceleration * dt, speed +
  acceleration * dt)`.
- To reverse, the line passes through zero, so the actor slows at the deceleration until it
  stops, then speeds up the other way.
- At speed 0, a new direction more than one frame's turn away from the old direction of travel
  holds the actor still for that frame.

The heading turns with a time-optimal angle controller:

- Below 1 degree of heading error and 1 degree per second of turn rate, the turn rate is 0.
- Otherwise the rate speeds up at the angular acceleration, and brakes on the curve
  `rate = sign(error) * sqrt(2 * angular acceleration * |error|)`, so it stops on the target
  heading.
- In one frame the rate changes by at most `angular acceleration * dt`, and it never passes the
  maximum turn rate.

Example: `HorseRace` has `D` = 1 and `G` = 0.25. A horse at its run speed `R` brakes at `R / 1`
units/s², so it stops in 1 s and travels `R / 2` units on the way. Its turn rate builds up to the
full rate in a quarter of a second.

### The player on foot

The player's velocity is kept as a speed and an angle from its own facing. So a turn of the player
takes the velocity along at once, and only a change of the input goes through an acceleration.

| View | Rule |
| --- | --- |
| First person | The velocity becomes the wanted one in the same frame |
| Third person | The velocity moves straight toward the wanted one by at most `top speed / 0.25 s x dt` |

The top speed is the forward run speed of the movement type in use, after the speed multiplier and
the carried weight. It does not depend on the wish: it is the same for a walk, a step sideways, and
a stop. A sprint uses the forward run speed of the sprint type, and sneaking that of the sneak type.

Example: a top speed of 370 gives 1480 units per second squared, which is 24.7 units per second in a
frame of 1/60 s. A start to full speed takes 0.25 s.

- A wish of more than 500 units per second below the present speed counts as the present speed
  less 500 in that frame. In normal play the ramp is smaller, so this does not show.
- In the air the rule gives the wanted velocity, and the body moves 30% of the way to it in each
  physics update of the character. In water the body follows it fully.
- Root motion gives the velocity itself. The ramp starts from there when the clip ends.

In a stop the wish keeps its last direction, and its speed is 0.

In third person the wish itself is also late, by 0.14 s
([fast changes](../animation/locomotion-graph.md#fast-changes-in-third-person)).

A ridden horse uses the normal rule above, with the values of its race and its own turning. Its
direction is the input plus the heading of the camera.

## Graph variables

Each frame the game writes these behaviour graph variables from the actor's movement. It skips
them while the actor's process marks the graph as driving them.

| Variable | Value | Event when it crosses |
| --- | --- | --- |
| `Speed` | The actor's speed divided by its scale | 5 units per second: a start or stop moving event to the AI |
| `Direction` | The angle of travel against the facing, wrapped to 0 to 2 pi, divided by 2 pi | The band 0.25 to 0.75, and the band above 0 to 0.5 |
| `TurnDelta` | The turn rate times -57.2958: degrees per second, sign flipped | An absolute value of 1 |
| `TargetSpeed` | The wanted speed | |

The same pass writes `Pitch`, `Roll`, `PitchDelta`, `iWantBlock`, `bHeadTracking`,
`weaponSpeedMult`, and `leftWeaponSpeedMult`. Example: an actor moving straight back has
`Direction` 0.5. When the graph drives by root motion and `bSpeedSynced` is set, the graph's
`Speed` times the scale becomes the actor's speed, and the speed and direction come from the root
motion, unless `bIsSynced` is set.

When the movement type changes and the actor's ability to strafe changes with it, the movement
controller is told.
