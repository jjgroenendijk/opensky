---
type: Game Behaviour
title: Dragon landing and take-off
description: How a flying dragon's landing path, approach clip, and tween bring it onto a perch or
  the ground, and how it takes off.
tags: [game, actors, animation, ai]
---

# Dragon landing and take-off

A flying dragon lands and takes off through clips and a tweener in its behaviour graph. The
game builds the path and writes the tween target ([dragon flight](dragon-flight.md)).

## Landing

The landing path does not end at the landing point. It ends at the approach point, where the
landing clip starts. The path builder picks the clip once, when it builds the path, and keeps
the chosen idle and its flat speed with the landing; a save keeps both.

The land-at order builds no path itself. The request is built in the land-at step, on the
first update where the dragon cruises (`GetFlyingState` 2) and no landing is under way. Each
order builds a new request, and nothing of an earlier one is kept. A new land-at order also
clears a landing path that is still in progress.

```mermaid
flowchart TD
    A[Collect the ActionFlyStop idles whose conditions pass] --> B{Any?}
    B -- no --> R[The landing is refused]
    B -- yes --> C[Next candidate]
    C --> D{Is it the last one?}
    D -- yes --> K[Keep it, untested]
    D -- no --> E[Approach point from the clip's travel]
    E --> F{Every test point clears the maximum heights?}
    F -- yes --> K
    F -- no --> C
```

### Candidates

The builder walks the idle tree under `ActionFlyStop` depth first: a node, then its children in
sibling order. A node whose conditions fail is skipped with everything below it. Every passing
node with an animation event joins the list; a node without one, such as `FlyStopPerchRoot`, only
gates its children. This differs from an ambient idle, where the first passing child wins ([idle
runtime](../animation/idle-runtime.md#selection)). The dragon is the subject; the Target is the
perch it heads for.

For each candidate the builder predicts which clips the graph plays when the idle's event is
raised from the current state. A machine entered on the way is predicted in the state it starts
in; a machine already active keeps its state. A machine with no transition for the event goes on
into its active state, and its active clips count too. Only a blender that is entered copies its
bound variables; a blender already active keeps its current weights. Blenders are followed with
their weights, and a child with weight 0 is dropped. The candidate's travel is the sum of those
clips' root travel from the motion data in `animationdatasinglefile.txt`, each times its weight
(a mirrored clip has its right part negated), times the actor's scale. Its length is the longest
clip duration divided by that clip generator's own playback speed; no parent speed counts. Its
flat speed is the flat travel divided by the length, or 0 for a length of 0.

The approach blenders are parametric and cyclic, over 0 to 1, with their blend parameter bound to
`TweenEntryDirection`. The builder writes no variable first, so the graph's current value counts.
Every fly start writes 0, the instant cruise on an Enable included, and so does a take-off whose
path ends in phase 0 or 5. The fly stop writes its own value, and a hover start writes (landing
heading − dragon heading) / 2π, which stays through the hover stop. So after a take-off the value
is 0, and an earlier landing's value never reaches the next landing. A value at or past either
end of the range counts as 0, so an untouched blender (authored 1.0) plays the straight clip.
Each child sits at its own position (0, 0.25, 0.49 or 0.499, 0.5, 0.75). For a value `p`:

- between two children, the upper child gets `(p - lower) / (upper - lower)` and the lower the
  rest;
- past the last child, the blend wraps to the first: the first child gets
  `(p - last) / ((first - 0) + (1 - last))` and the last the rest;
- on a child's position, that child gets all of it.

Example: `p` = 0.9 gives the straight clip 0.6 and Left90 0.4.

The landing heading `h` is the perch reference's rotation about the vertical axis. Without a
perch it is the flat direction from where the dragon is when the path starts to the landing
point. After a ground search that faces the goal, it is the direction from the spot found to the
original goal. The dragon's current heading never counts.

The travel is (right, forward, up) in the clip's frame. Forward is where the dragon faces at the
landing heading, and right is 90 degrees clockwise from it. In console headings (0 is north,
clockwise), the travel turns into the world as:

- world x = right · cos `h` + forward · sin `h`;
- world y = forward · cos `h` − right · sin `h`;
- world z = up.

The approach point is the landing point minus that world travel.

### Clearance test

The test casts nothing and ignores collision, actors, and the perch furniture. It compares
heights against the stored maximum heights of the worldspace.

The radius `r` is fixed when the path request is set up. While the dragon flies
(`GetFlyingState` 1 to 4), it is the race's flight radius times the actor's scale. The scale is
the reference scale (`XSCL`) times the race height for the actor's sex (`RACE` `DATA`) times the
`NPC_` height; the two heights count only for an `NPC_` base. In flying state 0 or 5 it is half
of the larger of 32 and the X extent of the actor's bounds times its scale, so at least 16. A
request never set up this way keeps 35. Alduin (`AlduinRace`, flight radius 400, every height
1.0) has `r` = 400. A land-at request is only set up in phase 2, so a perch landing always uses
the flight radius. Alduin's bounds radius would be 320: the skeleton's bounding box and the
`NPC_` `OBND` both give an X extent of 640.

The heights come from the worldspace of the dragon's location when the request is set up.

For each candidate but the last:

1. The direction `d` is the normalised travel, from the approach point toward the landing point.
2. The cut-back distance is `r`, or `2r / |d.z|` when `|d.z|` is above 0.0001: `2r` for a
   vertical clip, about `2.83r` for a 45 degree clip.
3. The end point is the landing point moved back along `d` by the cut-back distance, so the last
   stretch near the landing point is never tested.
4. The end point is tested first. When it fails, nothing else is tested. Then the points from
   the approach point toward the end point, every `r` units: `k = 0` to `floor(length / r)`.
   The test stops at the first point that fails.

A candidate with no travel (length up to 0.000001) has no direction, so the cut-back is `r` and
the approach point, the end point, and the landing point are one point. That point is tested.
Points above and below the perch get the same test; nothing compares against the perch's own
height.

A point passes when its height is at least the highest stored maximum height around it, plus
`r`. Equal passes. The area is a square in world units:

- Its half size `H` is the whole part of `r`, rounded up to a multiple of 128. For `r` = 400,
  `H` = 512.
- The samples run from the point's whole-number x and y minus `H` to plus `H`, both ends
  included, every 128 units: (2`H` / 128 + 1)² samples, 81 for `H` = 512.
- Each sample reads the one square it falls in. A cell the worldspace holds in memory with its
  own `MHDT` answers from that grid
  ([world records](../formats/world-records.md#how-the-game-uses-the-cell-extras)). Any other
  point, a held cell without `MHDT` included, reads the worldspace's coarse grid
  ([world records](../formats/world-records.md#how-the-game-uses-the-worldspace-extras)).
- A sample outside the coarse grid's bounds repeats the last height read in the same test. When
  the worldspace has no coarse grid at all, the sample adds nothing.

When no sample gives a height, the highest is minus infinity and the point passes. In an
interior every point passes. `LAND` heights are never read.

Nothing else is tested when a candidate is chosen: no ray or shape cast, no line from the
dragon to the approach point, no check of the perch's own square, and no turn limit. The turn
each candidate needs is worked out but not used.

When no candidate passes, the last one is kept without a test. The landing is refused only when
no idle passes its conditions, or when a ground search finds no spot.

A dragon in low or middle-low processing builds no such path. It keeps the first candidate that
both passes the clearance test and has no travel, or else the last one, and keeps the perch
itself as the goal.

### Path to the approach point

In high or middle-high processing, once the clip is chosen, the path from the dragon to the
approach point is rebuilt as a curve of steps. Each step is `L = 2r` long, where `r` is the
request radius: the race's flight radius times the scale for a cruising dragon, 400 for Alduin.
A dragon within 0.1 units of the approach point gets no curve.

The most one step turns is `T = turn rate × L / max(L, speed)`:

- The turn rate is the rotate speed of the flight movement type, π/2 per second for
  `Dragon_Flying_MT` at walk and run. A dragon with no turn rate, or a rate of 0, uses π/2.
- The speed is the larger of the movement type's forward speed at the dragon's speed level
  (2,000 at walk, 7,400 at run for `Dragon_Flying_MT`) and the dragon's current speed.
- Heading and pitch share `T`. The larger error is limited to ±`T`. The other is limited to
  ±(`T` minus what the first used), but never to less than ±`T`/4.

Example: with `r` = 400, `T` is 36° per step at a speed of 2,000, and about 9.7° at 7,400.

```mermaid
flowchart TD
    A[Start at the dragon, facing its heading and pitch] --> B[First step straight ahead]
    B --> C[Away steps: turn toward the direction from the approach point to the start]
    C --> D[Steps that turn toward the approach point]
    D --> E{Away steps done and within 4r of the approach point?}
    E -- yes --> OK[Keep the curve]
    E -- no --> F{Past the approach point, or a third step that comes no closer?}
    F -- no --> D
    F -- yes --> G{Was this the attempt with 10 away steps?}
    G -- no --> H[One more away step, speed × 0.75 but at least L] --> A
    G -- yes --> X[Give up: one point L straight ahead]
```

- Each point is raised to at least the ground height plus `r`, and the facing is then aimed at
  the raised point.
- An attempt starts with no away step. It starts with one when the straight distance to the
  approach point is at most `4r` and the dragon faces away from it by more than `T`.
- The attempt succeeds once its away steps are done and the last point is within `4r` of the
  approach point. This is tested before each step toward the approach point. So when the first step
  ends that near, the curve needs no other step.
- An attempt fails when a point crosses the plane through the approach point at right angles to
  the line from the start to the approach point. It also fails when, after the flat distance has
  shrunk once, a third step does not shrink it. These steps are counted in total, and away steps
  do not count.
- A curve that ends closer than `2r` to the approach point loses its last point, as long as one
  point stays. A curve stops growing at more than 8,192 points.
- When the dragon gives up, the path flies a straight line from the one point to the approach
  point.
- When the approach point is lower than the start, a smoothing pass runs from the end back to the
  start. A point lower than the point after it takes the mean height of its two neighbours.

The finished path is the dragon's position, the curve points, the approach point, and one more point
`2r` past the approach point along the last leg, at least `r` above the ground. A landing path uses
neither the random extra height nor the sideways move toward lower ground of the ridden mount's far
orbit. A path to a patrol marker follows the same rules ([the flight
path](dragon-flight.md#the-flight-path)). An orbit path follows them once for each of its points
([orbit](dragon-package-flight.md#the-curve-of-an-orbit)). A perch landing and a ground landing use
the same rules; only the approach point and its heading differ.

The landing hands over to the approach clip when the dragon has flown the whole curve that ends
on the approach point (phase 4, `ActionFlyStop`). There is no arrival radius, and nothing checks
that the dragon is at the approach point. While it follows the path there is no time limit,
distance rule, or lap count, and the path is never planned again. The land-at step builds a new
path only when the path is gone or failed, or a new land order cleared it.

### Approach clips

The approach clips have these end travels (right, forward, up); every touchdown clip has none:

| Clip | Travel | Length |
| --- | --- | --- |
| `CLIP_Land_Default_Vertical_Approach`, and its Left90, Right90, Left180, Right180 | (0, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach` | (0, 2,048, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Left90` | (−2,048, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Right90` | (2,048, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Left180`, `_Right180` | (0, −2,048, −2,048) | 4.33 s |
| `CLIP_Land_Injured_Approach` | (0, 2,048, −2,048) | 1.33 s |
| `CLIP_Land_Injured_Approach` Right90, Left90 | (±2,048, 0, −2,048) | 1.33 s |
| `CLIP_Land_Injured_Approach` Right180, Left180 | (0, −2,048, −2,048) | 1.83 s |
| `CLIP_Land_Injured_Vertical_Approach`, and its turns | (0, 0, −2,048) | 1.33 s |
| `CLIP_Land_Hasty_Approach` | (0, 2,048, −2,048) | 1.33 s |
| `CLIP_Land_Hasty_Approach` Right90, Left90 | (±2,048, 0, −2,048) | 1.83 s |
| `CLIP_Land_Hasty_Approach` Right180, Left180 | (0, −2,048, −2,048) | 2.33 s |
| `CLIP_Land_Hasty_Vertical_Approach`, and its turns | (0, 0, −2,048) | 1.33 s |
| `CLIP_Land_Perch_TowerAttack` | (0, 2,048, −2,048) | 1.33 s |

The tower landing states reuse the injured approach blenders: `ST_Land_Perch_Tower_Approach`
plays `BLD_Land_Injured_Approach`, and `ST_Land_Perch_Tower_Vertical_Approach` plays
`BLD_Land_Injured_Vertical_Approach`. That is why `FlightCrashLandLoadEffect` fires on
`FlyStopPerchTower`. Their touchdown clips `CLIP_Land_Perch_Tower_Touchdown` and
`CLIP_Land_Perch_Tower_Vertical_Touchdown` both play `MTLandVertical_Tower.HKX` (1.333 s) with
no travel, and `BSTweenerModifier_Land_Perch` reads `TweenPosition` and `TweenRotation`.

For a perch, the goal is the furniture reference's own position and its rotation about the
vertical axis. A ground landing with a search radius first looks for a clear spot; when it
finds none, the landing is refused. The landing point, later `TweenPosition`, is kept before the
goal becomes the approach point.

When the path is flown, the game sets phase 4, runs `ActionFlyStop`, and sets the tween target:

| Variable | Value |
| --- | --- |
| `TweenPosition` | The landing point: the perch position |
| `TweenRotation` | The landing heading |
| `TweenEntryDirection` | The landing heading minus the dragon's heading, wrapped to 0 to 2π, divided by 2π |
| `TweenSpeed` | The stored flat speed of the chosen clip |

Each `BLD_Land_*_Approach` blender, and both `BLD_Hover_Enter_*` blenders, blend their straight,
right 90, right 180, left 180, and left 90 clips by `TweenEntryDirection`. The clip's root motion
and the graph's tweener (`BSTweenerModifier_Land_Perch`, `BSTweenerModifier_Tweening`) then carry
the dragon to `TweenPosition` and `TweenRotation`. For a grab, `BSTweenerModifier_FlightGrab` does
the same while `bAllowFlightKillGrabTween` is set; while `bTweenUpdate` is true on a grab path,
the game writes `TweenPosition` to the grabbed actor's position each frame, and `TweenRotation`
to the heading toward it when it is more than 0.1 units away. On
`FlightCrashLandStart` during a landing the game puts the dragon on the landing point with the
landing heading at once.

`fAIMarkerDestinationRadius` is 25 in the program and 50 in `Skyrim.esm`, so 50 applies. It is
the arrival radius of the sit step's path, times 10 while the actor is in phases 1 to 4. Within
it of its perch, a low-process dragon that can fly goes straight to phase 5; a high-process one
lands by the landing order. A dragon that cannot fly walks.
The graph slows down from `DistToGoal` and `TweenSpeed`: it goes to the feather stop when the
tween speed is below 5, the goal is within 2,048 units, and the speed is above 500.

### The events of a landing

| Moment | Event | Phase |
| --- | --- | --- |
| The approach clip starts | `FlightLanding` | 4 |
| The approach ends, in a hasty landing after about 1.3 s | `FlightLanded` | 0 |
| The feet hit the ground | `DragonForcefulLandEffect` | 0 |
| The touchdown clip ends, and `ST_Ground` starts | `FlightLandEnd` | 0 |

A perch landing sends `FlightPerching` at its end, which sets 5, and no `FlightLanded`. A hit cannot
cut off a landing ([hits on a flying dragon](dragon-hits.md)). `TakeOff` during the touchdown is
lost, although the phase is 0 by then.

## Take-off

The order itself needs no 3D and no graph, and it does not change the phase: `FlightTakeOff` and
`FlightCruising` from the clip set 1 and 2. The result of the action is not read. An action that
reaches no graph is lost, and nothing keeps it for later. `FlyStartCruise` starts no take-off. It
is the [cruise start](dragon-package-flight.md#the-cruise-start) of a dragon that is already in
the air.

A take-off path has no length: it starts and ends where the dragon is. Its builder collects the
`ActionHoverStop` idles for a hovering dragon (`GetFlyingState` 3), else the `ActionFlyStart`
idles, the same way as a landing, and predicts their clips the same way. Then it tests them
with these differences:

| | Landing | Take-off |
| --- | --- | --- |
| Condition Target | The furniture its sit step recorded; none when no sit step recorded one | None, so a condition on the Target fails |
| Heading | The landing heading | The dragon's own heading |
| Radius | Flight radius while flying, else the bounds | Always the flight radius times the scale |
| Tested way | Approach point to landing point minus the cut-back | Start plus the cut-back to start plus the whole travel |
| Cut-back | `r`, or `2r / abs(d.z)` | The same for `ActionFlyStart`; always `r` for `ActionHoverStop` |
| Kept | The idle and its flat speed | The idle only |

As for a landing, the end point is tested first, then a point every `r` units from the start of
the tested way, and the last candidate is kept untested. The `ActionFlyStart` children, in order,
are `FlyStartPerch` and `FlyStartPerchVertical` (`GetFlyingState` == 5), `FlyStartHover` (3),
`FlyStartCruise` (2), then `FlyStartTakeOff` and `FlyStartTakeOffVertical` (`GetFlyingState` !=
5). Each pair gives `TakeOff` before `TakeOff_Vertical`, so a dragon under a roof leaves straight
up. The `ActionHoverStop` children are `HoverStop`, then `HoverStopVertical`. Then the game runs
the action and sets the tween target to the dragon's own position and heading. The clip's root
motion moves the dragon, and the first curve starts when the next path does. A take-off from a
perch works the same way.
