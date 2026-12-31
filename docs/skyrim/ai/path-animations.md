---
type: Game Behaviour
title: Animations of a path
description: The turn an animation plays at the end of a path, turns on the spot, the normal turn and its rate, and how a clip moves an actor along its path.
tags: [engine, ai, animation, movement]
---

# Animations of a path

A path can start and end with an animation that turns the actor. This page holds the end of a path,
the turns on the spot, and the rules both ends share. The choice at the start is under [start-moving
animation](static-pathing-patrols.md#start-moving-animation).

## Animation at the end of a path

A walk can end with a turn that an animation plays. The game looks for one when the actor is at the
highest AI process level, the goal asks for a facing, the actor must stop there, and nothing else
keeps the actor's face on a target of its own.

```mermaid
stateDiagram-v2
    [*] --> Walking
    Walking --> Chosen: halfway along the last stretch, an idle passes
    Walking --> NormalTurn: no idle passes
    Chosen --> Waiting: at the clip's start point, clip set not ready
    Chosen --> Playing: at the clip's start point, clip set ready
    Waiting --> Playing: clip set ready
    Playing --> Done: clip ends at the goal facing
    Chosen --> Done: graph refuses the idle
    NormalTurn --> Done: facing reached
```

- The candidates come from the Path End action. The first idle is taken whose conditions pass and
  whose event gives motion from the graph's present state. There is no score. The list is read for
  any angle; its conditions decide which angles need a clip.
- An idle that gives motion only from standing is taken too. The game then waits until the actor is
  slower than 5 units a second, with no time limit.
- When the taken idle has no clip set, the actor makes the normal turn. No other idle is tried.
- The choice is made before the actor arrives, at [the middle of the last
  stretch](#the-middle-of-the-last-stretch). The [clip
  set](../animation/clip-loading.md#how-a-set-is-found) is asked for at the same time. It is not
  chosen again in the same path.
- The actor walks on to the point where the clip starts. It waits there, standing, until the set is
  ready, with no time limit.
- The actor has arrived when it is inside the goal's radius (less 1 unit) and either stands at the
  last path point or is slower than 5 units a second. This holds for a goal that asks for its exact
  place. Without that, the radius alone is enough, at any speed.
- The clip [turns the actor](#how-the-clip-moves-the-actor) to the goal facing, up to a degree or
  two. The turn stops when the clip's own turn ends; there is no test of the heading.
- No normal turn follows in the same path, also when the graph refused the idle.

### The middle of the last stretch

The place of an actor on its path is a number with a fraction: the number of the point behind it,
plus the share of the way to the next point. The choice is made at the mean of two such numbers:

- where the actor begins to follow the last stretch: at the last special point, such as a door, or
  where a start animation or a start turn left it;
- where the path comes 1 unit inside the goal's radius, also for a goal that asks for its exact
  place.

Example: a straight path of two points, 400 units long, with a goal radius of 50. It comes inside
the radius after 351 units, at 0.8775. So the choice is made at 0.439, after 175.5 units. Example
with four points, 0 to 3, and an end at 2.9: the choice is made at 1.45, 45% of the way from the
second point to the third.

An actor slower than 5 units a second chooses a little earlier: within 0.1 of that number, or within
1 unit on the ground. So on a very short path the choice is made at once, while the actor stands.
With two points and a radius of 50, that is a path of up to about 61 units.

### What the conditions read

The pathing-target conditions read these values during the choice:

| Value | On the way | Already at the goal |
| --- | --- | --- |
| Offset | 0 | 0 |
| Angle offset about Z | goal facing minus the direction of the path at its end | goal facing minus the heading |
| Target speed | 0 | 0 |
| Current speed | the walk or run speed the path asks for | the real speed along the facing |

The angle runs from 0 to 360 and grows clockwise. An actor that is already at the goal when the path
starts plays an idle for a standing actor only once it is slower than 5 units per second. A later
request for another facing at the same place is a new path at its goal, and it reads Path End again.

The walk to a [furniture](../world/furniture.md) entry point ends the same way. The goal facing is
the heading of the entry point, and the tolerance is `fFurnitureMarkerAngleTolerance` (10°). The
entry idle comes after it, and the two clip sets are asked for one by one.

In the vanilla data every Path End idle is a turn in place:

| Angle | Human event |
| --- | --- |
| 45° to 135° | `NPC_TurnRight90` |
| 135° to 180° | `NPC_TurnRight180` |
| 180° to 225° | `NPC_TurnLeft180` |
| 225° to 315° | `NPC_TurnLeft90` |

Draugr, centurions, seekers, mammoths, and trolls out of combat have only the two 180° turns, and
dragons only the two 90° turns. The roots of skeevers, dogs,
wolves, horses, and dragons also ask for a `GetMovementSpeed` of 40 or less. A walking skeever (36)
passes. A walking dog or wolf (75), horse (125), or dragon (384) does not, so these play a Path End
idle only when they already stand at the goal.

## Turns on the spot

Most turns of a standing actor are a path to its own place with a wanted heading. So they read the
Path End list first, and make the [normal turn](#the-normal-turn) when no idle passes. No turn
happens when the heading is already inside the allowed error, nor for an actor that is dead,
paralysed, knocked down, or seated, or that flies without hovering.

| Turn | Allowed error |
| --- | --- |
| At an idle marker | 1° |
| At a heading marker, or at a package's place with a heading | 5°, and 1° in combat |
| At furniture | 10° (`fFurnitureMarkerAngleTolerance`) |
| Toward a speaker or a trespasser | 5° |
| Toward a [look target](../animation/body-turn.md), once it is out of the head's reach | 5° |
| Toward the player, to take back an item | 5° |
| Toward an intruder it warns, with no bow, crossbow, or staff | the race's angular tolerance |

The [angular tolerance](../formats/race-data.md) is 5° for nearly all races. The first turn of a
warning is the turn toward a trespasser, with 5° for each race.

Some turns do not read the list. The actor then has a face target of its own and makes the normal
turn:

- a fighter that faces its enemy;
- an actor in a [UseWeapon](use-weapon-procedure.md) package, within 1° with every weapon;
- an actor that [warns](aggro-radius.md) with a bow, a crossbow, or a staff in the right hand,
  within 1°.

## The normal turn

A standing actor, and a walker with a face target, turn at the "rotate in place" rate of the
[movement type](../formats/movement-types.md). A walker that looks along its path turns at the
"rotate while moving" rate. The rate rises and falls with the angular acceleration, as the [angular
controller](../formats/movement-types.md) describes. `fActorDefaultTurningSpeed` (2π, 360° a second)
counts only for an actor without a movement type.

| Movement type | In place, walk | In place, run |
| --- | --- | --- |
| `NPC_Default_MT` | 180°/s | 180°/s |
| `NPC_Sneaking_MT` | 90°/s | 180°/s |
| `Horse_Default_MT` | 90°/s | 270°/s |
| `Wolf_Default_MT` | 180°/s | 270°/s |
| `GiantDefault_MT` | 45°/s | 90°/s |
| `Dragon_Default_MT` | 33.75°/s | 33.75°/s |
| `Mammoth_Default_MT` | 45°/s | 45°/s |

The maximum of a turn on the spot is the walk rate. One acceleration serves for speeding up and for
braking:

```text
acceleration = factor × the larger of the present turn rate and the run rate
```

The run rate is the "in place, run" rate while the wanted speed is below 5 units a second, and else
the "rotate while moving" rate.

| Turn | Factor |
| --- | --- |
| On a path that a package asks for: a walk, a walk to an idle marker, a follow, a flight | 1 ÷ the race's angular acceleration time (`RACE DATA`) |
| A plain turn on the spot | 2 |
| The path has ended or was stopped during the turn | 2 |

| Actor | Race time | Acceleration on a package's path | Plain turn |
| --- | --- | --- | --- |
| Person | 0.25 s | 720°/s² | 360°/s² |
| Horse | 0.25 s | 1080°/s² | 540°/s² |
| Wolf | 0.3 s | 900°/s² | 540°/s² |
| Draugr | 0.12 s | 1500°/s² | 360°/s² |
| Mammoth | 0.5 s | 90°/s² | 90°/s² |
| Giant | 1.0 s | 90°/s² | 180°/s² |

The actor steers and brakes to stop at the wanted heading, but only until the error is inside the
[allowed error](#turns-on-the-spot). Then the wanted heading is dropped, and the rate that is left
runs out at the factor 2. The same happens when the path ends during the turn. A new turn starts
only when the error is above the allowed error again. A fighter that faces its enemy has [its own
values](navigation.md).

A plain turn runs out just as it would have braked, so it ends on the wanted heading. A turn on a
package's path sped up faster than it runs out, so a person goes past the heading by about the
allowed error. Example with an allowed error of 5°: a person who brakes at 720°/s² still turns at
85° a second when 5° are left. Running out at 360°/s² takes 10°, so the turn ends 5° past the
heading. In a plain turn the rate at that place is 60° a second, which takes just the 5° left.

Example: a person on a package's path turns 90° in about 0.75 s and 180° in 1.25 s. A plain turn
takes 1.0 s and 1.5 s.

Example of a turn that runs out: a person's walk ends after 0.1 s, during the turn. The turn has
sped up at 720°/s² to 172°/s. It slows at 360°/s² and stops after 58°, without turning back.

During the turn the graph gets a `Speed` of 0, and `TurnDelta` with the turn rate in degrees a
second, positive to the left. It is also told when a left turn, a right turn, or no turn starts, at
1° a second.

## How the clip moves the actor

While a start or end animation plays, the path does not steer the actor, and it does not go round
others. The clip's travel and turn from the [animation data](../formats/animation-data.md) move it.
The data is that of the actor's
own project, so a man and a woman move differently in a clip of the same name. When several clips
are active, their motion is added by weight. The motion goes through the actor's
body on the ground, so walls, slopes, steps, and other bodies still count, and the clip's vertical
part is dropped. A wall can stop the actor short of its place, and the clip does not wait.

The game adds a correction, so that the clip ends at the wanted place and heading:

```text
place correction = wanted place − (place at the start + the clip's travel)
turn correction  = wanted heading − (heading at the start + the clip's turn)
```

- The correction runs between the triggers `PathTweenerStart` and `PathTweenerEnd` of the clip in
  the animation data. Without the first it starts at 0, and without the second it ends 0.1 s before
  the clip's end. Vanilla data has only `PathTweenerEnd`.
- Place and turn use the same curve. With u the share of that window that has passed, the share of
  the correction that is done is 3u² − 2u³.
- When the actor's speed at the start, or the wanted speed at the end, differs from the clip's, the
  curve also blends the speed. Then the correction done is as below, with W the length of the
  window, T the correction, and v0 and v1 the speed differences at its start and end. After the
  window the speed v1 goes on to the clip's end, and T is less by that part, so the sum stays exact.

```text
done = T × (3u² − 2u³) + W × v0 × (u − 2u² + u³) + W × v1 × (u³ − u²)
```

A start or end clip that travels more than 10 units, to a wanted place more than 10 units away, is
first turned as a whole. Its travel then points at the wanted place from the first frame, and only
the difference in length is left to correct. Example: `NPC_TurnToWalkRight90` travels 35.9 right and
10.6 back, 37.5 in all. A person who faces west and leaves to the north ends 2.4 east and 35 north
of the start, not 10.6 east.

The same formula blends the turn rate. There v0 is the actor's turn rate minus the clip's rate in
its first 1/30 s, and v1 is 0 minus the clip's rate in its last 1/30 s. An end rate below 1° a
second counts as 0. A furniture entry has 0 for both. The correction starts at once and the clip's
own turn about two frames later, so an actor can turn up to 3° the wrong way first.

Example: three turns of a woman, Hulda, with the clips of the female project:

| Clip | The clip's own turn | v0 | v1 | What is seen |
| --- | --- | --- | --- | --- |
| `NPC_TurnToWalkRight90` | even, 0 to 1.23 s | −73°/s | −73°/s | a smooth start and a smooth end |
| `NPC_TurnLeft90` | even, 0 to 1.53 s | +59°/s | 0 | a smooth start, and a stop at 60°/s |
| `NPC_TurnRight90` | even, 0.17 to 1.63 s | 0 | 0 | an even 63 to 68°/s |

The speed blend has a limit, which does not count for the turn. An actor whose speed differs from
the clip's by more than 20% of the clip's speed counts as moving at the clip's speed, in its own
direction. A speed of 0.1 or less counts as the clip's own. The same holds for the wanted speed at
the end, where less than 0.1 counts as 0.

The wanted speed at the end of a start animation is the walk or run speed the path asks for, in the
path's direction at the wanted place. It is 0 in the two cases where the [target
speed](static-pathing-patrols.md#start-moving-animation) is 0. The walk goes on with the speed the
clip ended at, and speeds up from there at the normal acceleration. Example: a woman's
`NPC_TurnToWalkRight90` ends at 39.5 units a second and her walk asks for 80. That is more than 20%
off, so she leaves the clip at 39.5, and then reaches 80 at about 370 units a second in each second.

The wanted place and heading:

| Animation | Wanted place | Wanted heading |
| --- | --- | --- |
| [Start animation](static-pathing-patrols.md#start-moving-animation) | the path point that lies the clip's travel further along the path | the path's direction there |
| Turn after a walk | the clip's own end when it is inside the goal's radius, else the edge of the radius on the way in; the goal itself when the walk must end exactly there | the goal facing |
| Turn on the spot | the clip's own end when it is inside the goal's radius, else where the actor stands | the wanted facing |
| [Furniture entry](../world/furniture.md#the-entry-point) | the seat | the seated heading |

The vanilla turns in place of people travel 0, so their place does not change.

### What ends it early

| Cause | Effect |
| --- | --- |
| A new path, also from a package, a fight, or a sit request | A request that waits is dropped, the correction stops, and the clip set is let go. The new path chooses again |
| A stop, or the actor leaves the highest AI process level | The same, without a new choice |
| A short pause of the walk while the animation waits or plays | The animation goes on |
| A short pause between the choice and the clip's start | The choice is dropped, and the normal turn follows |

A clip that already plays goes on in the graph with its own motion until the graph leaves it. The
actor keeps the heading it has reached.
