---
type: Subsystem
title: Dragon flight
description: How OpenSky chooses a flight goal, the numbers it picked without a source, and how it raises the landing event.
tags: [engine, animation, combat, player]
---

# Dragon flight

The game's flight rules are on [the Skyrim page](../../skyrim/world/dragon-flight.md).

A dragon nobody rides also flies when agent control orders a take-off. Both cases use one set of
flight rules. In both cases, the rules move the body and its behavior graph only plays the clips.

## Phases

That reading of value 5 is OpenSky's: a perch has no navmesh, so a perched dragon still counts as
flying.

The goal of each step is chosen in this order:

1. A dragon that dies in the air comes down with a crash landing.
2. A dragon under Dragonrend comes down with a hasty landing. The shout's effect raises the
   actor value `Dragon Rend`; OpenSky reads any value above 0.
3. A forced order from agent control.
4. An injured dragon in a fight lands beside its target.
5. The fight stage: air circles the target at `fCombatOrbitDistance` (4,000), perch lands on a
   perch (or hovers when none fits), and ground lands 600 units from the target, on the side
   the dragon comes from.

6. Out of a fight, the dragon's package. Each walk the package asks for becomes a flight
   target. A point is circled at 1,024 units, and it counts as reached within 1,536 units,
   measured flat. A sit procedure's furniture is a perch, which the dragon lands on. The
   arrival moves the package on, as a walk's arrival does. The last target stays after the
   package ends, so a perched dragon stays on its perch. A perched dragon whose next walk
   ends within 1,536 units of its perch, such as the walk before a shout, stays perched.
   The opening's Alduin patrols toward Helgen this way and then perches on the tower.
   Only a perch landing clip (`FlyStopPerch...`), whose graph state raises `idleChairSitting`,
   or the instant entry seats a dragon on its perch; a hasty or default landing does not
   ([the flight path](../../skyrim/world/dragon-flight.md#the-flight-path)).

[INFO] The circle radius and the arrival distance are OpenSky's numbers.

## Perches

The nearest-first order is OpenSky's. The forced `perch` order takes the nearest perch within the
search distance, whatever it faces.

## Landings

Where the tree gives no event, OpenSky raises the event of the landing kind directly.

The game does not show what sets a request. OpenSky's reading: death in the air is a
crash (UESP "Skyrim:Dragon" describes dying dragons crashing down), and Dragonrend is hasty.

## Numbers

| Number | Value | Source |
| --- | --- | --- |

| Flight height | 1,500 above the ground | OpenSky |
| Hover height | 700 above the ground | OpenSky |
| Climb rate in a take-off or hover | 500 units/s | OpenSky |
| Slowest speed after the fly stop | 300 units/s | OpenSky |
| Steering look-ahead | 0.25 s of flight | OpenSky |

The OpenSky numbers cannot be read from data. The flight height, the climb, and the landing speed
come from the game's pathing for flying actors, which no record or setting holds. They were chosen
so the clips line up with the motion.

## The behavior graph

`dragonbehavior.hkx` was stepped offline with `openskycli hkx <path> --raise <event>` (repeated).

OpenSky raises the landing event only when the dragon is less than one approach time from its
landing point.

OpenSky's step writes `TargetSpeed`, `PitchDelta`, `MoveDirZ`, `DistToGoal`, `TweenPosition`,
`TweenRotation`, and `IsOnGround`. `IsOnGround` is 1 on the ground and on a perch. The graph step
writes `Speed` and `TurnDelta` itself. The rider's `0_master.hkx` reads `PitchOffset`; OpenSky
writes the mount's climb angle there. [INFO] That reading is OpenSky's.

## Clip events

OpenSky plays `FXDragonTakeoffImpactSet` for `FlightLandingEffect`, because the game names no impact
set for it. `FlightCrashLandLoadEffect` has nothing to load in OpenSky.

## Checking it

`openskycli game debug flight <ref> takeoff|land|perch|hasty|crash` forces a flight, also for the
ridden dragon. `openskycli game state flight [<ref>]` shows each flight: phase, position, speed,
the approach, the landing request and its graph event, the perch, and the order. The ridden flight
adds a `rider` block with the locked and switched target. `state mount` shows the player's mount
with the rider's orders and the breath step.
