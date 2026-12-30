---
type: Subsystem
title: Dragon flight
description: How OpenSky chooses a flight goal, moves a dragon by its rules and its graph, the
  numbers it picked without a source, and how it raises the landing event.
tags: [engine, animation, combat, player]
---

# Dragon flight

The game's flight rules are on [the Skyrim page](../../skyrim/world/dragon-flight.md).

A dragon nobody rides also flies when agent control orders a take-off. Both cases use one set of
flight rules. While it cruises, the rules steer the body along its curve at the speed the graph
syncs (`Speed` times the scale while `bSpeedSynced` is set), or at the forward walk speed without a
graph. During a take-off and after the fly stop, the graph's root travel moves the body. The
graph's `FlightCruising`, `FlightPerching`, and `FlightLanded` events end those phases.

## Phases

That reading of value 5 is OpenSky's: a perch has no navmesh, so a perched dragon still counts as
flying.

The goal of each step is chosen in this order:

1. A forced order from agent control.
2. An injured dragon in a fight takes the combat land step: the forced landing marker, else the
   nearest land or crash zone marker within 6,000 units of the player, flat, else the ground
   under the player. The markers are the placed `DragonMarker` (`0138C0`) and
   `DragonMarkerCrashStrip` (`03DF55`) references; a crash strip asks for a crash landing.
3. The fight stage: air circles the target at `fCombatOrbitDistance` (4,000), perch lands on a
   perch (or hovers when none fits), and ground is the ground attack, a hasty landing on the
   target. An air stage ends on a perch by the style's perch chance, else in a ground attack
   by its ground attack chance, else in another air stage. A ground attack lasts a random
   time from `fCombatGroundAttackTimeMin` up to the style's lerp.
4. Out of a fight, the dragon's package. A Travel, and a Patrol to an ordinary marker, walk the
   dragon by [the game's rules](../../skyrim/world/dragon-package-flight.md#travel). In the air the
   walk waits until the dragon has landed. Out of a perch, the dragon stands where the perch is and
   walks from there. A patrol's Sky Marker is flown to by [the same
   page's rules](../../skyrim/world/dragon-package-flight.md#patrol), and an Orbit is flown by
   [its own](../../skyrim/world/dragon-package-flight.md#orbit). For a Hover the dragon flies to
   the hover point and hovers there. The point of any other procedure is circled at a
   radius drawn from 3,000 to 3,500 units, 1,000 above the point, and it counts as reached within
   the radius + 512 units, measured flat. A sit procedure's furniture is a perch, which the
   dragon lands on. The arrival moves the package on, as a walk's arrival does. The last target
   stays after the package ends, so a perched dragon stays on its perch. A perched dragon whose
   next walk ends within 1,536 units of its perch, such as the walk before a shout, stays
   perched. Only a perch landing clip (`FlyStopPerch...`), whose graph state raises
   `idleChairSitting`, or the instant entry seats a dragon on its perch; a hasty or default
   landing does not ([the flight path](../../skyrim/world/dragon-flight.md#the-flight-path)).

A death asked for while the dragon flies only notes the attempt. The flight coordinator kills
the dragon, with the player as killer, once it is on the ground. The arrival distance and the
radius draw's seed are OpenSky's.

A dragon whose 3D has just appeared, with a patrol at a Sky Marker, an Orbit, or a Hover, starts at
the marker, the centre, or the hover point in phase 2. With a Hover it hovers from its next step on.
Its graph may still load then. Until the graph runs, the dragon stands still and gets no
event, so no `FlyStartCruise` and no `TakeOff` is lost. A dragon whose graph cannot load flies by
the rules alone.

A save keeps whether each loaded dragon flies. After a load a flying one cruises on from its saved
place, and its graph gets the cruise start again, because the graph is not in the save. One on the
ground makes no cruise start. A dragon that took off, landed, or perched starts as one whose 3D has
just appeared.

## Perches

The nearest-first order is OpenSky's. The forced `perch` order takes the nearest perch within the
search distance, whatever it faces.

## Landings

Where the tree gives no event, OpenSky raises the event of the landing kind directly. Only a
forced order sets a hasty or crash request.

The landing path is the game's curve of $`2r`$ steps with one more point $`2r`$ past the approach
point, each point raised above the stored maximum heights. An orbit uses the same curve from each
kept point to the next ([rules and
example](../../skyrim/world/dragon-package-flight.md#the-curve-of-an-orbit)). A dragon that flies
without its graph moves at the walk speed, so its orbit is built for that speed. With a graph it is
built for the speed of the dragon's gait: walk on a package path, run in a fight. The dragon steers
at the point $`2r`$ ahead on its curve.

## Numbers

| Number | Value | Source |
| --- | --- | --- |
| Flight height | 1,500 above the ground | OpenSky |
| Hover height | 700 above the ground | OpenSky |
| Climb rate in a take-off or hover | 500 units/s | OpenSky |
| Slowest speed after the fly stop | 300 units/s | OpenSky |

The OpenSky numbers cannot be read from data. The flight height, the climb, and the landing speed
come from the game's pathing for flying actors, which no record or setting holds. They were chosen
so the clips line up with the motion. They apply only when the dragon runs no graph.

## The behavior graph

`dragonbehavior.hkx` was stepped offline with `openskycli hkx <path> --raise <event>` (repeated).

OpenSky raises the landing event only when the dragon is less than one approach time from its
landing point.

OpenSky's step writes `TargetSpeed`, `PitchDelta`, `DistToGoal`, `TweenPosition`,
`TweenRotation`, `TweenEntryDirection`, `HasTweenSpeed`, and `IsOnGround`, then `TweenSpeed`
while it follows a landing path and `MovementDirection` in the air. `IsOnGround` is 1 on the
ground and on a perch. The graph step writes `Speed` and `TurnDelta` itself. The rider's
`0_master.hkx` reads `PitchOffset`; OpenSky writes the mount's climb angle there. [INFO] That
reading is OpenSky's.

## Clip events

OpenSky plays `FXDragonTakeoffImpactSet` for `FlightLandingEffect`, because the game names no
impact set for it. `FlightCrashLandLoadEffect` has nothing to load in OpenSky.

## Checking it

`openskycli game debug flight <ref> takeoff|land|perch|hasty|crash` forces a flight, also for the
ridden dragon. `openskycli game state flight [<ref>]` shows each flight: phase, position, speed,
the approach, the landing request and its graph event, the perch, and the order. The ridden flight
adds a `rider` block with the locked and switched target. `state mount` shows the player's mount
with the rider's orders and the breath step.
