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
   Only a perch landing clip (`FlyStopPerch...`), whose graph state raises `idleChairSitting`,
   or the instant entry seats a dragon on its perch; a hasty or default landing does not
   ([the flight path](#the-flight-path)).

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
([condition functions](condition-functions.md)). A perch with the sit flag, such as
`DragonPerchTower`, gives 1, so for a dragon whose Sit package targets it only the perch branch
is left. Without a perch branch for that base, no candidate is left and the landing is refused.
Under each perch idle the default child comes before the vertical one, so
`FlyStopPerchTowerDefault` is tried before `FlyStopPerchTowerVertical`.
`DragonAlwaysCombatLandsList` holds Alduin's quest dragons, such as `MQ101Alduin`,
`MQ106Alduin`, `MQ206Alduin`, and `MQ304Alduin`. Where the tree gives no event, OpenSky raises
the event of the landing kind directly.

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

In `ST_Perch_TowerAttack_SmashBite`, which `PerchTowerAttackSmashBite` enters from the tower-attack
perch states, the graph raises `Open` as the state starts. The perch the dragon sits on hears it:
at Helgen it is the tower wall `dunCGTowerHole01REF`, which collapses
([furniture graphs](furniture.md#the-furniture-graph)).

`FlyStartRequest` and `FlyStartRequestVertical` do not leave `ST_Ground`. `FlyStopDefault` does
nothing in `ST_Hover`, so a landing from a hover first raises `HoverStop`. The approach clip runs
for its own length, so `DistToGoal` does not time it. OpenSky therefore raises the landing event
only when the dragon is less than one approach time from its landing point. The landing order is
set earlier, so `GetFlyingState` is 4 for the whole descent. From that point the landing cannot be
called off: `TakeOff` in `ST_Land` does not stop the touchdown.

OpenSky's step writes `TargetSpeed`, `PitchDelta`, `MoveDirZ`, `DistToGoal`, `TweenPosition`,
`TweenRotation`, and `IsOnGround`. `IsOnGround` is 1 on the ground and on a perch. The graph step
writes `Speed` and `TurnDelta` itself. The rider's `0_master.hkx` reads `PitchOffset`; OpenSky
writes the mount's climb angle there. [INFO] That reading is OpenSky's.

## What the game gives the graph

In the game the dragon's graph does the smoothing, the speed changes, and the banking. The engine
only writes targets and rates into the graph, every frame, for every actor. None of them is
smoothed before it is written:

| Variable | Value |
| --- | --- |
| `Speed` | The current speed in units/s; crossing 5 sends a start or stop notice |
| `TargetSpeed` | The speed the AI wants, in units/s, not smoothed |
| `Pitch`, `Roll` | The body's pitch and roll, in degrees |
| `PitchDelta` | The pitch rate, in degrees/s |
| `TurnDelta` | Minus the heading rate, in degrees/s, so positive turns left; crossing 1 sends a turn-left, turn-right, or turn-stop notice |
| `Direction` | The heading of travel against the facing, 0 to 1 |
| `TimeDelta` | The frame time |

In every flight state except 0 (not flying) and 5, the engine also writes `MovementDirection`, the
unit vector of the current velocity. The program never writes `MoveDirZ`. The graph works it out
from `MovementDirection`, and `FlightPitchBlendTarget` is the size of `MoveDirZ`.
While its movement controller follows a landing, hover, or grab path, it writes `DistToGoal`, the
units left on the path, with `HasTweenSpeed` true and `TweenSpeed` the path's speed. In every
other case `HasTweenSpeed` is false.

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

The names come from the [actor response file](../formats/actor-responses.md), which has no line
for `FlightLand`. `FlightAction` sets 6, the state of a grab. The engine also sets the phase
itself: 2 when a fly order starts from the ground or a perch, 4 on the fly stop, 3 when
`ActionHoverStart` is refused, 0 on an instant landing, and 5 when a Sit package's place set-up puts a flyer on its
perch, such as on an Enable, or when a low-process Sit step is within
`fAIMarkerDestinationRadius` of it. When a flyer's 3D attaches while it is not seated, the engine
sets 2 and runs `FlyStartCruise` ([instant entry](furniture.md#instant-entry)). A
high-process sit step sets no phase: cruising, it gives a land-at-furniture order; otherwise it
asks for the stand-up package, except while the dragon lands or already runs that package.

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
changes or the instant entry ([furniture](furniture.md#instant-entry)) seats it.
`EnterTowerAttackInstant` needs the instant entry.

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

Locking a target starts no fight. The attack order asks the dragon to start combat with the
locked target through the same check as any actor's combat start, with the ridden-mount gate
of race flags 2 `0x10` ([race data](../formats/race-data.md)). When the target already is the
dragon's combat target, or the check passes, the dragon says its `FlyingMountAcceptTarget`
line and holds that target as a fixed choice. When the check refuses, it says
`FlyingMountRejectTarget`. The fixed choice lasts while the actor is still one of the combat
group's targets. When the target dies, the group's normal target choice takes over, so the
dragon goes on to the next enemy. A hostile dragon that attacks or is seen starts combat the
normal way, and the ridden dragon fights it.

A ridden dragon runs its whole AI: it has no `ActorTypeHorse` keyword and no flags 2 `0x8`.

Choosing a fast-travel marker on the world map while riding starts a flight to it in place of
the teleport. The flight starts at once, or one step later when the player is more than 64
units (flat) from the stored point. It ends when the dragon comes within 512 units (flat) of the
destination and says its `FlyingMountDestinationReached` line, when the player gives the
attack order, or when riding is reset. Starting it resets the dragon's AI, which ends a fight
already running, and the dragon starts none during the flight. Getting off also ends the
dragon's combat.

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
`sTESVDLC2FlyingDragonNoCastMessage`. Two default objects name spell lists: `FMYS`
(`DLC2DRAllowedSpells`) and `FMNS` (`DLC2DRRestrictedSpells`). How the game uses them is not
known yet, so OpenSky's rule follows the UESP list and its note "Area of effect spells or
summons cannot be used". It refuses:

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

- OpenSky perches a dragon whose landing clip's event starts with `FlyStopPerch`, by name,
  without stepping the graph to `idleChairSitting`. A landing with no landing tree perches too.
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
- OpenSky's take-off is a timed climb, not the take-off clip's root motion. When the
  clearance test picks a take-off clip with no flat travel, the climb goes straight up.
- On a landing path OpenSky raises the point the dragon steers at above the stored maximum
  heights, not each point of the curve, and adds no point past the approach point.
- An orbit curve takes 2 points, 45 degrees apart, counter-clockwise. A curve does not pass
  through its middle points, so more points would cut deep inside the orbit.
