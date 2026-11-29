---
type: Subsystem
title: Dragon flight
description: How a dragon takes off, circles, hovers, perches, and lands, on its own in a fight and under the player, and how its behavior graph, effects, and conditions follow.
tags: [engine, animation, combat, player]
---

# Dragon flight

A dragon flies in two cases. A dragon nobody rides flies when its fight is in the air stage
([combat behaviour](combat-behavior.md#flying-combat)), or when agent control orders a
take-off. A dragon the player rides flies from the moment the rider is seated
([riding](riding.md)). Both use one set of flight rules. In both cases, the rules move the
body and its behavior graph only plays the clips.

## Phases

The phases are the `GetFlyingState` values
(<https://ck.uesp.net/wiki/GetFlyingState_-_Actor>):

| Value | Phase | What the dragon does |
| --- | --- | --- |
| 0 | On the ground | Walks with its packages and mover |
| 1 | Taking off | Climbs to its flight height; the speed grows to the cruise speed |
| 2 | Cruising | Flies round a centre: the target in a fight, else where it took off |
| 3 | Hovering | Stops in the air and turns to face a point |
| 4 | Landing | Flies to a landing point and comes down |
| 5 | Perched | Sits on a perch: a word wall, a tower, or a rock |

`GetIsFlying` and `Actor.IsFlying` are 1 in phases 1 to 5. The CK wiki says the value becomes 0
when the landing animation on the ground completes. A perch has no navmesh, so a perched dragon
still counts as flying. [INFO] That reading of value 5 is OpenSky's.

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

[INFO] The circle radius and the arrival distance are OpenSky's numbers.

`SetAllowFlying(false)` and an interior keep a dragon on the ground. A dead dragon on the ground
does not take off again.

`GetIsInjured` is 1 when health is below the race's injured health share
(<https://ck.uesp.net/wiki/GetIsInjured>). `DragonRace` sets it to 0.35.

## Perches

A perch is a piece of furniture with the `MNAM` flag `0x04000000`, such as `DragonPerchTower`
(`0x01E595`), `DragonPerchRockL02` (`0x0AA934`), and the word wall perch `DragonPerchWordwall`
(`0x01CC4A`). Its seat gives the feet and the facing.

In the perch stage of a fight, the dragon lands on the nearest perch that is within
`fCombatLandingSearchDistance` (6,000) of the target and faces it within
`fCombatPerchMaxTargetAngle` (75°). [INFO] The nearest-first order is OpenSky's. The forced
`perch` order takes the nearest perch within the search distance, whatever it faces. A perched
dragon sits until the goal changes, then raises `TakeOff`.

## Landings

The engine lands a dragon with the action `ActionFlyStop`. Its idle tree `FlyStopRootDragon`
picks the graph event. OpenSky runs that tree through the idle selector, so the order and the
conditions are the game's own. The main children, in order; the first match wins:

| Child | Condition | Event |
| --- | --- | --- |
| `FlyStopPerchRoot` | `GetIsID` on the perch furniture | `FlyStopPerchTower`, `FlyStopPerchRockL02`, ... |
| `FlyStopCrashHasty` | `GetIsHastyLandRequest` == 1 | `FlyStopHasty` |
| `FlyStopCrash` | `GetIsCrashLandRequest` == 1 | `FlyStopCrash` |
| `FlyStopInjured` | `GetIsInjured` == 1 | `FlyStopInjured` |
| `FlyStopHastyAlways` | `IsInList` `DragonAlwaysCombatLandsList` | `FlyStopHasty` |
| `FlyStopDefault` | none | `FlyStopDefault` |

The tree also holds `FlyStopCrashHastyVertical`, `FlyStopInjuredSafe`, and
`FlyStopDefaultSafe`. Each child also tests `IsFurnitureAnimType` == 0. Where the tree gives no
event, OpenSky raises the event of the landing kind directly.

A landing request (hasty or crash) runs the fly stop at once, without a landing path.
`GetIsHastyLandRequest` and `GetIsCrashLandRequest` are 1 for that dragon until it touches down.
[INFO] The game does not show what sets a request. OpenSky's reading: death in the air is a
crash (UESP "Skyrim:Dragon" describes dying dragons crashing down), and Dragonrend is hasty.

## Numbers

| Number | Value | Source |
| --- | --- | --- |
| Cruise speed | 2,000 units/s | `Dragon_Flying_MT` forward walk speed (`MOVT` `SPED`) |
| Turn rate in flight | π/2 rad/s | `Dragon_Flying_MT` rotate in place; `fFlyingActorDefaultTurningSpeed` agrees |
| Turn rate in a hover | π/4 rad/s | `Dragon_Hovering_MT` rotate in place |
| Take-off time | 5 s | Length of the clip `mttakeoff45.hkx` |
| Arrival radius | 50 | `fAIMarkerDestinationRadius`; 25 without the setting |
| Orbit distance | 4,000 | `fCombatOrbitDistance`; 6,000 without the setting |
| Perch search distance | 6,000 | `fCombatLandingSearchDistance` |
| Perch angle | 75° | `fCombatPerchMaxTargetAngle` |
| Breath inhale | 1 s | Length of the clip `shout_flightinhale.hkx` |
| Flight height | 1,500 above the ground | OpenSky |
| Hover height | 700 above the ground | OpenSky |
| Climb rate in a take-off or hover | 500 units/s | OpenSky |
| Slowest speed after the fly stop | 300 units/s | OpenSky |
| Steering look-ahead | 0.25 s of flight | OpenSky |

The dragon movement types have a 40-byte `SPED`, 10 floats
([records](../formats/records.md)). `Dragon_Flying_MT` runs at 7,400; OpenSky flies at the walk
speed, because circling at 7,400 needs a turn circle wider than the orbit.

The OpenSky numbers cannot be read from data. The flight height, the climb, and the landing speed
come from the game's pathing for flying actors, which no record or setting holds. They were chosen
so the clips line up with the motion.

## The behavior graph

`dragonbehavior.hkx` was stepped offline with `openskycli hkx <path> --raise <event>` (repeated) to
find which event moves it where:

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

`FlyStartRequest` and `FlyStartRequestVertical` do not leave `ST_Ground`. `FlyStopDefault` does
nothing in `ST_Hover`, so a landing from a hover first raises `HoverStop`. The approach clip runs
for its own length, so `DistToGoal` does not time it. OpenSky therefore raises the landing event
only when the dragon is less than one approach time from its landing point. The landing order is
set earlier, so `GetFlyingState` is 4 for the whole descent. From that point the landing cannot be
called off: `TakeOff` in `ST_Land` does not stop the touchdown.

Each step writes `TargetSpeed`, `PitchDelta`, `MoveDirZ`, `DistToGoal`, `TweenPosition`,
`TweenRotation`, and `IsOnGround`. `IsOnGround` is 1 on the ground and on a perch. The graph step
writes `Speed` and `TurnDelta` itself. The rider's `0_master.hkx` reads `PitchOffset`; OpenSky
writes the mount's climb angle there. [INFO] That reading is OpenSky's.

## What the game gives the graph

In the game the dragon's graph does the smoothing, the speed changes, and the banking. The engine
only writes targets and rates into the graph, every frame, for every actor:

| Variable | Value |
| --- | --- |
| `Speed` | The current speed in units/s; crossing 5 sends a start or stop notice |
| `TargetSpeed` | The speed the AI wants, in units/s, not smoothed |
| `Pitch`, `Roll` | The body's pitch and roll, in degrees |
| `PitchDelta` | The pitch rate, in degrees/s |
| `TurnDelta` | Minus the heading rate, in degrees/s, so positive turns left; crossing 1 sends a notice |
| `Direction` | The heading of travel against the facing, 0 to 1 |
| `TimeDelta` | The frame time |

In flight (phases 1 to 4) the engine also writes `MovementDirection`, the unit vector of travel.
The graph works out `MoveDirZ` from it, and `FlightPitchBlendTarget` is the size of `MoveDirZ`.
On a landing, hover, or grab path it writes `DistToGoal`, the units left on the path, with
`HasTweenSpeed` true and `TweenSpeed` the path's speed; on any other path `HasTweenSpeed` is false.

The graph then sets, from those values:

- the target speed, `TargetSpeed` kept between 0 and a top speed that falls as
  `|TurnDelta| + |PitchDelta|` grows; within 2,048 units of a landing it takes the tween speed;
- the speed, moved toward the target by the graph's acceleration and deceleration, less a drag
  of `0.5 × Speed² × Drag × 0.00001` per second; flap, glide, or feather follows from how the
  speed compares with the target;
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
2. a lead point, `2 × radius` ahead along its forward direction, so the curve leaves along the
   heading. The radius is the race's flight radius times the actor's scale
   ([race data](../formats/race-data.md));
3. the next points of the path, up to the path's last point.

The curve is measured at 256 even steps, and a distance along it is looked up in that table. Each
frame the distance grows by speed times frame time. The chord of the curve at that distance gives
the wanted heading, `atan2(x, y)`, and the wanted pitch, `-atan2(z, flat length)`, with roll 0.
A new curve is built only when the dragon has flown the whole length of the old one, from where it
is then, with the next points.

The orientation turns toward the wanted one along the shortest arc by the fraction
`min(speed / top speed, 1) × 9 × frame time`, at most 1. So it closes in at 9 per second at
full speed. The turn rate is capped by the movement type's turn-in-place speed; only an actor
without one uses `fFlyingActorDefaultTurningSpeed` in flight. In phases 1 to 4 the character
controller flies; in phases 0 and 5 it walks, so a perched dragon stands on the perch's collision.

A path's goal is raised to at least the highest ground or obstacle at the goal plus the radius.
An orbit path puts its points on a circle round the centre.

```mermaid
flowchart TD
    A[Sit package with perch furniture] --> B{Within fAIMarkerDestinationRadius?}
    B -- yes --> P[Phase 5 at once]
    B -- no --> C[Phase 2: pick the landing clip from ActionFlyStop]
    C --> D[Approach point = perch - clip travel, turned to the perch heading]
    D --> E[Fly the curve to the approach point]
    E --> F[Path flown: phase 4, run ActionFlyStop, set the tween target]
    F --> G[Clip and tweener carry the dragon onto the perch]
    G --> P2[FlightPerching: phase 5]
```

### Landing

The landing path does not end at the landing point. The path builder looks at the idles
`ActionFlyStop` would pick and measures each clip's root travel: its offset, its turn, its
length, and its flat speed (flat distance divided by length). The landing heading is the perch's
heading, or without a perch the flat direction from the start to the goal. The approach point is
the landing point minus the clip's travel, turned into the landing heading. The first clip whose
way from the approach point is clear is kept. The path is built to the approach point.

For a perch, the goal is the furniture reference's own position and its rotation about the
vertical axis. A ground landing with a search radius first looks for a clear spot.

When the path is flown, the engine sets phase 4, runs `ActionFlyStop`, and sets the tween target:

| Variable | Value |
| --- | --- |
| `TweenPosition` | The landing point: the perch position |
| `TweenRotation` | The landing heading |
| `TweenEntryDirection` | The landing heading minus the dragon's heading, wrapped to 0 to 2π, divided by 2π |
| `TweenSpeed` | The flat speed of the chosen clip, written when the landing path is built |

The clip's root motion and the graph's tweener then carry the dragon to the tween target. On
`FlightCrashLandStart` during a landing the engine puts the dragon on the landing point with the
landing heading at once.

`fAIMarkerDestinationRadius` is 25 in the program and 50 in `Skyrim.esm`, so 50 applies. Within
it of its perch, a dragon that can fly goes straight to phase 5. A dragon that cannot fly walks.
The graph slows down from `DistToGoal` and `TweenSpeed`: it goes to the feather stop when the
tween speed is below 5, the goal is within 2,048 units, and the speed is above 500.

### Take-off

A take-off path has no length: it starts and ends where the dragon is. Its builder picks the
clip from the `ActionFlyStart` idles, or the `ActionHoverStop` idles for a hovering dragon, with
the same clearance test along the clip's travel. Then the engine runs the action and sets the
tween target to the dragon's own position and heading. The clip's root motion moves the dragon,
and the first curve starts when the next path does. A take-off from a perch works the same way.

### Alduin's landing at Helgen, as observed

The reference game, sampled every frame while `MQ101` brings Alduin (`00032DB7`) to the tower
perch at (16643, -81299, 9143), heading 4.72 radians:

| Stretch | What was seen |
| --- | --- |
| Start | Enabled in the air, 3,800 units above the ground. `TargetSpeed` 7,400; the speed grows from 900 to 2,000 in about 2 s on a fixed heading |
| Path | `TargetSpeed` 2,000. The heading turns at up to about 0.8 radians per second, then holds. The dragon flies one straight slanted line, `MoveDirZ` -0.4, at 1,730 to 2,000 units per second. `DistToGoal` counts down from 7,060 |
| End of path | 2,050 units above the perch and 60 units to its side, with `DistToGoal` 2.6 |
| After the fly stop | Straight down onto the perch at the same 1,730 units per second, 1.3 s. The heading turns evenly from 4.78 to 4.72, about 0.007 radians a frame. `Pitch` rises from 71 to 89 |
| On the perch | The position holds. `Speed` reads 0 after 1.3 s more. `IsOnGround` stays false |
| Later | A second landing path writes `TweenSpeed` 1,534; the first wrote 0, as its clip has no flat travel |

So the perch landing clip travels about 2,050 units down and 60 units flat, and the path ends that
far from the perch. `HasTweenSpeed` read false through the whole flight.

The clips set the phase with these events:

| Event | `GetFlyingState` |
| --- | --- |
| `FlightTakeOff` | 1 |
| `FlightCruising` | 2 |
| `FlightHovering` | 3 |
| `FlightLanding` | 4 |
| `FlightPerching` | 5 |
| `FlightLanded`, `FlightLandEnd` | 0 |

The names come from the [actor response file](../formats/actor-responses.md), which has no line
for `FlightLand`. `FlightAction` sets 6, the state of a grab. The engine also sets the phase
itself: 2 when a fly order starts from the ground or a perch, 4 on the fly stop, 3 when
`ActionHoverStart` is refused, and 5 or 2 in the sit procedure above.

Entering phase 1 sets the roll to 0 and keeps the heading.

## Clip events

`DragonActorScript` registers for `DragonLandEffect`, `DragonTakeoffEffect`, the wing and tail
attack events, and the crash landing start, and plays the camera shake and impacts itself. The
engine reads the events no script registers for:

- `FlightLandingEffect`, on the wing beats of the approach clips: dust on the ground under the
  dragon. [INFO] The game names no impact set for it; OpenSky plays `FXDragonTakeoffImpactSet`.
- `FlightForcefulLandStart`, `FlightCrashLandStart`, and `FlightCrashLandEnd`: the touchdown. A
  landing dragon ends its flight on the ground under it. On a perch these are ignored; the dragon
  ends on the perch.
- `FlightCrashLandLoadEffect`, on the crash approach clips: nothing to load in OpenSky.

A dragon that unloads in the air drops to the ground under it.

## Riding

The rider does not steer (UESP "Skyrim:Dragon Riding",
<https://en.uesp.net/wiki/Skyrim:Dragon_Riding>). The keys are orders:

| Key | Order |
| --- | --- |
| Jump | Lock the nearest actor in range, or unlock the one locked |
| Sneak | Attack the locked target, or stop |
| Use | In the air: land, or call the landing off. On the ground: dismount |
| Hotkey 1 and 2 | Switch Target: the next actor to the left or the right |

Switch Target uses the favourites hotkeys 1 and 2 (UESP "Skyrim:Controls",
<https://en.uesp.net/wiki/Skyrim:Controls>). It steps through the living actors within 60° of
the view, left to right, and wraps round. Switching ends an attack. [INFO] The 60° cone is
OpenSky's.

Without a target the dragon circles where it took off, 3,000 units out. Attacking, it circles the
target 1,500 units out. Every 6 seconds, when the target is within 3,500 units and within 90° of
its heading, it raises `shoutStart`, waits for the 1 s inhale, raises `shoutRelease`, and casts its
strongest shout when the graph sends `Voice_SpellFire_Event`. If the graph sends no event, the
shout casts 1 s into the exhale. The landing order shows `sTESVDLC2FlyingMountLandingMessage`, and
calling it off `sTESVDLC2FlyingMountCancelLandingMessage`. After
`Game.SetAllowFlyingMountLandingRequests(false)` the order is refused with
`sTESVDLC2FlyingMountCannotLandMessage`
(<https://ck.uesp.net/wiki/SetAllowFlyingMountLandingRequests_-_Game>). `IsOnFlyingMount` is 1
only while the ridden dragon is in the air.

The rider can shout and cast a readied spell, but not swing a weapon. A refused spell shows
`sTESVDLC2FlyingDragonNoCastMessage`. No record lists the allowed spells, so OpenSky's rule
follows the UESP list and its note "Area of effect spells or summons cannot be used". It refuses:

- a spell with target-location delivery, such as a rune;
- a summon, reanimation, bound weapon, hazard, cloak, telekinesis, detect life, guide, or
  invisibility effect;
- a self-delivered hostile effect with an area, such as Fire Storm.

Aimed spells, wards, healing, and light pass. Candlelight and Magelight are on the UESP list.

## Checking it

`openskycli game debug flight <ref> takeoff|land|perch|hasty|crash` forces a flight, also for the
ridden dragon. `openskycli game state flight [<ref>]` shows each flight: phase, position, speed,
the approach, the landing request and its graph event, the perch, and the order. The ridden flight
adds a `rider` block with the locked and switched target. `state mount` shows the player's mount
with the rider's orders and the breath step.

## Where OpenSky differs

- [INFO] What sets a crash or hasty request is OpenSky's reading (see [landings](#landings)).
- [INFO] An injured dragon lands at once; the game may first try to reach a safe spot
  (`FlyStopInjuredSafe`).
- [INFO] The flight heights, the climb rate, the radii, the switch cone, and the breath
  timing are OpenSky's numbers. The lock range and what ends a lock are the game's
  ([combat assist](combat-assist.md#flying-mount-lock)).
- [INFO] The rider's spell rule is OpenSky's, built from the UESP list.
- OpenSky writes `MoveDirZ` itself, not `MovementDirection`, and writes no `HasTweenSpeed`.
- OpenSky steers at the curve point 0.25 s of flight ahead, not along the chord under the
  dragon, so a body that drifts off the curve comes back to it. It also ends a landing path
  within the arrival radius of the approach point.
- After the fly stop OpenSky moves the dragon straight to the landing point at the speed it has
  and turns it evenly to the landing heading. The game leaves this to the clip and the tweener;
  the observed motion at Helgen is the same.
- OpenSky's take-off is a timed climb, not the take-off clip's root motion, and it runs no
  clearance test for a take-off or landing clip.
- An orbit curve takes 2 points, 45 degrees apart, counter-clockwise. A curve does not pass
  through its middle points, so more points would cut deep inside the orbit.
