---
type: Game Behaviour
title: Dragon flight
description: How a dragon takes off, circles, hovers, perches, and lands in the game, and how its behavior graph, effects, and conditions follow.
tags: [game, animation, combat, player]
---

# Dragon flight

A dragon flies in three cases. A dragon nobody rides flies when its fight is in the air stage
([combat behaviour](../combat/behavior.md#flying-combat)), or when its package sends it into the
air ([package flight](dragon-package-flight.md)). A dragon the player rides flies from the moment
the rider is seated ([riding](riding.md)).

## Phases

The phases are the `GetFlyingState` values:

| Value | Phase | What the dragon does |
| --- | --- | --- |
| 0 | On the ground | Walks with its packages and mover |
| 1 | Taking off | Climbs to its flight height; the speed grows to the cruise speed |
| 2 | Cruising | Flies round a centre, along a patrol, or straight to a point |
| 3 | Hovering | Stops in the air and turns to face a point |
| 4 | Landing | Flies to a landing point and comes down |
| 5 | Perched | Sits on a perch: a word wall, a tower, or a rock |
| 6 | Grab | Catches a target in flight and carries it ([dragon grab](dragon-grab.md)) |

`GetIsFlying` and `Actor.IsFlying` are 1 in phases 1 to 6. The value becomes 0 at `FlightLanded`,
when the approach clip ends and the touchdown starts. A perch has no navmesh, so a perched dragon
still counts as flying.

`IsFlyingMountPatrolQueued` (732) and `IsFlyingMountFastTravelling` (733) are about the player's
ridden dragon only. 732 is 1 while an order waits: a landing, a flight, or the return to the travel
point. 733 is 1 during a flight, also one that starts by itself
([waiting orders](dragon-riding.md#waiting-orders-and-the-travel-point)).

`SetAllowFlying(false)` stops new flight orders. For an enabled dragon in the air, not in combat
and in the player's worldspace, it also orders a landing near the player. An interior keeps a
dragon on the ground. A dead dragon on the ground does not take off again.

A death in phases 1 to 6 is held back, the same way as in a [kill
move](../animation/paired-animations.md#the-player-as-the-victim). When the phase goes from 0 to
a flying phase, the hold starts, and a death asked for in flight is only noted. Its 15 s timer is
paused while the dragon flies. The hold ends when the phase goes to 0 from any phase other than
4, at `FlightLandEnd` after a landing, and on a resurrect or a reload. If a death was tried, the
dragon then dies, on the ground, with the player as killer, through the normal death path. No
rule sets a land request or a crash request because of a death; the dragon comes down through its
normal combat landing.

`GetIsInjured` is 1 when health is below the race's injured health share. `DragonRace` sets it to 0.35.

## Perches

A perch is a piece of furniture with the `MNAM` flag `0x04000000`, such as `DragonPerchTower`
(`0x01E595`), `DragonPerchRockL02` (`0x0AA934`), and the word wall perch `DragonPerchWordwall`
(`0x01CC4A`). Its seat gives the feet and the facing.

In the perch stage of a fight, the dragon lands on a perch that is within
`fCombatLandingSearchDistance` (6,000) of the target and faces it within
`fCombatPerchMaxTargetAngle` (75°). A perched dragon sits until the goal changes, then raises
`TakeOff`.

## Landings

The game lands a dragon with the action `ActionFlyStop`. Its idle tree `FlyStopRootDragon`
picks the graph event. The landing path builder does not take the first match: it collects every
idle whose conditions pass, and keeps the first whose way stays above the stored maximum
heights, or else the last
([dragon landing](dragon-landing.md#candidates)). The children of `FlyStopRootDragon`, in order:

| Child | Condition | Event |
| --- | --- | --- |
| `FlyStopPerchRoot` | `GetIsID` on the Target, joined with OR, for five perch furniture bases | None; its children `FlyStopPerchLakeDive`, `FlyStopPerchRockL02`, `FlyStopPerchAmp`, `FlyStopPerchTower`, `FlyStopPerchTowerAttack` |
| `FlyStopCrashHasty` | `GetIsHastyLandRequest` == 1 | `FlyStopHasty` |
| `FlyStopCrashHastyVertical` | `GetIsHastyLandRequest` == 1 | `FlyStopHastyVertical` |
| `FlyStopCrash` | `GetIsCrashLandRequest` == 1 | `FlyStopCrash` |
| `FlyStopInjured` | `GetIsInjured` == 1, and no hasty or crash request | `FlyStopInjured` |
| `FlyStopInjuredSafe` | As `FlyStopInjured` | `FlyStopInjuredSafe` |
| `FlyStopHastyAlways` | `IsInList` `DragonAlwaysCombatLandsList` == 1 | None; its children `FlyStopHastyAlwaysDefault` (`FlyStopHasty`), then `FlystopHastyAlwaysVertical` (`FlyStopHastyVertical`) |
| `FlyStopDefault` | Not in `DragonAlwaysCombatLandsList`, not injured, and no hasty or crash request | `FlyStopDefault` |
| `FlyStopDefaultSafe` | As `FlyStopDefault` | `FlyStopDefaultSafe` |

The Target of these conditions is the furniture the dragon's sit step recorded, not the landing
goal. Without a recorded furniture the Target is none, and every perch branch fails.

Every child but `FlyStopPerchRoot` also tests `IsFurnitureAnimType` 1 == 0 on the dragon. That
function reads the furniture the sit step recorded, also before the dragon sits
([condition functions](../scripting/condition-functions.md)). A perch with the sit flag, such as
`DragonPerchTower`, gives 1, so for a dragon whose Sit package targets it only the perch branch
is left. Without a perch branch for that base, no candidate is left and the landing is refused.
Under each perch idle the default child comes before the vertical one, so
`FlyStopPerchTowerDefault` is tried before `FlyStopPerchTowerVertical`.

`DragonAlwaysCombatLandsList` holds Alduin's quest dragons, such as `MQ101Alduin`,
`MQ106Alduin`, `MQ206Alduin`, and `MQ304Alduin`.

A landing request (hasty or crash) runs the fly stop at once, without a landing path.
`GetIsHastyLandRequest` and `GetIsCrashLandRequest` are 1 for that dragon until it touches down.
A land request has a type: 0 normal, 1 hasty, 2 crash, 3 ridden mount. The two conditions read
only the current request:

- Crash: the landing reference's base is the Dragon Crash Zone Marker. The combat land step and
  the package land-at step set it.
- Hasty: only the combat ground attack sets it. The dragon lands at its target's position.

No other cause, such as a Dragonrend shout, a death, or a script, sets either request. The
program never reads the Dragonrend actor value, so any effect of Dragonrend comes from data:
magic effects, scripts, and conditions.

The combat ground attack requests a landing path to its target's position. Its chance is the
combat style's flight ground attack chance. Its time is random between
`fCombatGroundAttackTimeMin` and lerp(style ground attack time, `fCombatGroundAttackTimeMin`,
`fCombatGroundAttackTimeMax`). Skyrim.esm sets the two settings to 8 and 17; without the file
they are 7.5 and 15.

The `Safe` names, such as `FlyStopDefaultSafe` and `FlyStopInjuredSafe`, are only the vertical
approach clips (default, injured, and hover). The game picks them with its clearance test and
does not search for a safe spot. The combat land step uses a forced landing marker if there is
one, at any distance. Only the script native `SetForcedLandingMarker` sets that marker. Otherwise
it uses the nearest Land Zone or Crash Zone marker in range that is not disabled or deleted. In
range means a flat (x, y) distance below 6000, the combat landing-zone distance, a setting that
Skyrim.esm does not hold. The land-far branch has no limit, and land-nearby uses the landing
search distance, also 6000 by default. It searches from the player's position when the dragon is
injured, and from the dragon's own position when it is not. Land-nearby uses the navmesh
point under the dragon, or
the player's position when the dragon is injured.

## Numbers

| Number | Value | Source |
| --- | --- | --- |
| Cruise speed | 7,400 units/s | `Dragon_Flying_MT` forward run speed (`MOVT` `SPED`), the `TargetSpeed` with no path gait, for a dragon with a graph |
| Speed on a package path | 2,000 units/s | A package path always has a gait. It is walk, unless the package or an earlier order set run |
| Turn rate in flight | $`\pi / 2`$ rad/s | `Dragon_Flying_MT` rotate in place; `fFlyingActorDefaultTurningSpeed` agrees |
| Turn rate in a hover | $`\pi / 4`$ rad/s | `Dragon_Hovering_MT` rotate in place |
| Take-off time | 5 s | Length of the clip `mttakeoff45.hkx` |
| Arrival radius at a perch | 50 | `fAIMarkerDestinationRadius`; 25 without the setting |
| Orbit distance | 4,000 | `fCombatOrbitDistance`; 6,000 without the setting |
| Perch search distance | 6,000 | `fCombatLandingSearchDistance` |
| Perch angle | 75° | `fCombatPerchMaxTargetAngle` |
| Breath inhale | 1 s | Length of the clip `shout_flightinhale.hkx` |

The dragon movement types have a 40-byte `SPED`, 10 floats ([records](../formats/records.md)).
`Dragon_Flying_MT` runs at 7,400.

## The behavior graph

`dragonbehavior.hkx` was stepped offline, raising events one after another, to find which event
moves it where:

| Event | From | To |
| --- | --- | --- |
| `TakeOff` | `ST_Ground` or a perch idle | `ST_TakeOff`, then `ST_Flight` by itself after the clip |
| `HoverStart` | `ST_Flight` | `ST_Hover` |
| `HoverStop` | `ST_Hover` | `ST_Flight` |
| `FlyStopDefault` | `ST_Flight` | `ST_Land`: the approach clip, then the touchdown, then `ST_Ground` |
| `FlyStopHasty` | `ST_Flight` | The short touchdown |
| `FlyStopCrash` | `ST_Flight` | The crash slide along the ground |
| `FlyStopInjured` | `ST_Flight` | The injured touchdown |
| `FlyStopPerchTower` | `ST_Flight` | The tower landing, then `ST_Perch_Tower_Idle` |
| `FlyStopPerchRockL02` | `ST_Flight` | The rock landing, then its perch idle |
| `shoutStart` | `ST_Flight` | The breath inhale |
| `shoutRelease` | The inhale | The exhale; the spell fires on `Voice_SpellFire_Event` |

In `ST_Perch_TowerAttack_SmashBite`, which `PerchTowerAttackSmashBite` enters from the
tower-attack perch states, the graph raises `Open` as the state starts. The perch the dragon sits
on hears it: at Helgen it is the tower wall `dunCGTowerHole01REF`, which collapses ([furniture
graphs](furniture.md#the-furniture-graph)).

`FlyStartRequest` and `FlyStartRequestVertical` do not leave `ST_Ground`. `FlyStopDefault` and
`FlyStopHasty` do nothing in `ST_Hover`, so a landing from a hover first raises `HoverStop`, and the
landing starts at `FlightCruising`. `FlyStopHasty` does nothing in `ST_TakeOff` either. `TakeOff`
does nothing in `ST_Land`, the touchdown included, and works in a ground stagger. The approach clip
runs for its own length, so `DistToGoal` does not time it. The landing order is set earlier, so
`GetFlyingState` is 4 for the whole descent. From that point the landing cannot be called off:
`TakeOff` in `ST_Land` does not stop the touchdown.

`staggerStart` and the other hit events are on the page about [hits on a flying
dragon](dragon-hits.md).

## What the game gives the graph

In the game the dragon's graph does the smoothing, the speed changes, and the banking. The game
only writes targets and rates into the graph, every frame, for every actor. None of them is
smoothed before it is written:

| Variable | Value |
| --- | --- |
| `Speed` | The current speed in units/s; crossing 5 sends a start or stop notice |
| `TargetSpeed` | The speed the AI wants, in units/s, not smoothed (below) |
| `Pitch`, `Roll` | The body's pitch and roll, in degrees |
| `PitchDelta` | The pitch rate, in degrees/s |
| `TurnDelta` | Minus the heading rate, in degrees/s, so positive turns left; crossing 1 sends a turn-left, turn-right, or turn-stop notice |
| `Direction` | The heading of travel against the facing, 0 to 1 |
| `TimeDelta` | The frame time |

In flight `TargetSpeed` comes from the movement type's forward speeds and the path gait $`g`$.
With no gait it is the forward run speed $`v_\text{run}`$, 7,400 for `Dragon_Flying_MT`. With a gait
it is $`g \cdot v_\text{walk}`$ for $`g \le 1`$, a blend from walk to run for $`1 < g \le 2`$, and
$`(g - 1) \cdot v_\text{run}`$ above 2. The speed along the flight curve is the actor's movement
speed: the graph's `Speed` times the actor scale when the graph sets `bSpeedSynced`, else what the
movement controller works out.

In every flight state except 0 (not flying) and 5, the game also writes `MovementDirection`, the
unit vector of the current velocity. The program never writes `MoveDirZ`. The graph works it out
from `MovementDirection`, and `FlightPitchBlendTarget` is the size of `MoveDirZ`.
While its movement controller follows a landing, hover, or grab path, it writes `DistToGoal`, the
units left on the path, with `HasTweenSpeed` true and `TweenSpeed` the path's speed. In every
other case `HasTweenSpeed` is false, so also in phase 6, which starts at the end of the grab path.

The graph then sets, from those values:

- the target speed, `TargetSpeed` kept between 0 and a top speed that falls as
  $`|\text{TurnDelta}| + |\text{PitchDelta}|`$ grows, evenly from 7,500 to 2,500 between 0 and 25
  degrees per second, so a dragon at walk speed never slows in a turn; within 2,048 units of a
  landing it takes the tween speed;
- the speed, moved toward the target by the graph's acceleration and deceleration, less a drag
  of $`0.5 \cdot \text{Speed}^2 \cdot \text{Drag} \cdot 0.00001`$ per second; flap, glide, or
  feather follows from how the speed compares with the target;
- the bank, a blend of the bank clips by a smoothed `TurnDelta`; and the spine twist, by a
  smoothed `PitchDelta` kept within ±25.

So any frame-to-frame noise in `TurnDelta`, `PitchDelta`, `TargetSpeed`, or the direction of
travel shows at once as jitter in the bank, the wing beats, and the twist. The graph's `Speed`,
times the actor's scale, is the speed the dragon moves at when the graph sets `bSpeedSynced`.

## The flight path

A flying dragon follows a curve. The curve only steers it: it gives the wanted heading and pitch,
and the body moves by its own speed along its own facing.

The curve is one Bezier curve over all of its control points, at most 8:

1. the dragon's position;
2. a lead point, $`2r`$ ahead along its forward direction, so the curve leaves along the
   heading. The radius $`r`$ is the race's flight radius times the actor's scale
   ([race data](../formats/race-data.md));
3. at most 6 next points of the path. A curve stops at the path's goal, so it never runs on
   into the point past it.

The curve is measured at 256 even steps, and a distance along it is looked up in that table. Each
frame the distance grows by speed times frame time. The chord of the curve at that distance gives
the wanted heading, $`\operatorname{atan2}(x, y)`$, and the wanted pitch,
$`-\operatorname{atan2}(z, \sqrt{x^2 + y^2})`$, with roll 0.
A new curve is built only when the dragon has flown the whole length of the old one, from where it
is then, with the next points. A path is complete when the dragon has flown the whole curve that
ends on its last point. The follower itself has no arrival radius, never fails a path, and never
asks for it to be planned again. A package step can replace the path sooner by a test of its own,
as a patrol does ([package flight](dragon-package-flight.md#patrol)). A dragon that has flown its
last point and gets no new path keeps its last direction, its pitch included. When the planning of a
new path fails, the old curve is removed too, and the dragon also flies straight on, at the gait of
its package.

A path to a patrol marker and an orbit path get the same curve points as a landing path: steps of
$`2r`$, with one more point $`2r`$ past the end of the whole path ([path to the approach
point](dragon-landing.md#path-to-the-approach-point)).

The orientation turns toward the wanted one along the shortest arc by the fraction

```math
\min\left(\min\left(\frac{v}{v_\text{top}},\ 1\right) \cdot 9 \cdot \Delta t,\ 1\right)
```

So it closes in at 9 per second at full speed, and at about 2.4 per second at walk speed. The turn
rate is capped by the movement type's turn-in-place speed; only an actor without one uses
`fFlyingActorDefaultTurningSpeed` in flight. In phases 1 to 4 the character controller flies; in
phases 0 and 5 it walks, so a perched dragon stands on the perch's collision.

A path's goal is raised to at least the highest ground or obstacle at the goal plus the radius.
An orbit path puts its points on a circle round the centre. For an orbit radius $`R`$ and the
flight radius $`r`$:

- There are $`n = \max(3, \lceil R / r \rceil)`$ angles. They start from the dragon's own heading at
  the moment the path is built, and go clockwise as seen from above. The path keeps every second
  point: the 1st, the 3rd, the 5th, and so on.
- Each point's height is the higher of the centre's height and the ground + $`r`$. Then every
  point is raised to at least the mean height of all $`n`$ points.
- When the dragon is farther than $`R + 2r`$ from the centre, the path starts at the nearest
  point farther than $`3r`$ from the dragon. Otherwise it starts at the point with the smallest turn
  among the points farther than $`3r`$. These distances are flat, without the height.
- The points follow each other clockwise. The order reverses, near and far, when the turn from the
  dragon's heading to the first point is negative, to the left.
- At the High and Middle-high levels each kept point is a goal of its own, so the dragon flies a
  curve of steps from one to the next ([orbit](dragon-package-flight.md#the-curve-of-an-orbit)). At
  the lower levels an orbit flies no circle ([without 3D](dragon-package-flight.md#without-3d)).
- The path ends at its last kept point, so the circle is not closed.

Example: $`R = 3{,}000`$ and $`r = 1{,}000`$ give 3 angles, 120° apart, and 2 points, at 0° and 240°
from the dragon's heading.

The radius and the height of an Orbit package are on the [package flight
page](dragon-package-flight.md#orbit). When the player's mount is farther than $`\sqrt{2}`$ times
the largest radius from the centre, its path also moves sideways toward lower ground, and its extra
height is drawn from two INI values, 200 (lowest) and 400 (highest). No other path does this.

```mermaid
flowchart TD
    A[Sit package with perch furniture] --> R[Record the perch as the dragon's furniture]
    R --> B{Low process and within fAIMarkerDestinationRadius?}
    B -- yes --> P[Phase 5 at once]
    B -- no --> Q{Cruising?}
    Q -- no --> S[Ask for the stand-up package]
    S --> Q
    Q -- yes --> C[Land-at-furniture order: pick the landing clip from ActionFlyStop]
    C --> D[Approach point = perch - clip travel, turned to the perch heading]
    D --> E[Fly the curve to the approach point]
    E --> F[Path flown: phase 4, run ActionFlyStop, set the tween target]
    F --> G[Clip and tweener carry the dragon onto the perch]
    G --> P2[FlightPerching: phase 5, idleChairSitting: sit state 3]
```

The landing path, the approach clips, the tween, and the take-off are in
[dragon landing and take-off](dragon-landing.md).

The clips set the phase with these events:

| Event | `GetFlyingState` |
| --- | --- |
| `FlightTakeOff` | 1 |
| `FlightCruising` | 2 |
| `FlightHovering` | 3 |
| `FlightLanding` | 4 |
| `FlightPerching` | 5 |
| `FlightLanded` | 0 |

`FlightLandEnd` only ends the "landing in progress" mark; the phase stays.

For a landing the program sets 4 first, then runs the action, and does not read the result. When the
graph refuses the action, the phase stays 4, and the dragon keeps its last direction. There is no
time limit and no test of the ground. The landing step builds a landing only in phase 2, which
avoids this.

The names come from the [actor response file](../formats/actor-responses.md), which has no line
for `FlightLand`. `FlightAction` sets 6, the state of a [grab](dragon-grab.md), and the game also
sets 6 itself when the dragon reaches the grab's start point. The game sets other phases itself
too: 4 on the fly stop, 3 when `ActionHoverStart` is refused, 0 on an instant landing, and 5 when
a Sit package's place set-up puts a flyer on its perch, such as on an Enable, or when a
low-process Sit step is within `fAIMarkerDestinationRadius` of it. A [cruise
start](dragon-package-flight.md#the-cruise-start) sets 2. A take-off order does not change the
phase; the graph's events do. A high-process sit step sets no phase: cruising, it gives a
land-at-furniture order; otherwise it asks for the stand-up package, except while the dragon
lands or already runs that package.

The stand-up package is the built-in "Get Up from Chair/Bed" package, given only in high
processing; in lower processing the actor is forced out of its furniture at once. Its Target is
the recorded furniture. For a dragon that can fly (`Injured` false, flying allowed, Health above
0) and a perch or no Target, it orders a take-off in phases 0, 3, and 5, waits in phase 1, and
ends in phase 2. A dragon that may not fly stays where it is, and the next Sit step asks again.
Any other actor plays its exit through `ActionActivate`. A flyer at a perch never takes the
ordinary furniture entry, at any distance.

The Sit step of a package succeeds only on an update where the dragon is seated: sit state 3 on
the furniture it recorded. Until then the Sit step goes on with the order or the stand-up
package. So a dragon that touched down with a hasty or default clip never finishes the Sit
step, and a Shout step after it in a Sequence never runs.

A dragon sits on a perch only through its graph. Entering a perch state raises `FlightPerching`
(phase 5) and `idleChairSitting`, whose chair enter sets sit state 3 at once, on the furniture the
sit step recorded. That change from 0 to 3 links the perch's graph
([furniture graphs](furniture.md#the-furniture-graph)). A hasty or default landing on a perch
leaves sit state 0 and flying state 0: the dragon is not seated. The next update asks for the
stand-up package, which makes a dragon that can fly take off. Cruising again, it gets a new
land-at order, picks the same clip, and lands the same way. This repeats until the package
changes or the instant entry ([furniture](furniture-instant-entry.md)) seats it.
`EnterTowerAttackInstant` needs the instant entry.

Entering phase 1 sets the roll to 0 and keeps the heading.

## Clip events

`DragonActorScript` registers for `DragonLandEffect`, `DragonTakeoffEffect`, the wing and tail
attack events, and the crash landing start, and plays the camera shake and impacts itself. The
game reads the events no script registers for:

- `FlightLandingEffect`, on the wing beats of the approach clips: dust on the ground under the
  dragon.

- `FlightForcefulLandStart`, `FlightCrashLandStart`, and `FlightCrashLandEnd`: the touchdown. A
  landing dragon ends its flight on the ground under it. On a perch these are ignored; the dragon
  ends on the perch. A default and an injured landing send the first, a crash landing the second. A
  hasty landing sends none of them.

## Far away

A dragon's graph runs at any distance from the camera. A far graph takes fewer and longer steps:
one every frame up to 400 units, then from 0.08 to 0.25 seconds apart, growing evenly up to 800
units, and 0.25 seconds beyond that or out of view. The distance is scaled by the camera's field
of view, with 80° as the base. A late step gets all the time that was skipped, so a clip loses
nothing. INI values can change these numbers or turn the longer steps off.

The dragon still moves every frame. A dragon at the High level that has no 3D or no graph does not
move at all. Dragons at the lower levels move without a graph
([package flight](dragon-package-flight.md#without-3d)).
