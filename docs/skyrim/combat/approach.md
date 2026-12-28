---
type: Game Behaviour
title: Combat approach
description: How a fighter in the game closes in on its target - the two advance radii, the speed in each distance band, and when it sprints.
tags: [engine, combat, combat-ai, npc, movement]
---

# Combat approach

A fighter that walks toward its target changes its speed with the distance. Far away it runs.
Near the target it slows down, so it does not run past. The game works this out from two advance
radii and three distance bands.

The values are the ones that apply in play: `Skyrim.esm` where it overrides the program's default.
The advance and the reposition of [combat movement](movement.md#out-of-range) walk
at these speeds.

## Advance radii

The game works out an inner and an outer advance radius for each fighter.

1. x = D − O.
   - D is the Defensive Mult of the combat style.
     Against a staggered target D is multiplied by `fCombatAdvanceRadiusStaggerMult`, which is
     0. So every fighter is fully offensive against a staggered target.
   - O is the style's Offensive Mult. When the fighter's combat target is the player, the style's
     Group Offensive Mult is below 1, and the group has n members, n above 1, O is multiplied by
     the larger of GroupOffensive^(n − 1) and `fCombatGroupOffensiveMultMin`, 0.1. For any other
     target the factor is not used.
   - The group is every actor in combat that has the player as its current target, saw the
     target in the last 5 s, and is within its own attack range plus 512 units of the player.
     The 5 s and the 512 units are built into the program.
2. Each radius is a blend over x: x = −1 gives `Min`, x = 0 gives `Mid`, and x = 1 gives `Max`.
   The blend is a straight line on each side of 0.
3. When x is above 0, both radii fall back to `Mid` in two cases: the fighter was last damaged
   more than `fCombatAdvanceLastDamagedThreshold`, 10 seconds, ago; or the fighter's reach and
   the reach of the target's weapon, with the radii, differ by more than the inner radius.
4. The fighter's own `reach` is added to both radii: 0.75 × its weapon's reach + both actors' radii
   ([distances](movement.md#distances)).

| Setting | Min | Mid | Max |
| --- | --- | --- | --- |
| `fCombatAdvanceInnerRadius...` | 0 | 0 | 256 |
| `fCombatAdvanceOuterRadius...` | 128 | 256 | 512 |

For example, a skeever's style has Offensive Mult 1 and Defensive Mult 0, so x = −1. Its inner
radius is its reach, and its outer radius is 128 units plus its reach.

## The path to the target

The advance and the chase run on the navmesh. Each first searches for a navmesh spot near the
target, within the inner radius plus the fighter's reach of it. The search radius is the larger of
two values, one from twice the fighter's bound radius and one from its height, each times a fixed
factor. The fighter then follows a combat path to that spot. The path ends within the inner radius
plus the reach; inside the inner radius the speed blends down to half of the base speed at
distance 0, so the fighter does not stop dead.

- The advance picks its spot by [24 bearings](movement.md#which-place) around the target. The chase
  uses `reach` without the inner radius.
- A failed path of the advance is asked for again every 0.25 s, and the advance fails after 1 s. A
  failed chase ends at once. Both times are fixed in the program.
- When another attacker already searched on the same side of the target, within an angle sector,
  the fighter reuses that result or moves on to its next step. A chase that starts within the
  combat item's short range takes the same shortcut.
- The path is searched again [on a timer](moving-paths.md#when-the-path-is-searched-again) while the
  target moves.
- Head and aim tracking turn on within 768 units + radii, also fixed in the program.

## Speed

The game uses four speed levels. Walk is 1, fast walk 1.33, jog 1.66, and run 2. On this scale
1 is the actor's walk speed and 2 its run speed, with a straight line between them. The values
are built into the program.

The approach works out its speed again every `fCombatApproachTargetUpdateTime`, 0.25 seconds,
and every `fCombatApproachTargetSlowdownUpdateTime`, 0.05 seconds, while it slows down. The
distance it uses is the larger of the straight distance and the path length that is left.

```mermaid
flowchart TD
    D[Distance to the target] --> A{"Beyond the outer radius,<br/>or the target is staggered?"}
    A -- yes --> R[Run. A sprint is allowed]
    A -- no --> B{"Beyond the inner radius + 96?"}
    B -- yes --> F["Fast walk + the target's retreat speed,<br/>at most run"]
    B -- no --> S[Slow down toward the target]
```

- The retreat speed is the part of the target's real velocity that points away from the fighter,
  in units per second. The fighter's level speed is first turned into its own units per second,
  the retreat speed is added, the sum is capped at the actor's run speed, and the result is
  turned back into the level scale.
- In the middle band, a sprint is allowed when the sum reaches the run limit.
- The slow band starts at the inner radius plus `fCombatApproachTargetSlowdownDistance`, 96
  units. Inside it the speed is a blend by distance: half the base at distance 0, the base at
  the inner radius, and the middle band's speed at the band's edge.
- The base is the larger of walk and the target's retreat speed, when the fighter moves within
  `fCombatApproachTargetSlowdownVelocityAngle`, 135 degrees, of the direction to the target.
  Otherwise the base is fast walk.
- In the slow band the fighter brakes harder: its deceleration is multiplied by
  `fCombatApproachTargetSlowdownDecelerationMult`, 10, not by `fCombatPathingDecelerationMult`,
  2. Outside it the race's acceleration, deceleration, and angular acceleration are multiplied
  by `fCombatPathingAccelerationMult`, `fCombatPathingDecelerationMult`, and
  `fCombatPathingRotationAccelerationMult`, 2 each, and the turn speed is at least 2.25 on the
  [normalized scale](../formats/movement-types.md#normalized-speed)
  ([RACE DATA](../formats/race-data.md)).
  How fighters circle, fall back, flank, and strafe comes from their
  [combat style](../formats/combat-style.md#what-the-values-change).

## Sprint

Only a fighter that advances or chases can sprint. Flanking and stalking only run.

A fighter sprints when all of these hold:

- the band allows a sprint, which means that the target is beyond the outer approach distance or
  flees;
- the INI setting `bCombatPathSprinting` in the `Combat` section is on, which is the default;
- the distance is above the fighter's greatest range, its weapon reach plus both radii, plus a stop
  range.

The stop range is `fCombatApproachTargetSprintStopRange`, 768 units. For a target that moves
away from the fighter it is `fCombatApproachTargetSprintStopMovingRange`, 0.

The test repeats on a timer. The end or failure of the combat path turns the sprint off.

These limits hold for every NPC sprint, in and out of combat. The actor must already run. The path
left must be long enough, and the heading must be close to it. The sprint stops when the rest of the
path is too short. Outside combat only [a follower of the
player](../ai/package-schedules.md#a-follower-that-sprints) sprints. One console command for testing
can also start a sprint.

No step of the rule tells a creature from an NPC. So a skeever follows it with the walk and
run speeds of its own race. Whether a race without sprint data can sprint was not checked.
