---
type: Game Behaviour
title: AI process levels
description: "How the game sorts actors into four AI process levels, how often each level updates, the frame budget, and what a package procedure does at each level."
tags: [engine, ai, performance, actors]
---

# AI process levels

The game does not update every actor's AI every frame. It sorts actors into four process levels.
Near actors update every frame. Far actors update less often, inside a time budget per frame.

| Level | Name |
| --- | --- |
| 0 | High |
| 1 | Middle-high |
| 2 | Middle-low |
| 3 | Low |

## Choosing the level

The level is chosen again for each actor. The actor keeps its level while the player is in a
transition, and the player's mount keeps it in some player states. Otherwise:

```mermaid
flowchart TD
    A[Actor] --> B{Has 3D loaded,<br/>or forced high?}
    B -- yes --> C{In the worldspace's persistent cell<br/>and over 40960 units from the player?}
    C -- yes --> ML1[Middle-low]
    C -- no --> D{Its cell fully attached?}
    D -- yes --> H[High]
    D -- no --> E{Its cell loaded?}
    E -- yes --> MH[Middle-high]
    B -- no --> F{Its cell loaded?}
    F -- yes --> ML2[Middle-low]
    F -- no --> L[Low]
```

The 40960 units are 10 exterior cells of 4096 units. The player's mount is never moved down by
that distance. The meaning of "fully attached" and "loaded" is inferred from the cell's load state.

A detach of the cell sets Middle-high at once, and the unload of the cell then sets Low. A door into
an interior leaves the actors outside at Middle-high, because their cells [stay in
memory](../world/cells-in-memory.md).

When the level changes, the actor moves to the other level's list. On leaving High, its extra state
is built again. An actor found on a list that no longer matches its level is moved.

A change of level keeps the running package. The step goes on in its other version, with its counts
and timers. On the rise to High the game makes a pick, and when the same package wins, nothing
changes. These things are lost:

- a clip of sitting down or getting up that runs: the sit state becomes 0. A finished seat or bed is
  kept on a drop to Middle-high;
- any seat or bed, on a drop to Middle-low or Low. The sit state becomes 0 and the furniture is
  given up. No step seats an actor at these levels;
- the activity of a sandbox, when the actor is outside its place;
- a package that the game made itself, such as a warning after a crime. It ends when the level
  drops.

Any number of actors can be High: each frame goes through the whole list.

## How often each level updates

| Level | Update |
| --- | --- |
| High | Every frame, with the real frame time |
| Middle-high | In turn, when 0.05 / `TimeScale` game hours have passed since its last update |
| Middle-low | In turn, when 0.15 / `TimeScale` game hours have passed |
| Low | When 0.30 / `TimeScale` game hours have passed |

The time is measured in game hours. A last update of −1 forces a first update, and a last update
later than now, after midnight, forces one too.

Example: at `TimeScale` 20, one game hour is 180 real seconds. Middle-high then updates every
0.05 / 20 × 180 ≈ 0.45 seconds, middle-low every 1.35 seconds, and low every 2.7 seconds.

## The frame budget

The middle and low levels share a time budget each frame. With fps = 1 / frame time:

| fps | Budget |
| --- | --- |
| 30 or more | 5 ms |
| Below 10 | 0.5 ms |
| Between | (0.5 + 5) × fps / (10 + 30) ms |

The formula in between adds where an even ramp would subtract, so the budget jumps at both edges.
At 20 fps it gives 2.75 ms.

```mermaid
sequenceDiagram
    participant F as Frame
    participant MH as Middle-high list
    participant ML as Middle-low list
    participant L as Low list
    F->>MH: update in turn from the saved place
    MH-->>F: done, or over budget
    F->>ML: if time is left, update in turn
    ML-->>F: done, or over budget
    F->>L: if neither ran out, the rest of the time
```

The two middle levels check the time after every 10 actors, and Low after each one. Over budget, the
pass stops, and the next frame goes on from the same place.

All four levels run packages:

| Level | Its update runs |
| --- | --- |
| High | Only with 3D and a fully attached cell |
| Middle-high | Only with 3D and a cell that is loaded but not attached |
| Middle-low, Low | With no test of the cell |

Detection most likely runs only at High. The update also skips an actor in certain life states.

## Ridden mounts

A mount with a rider runs no package of its own. The hold lasts as long as the link between the two,
from the start of getting on. It does not ask whether the rider sits already, how far away it is, or
in which cell it is. During the hold:

- the 15 s timer and the hour make no pick, and the mount's own procedures do not run;
- `EvaluatePackage` and a quest alias that is filled or cleared only leave a mark, and the pick
  waits for the end of the hold;
- every walk the rider's package asks for goes to the mount.

The hold ends when the rider starts to get off. The mount then picks a new package, stands still
while the clip plays, and runs the package from its first step.

The hold is for the High and the Middle-high level. When the mount drops to Middle-low or Low, the
hold ends and the mount picks a package. In the mount's next
update, a rider that is still High or Middle-high is taken off at once. Otherwise the mount moves
first in each update, along the paths of the rider's package, and the rider gets the
[mount's place](../world/riding.md#a-ride-far-from-the-player).

## Crossing a cell border

An actor that walks from one attached exterior cell into the next keeps its level, its package, the
step of that package, its path, and its movement. There is no time limit, because nothing stops. It
is not placed on the navmesh or on the ground again. What happens at a cell that is not attached is
on the page about [actors outside the loaded
area](../actors/unloaded-actors.md#walking-out-of-the-loaded-area).

## The order within one frame

1. The AI update of each High actor: it asks for detection checks, then does the check for a [random
   conversation](../dialogue/random-conversations.md), then chooses its package, then runs the
   package's step. While the actor talks with the player, the package part is skipped.
2. Movement.
3. The detection checks and their reactions: watch a fight, find a body, start combat.
4. Scripts.
5. Combat.
6. The story events and the quests that start and stop. Then all scenes do their waiting and pause
   step, and after that all scenes do their phase step.
7. The AI updates of actors at lower levels.

So an `ADIA` event from step 1 can get its answer in step 6 of the same frame. The walk of the pair
starts in step 1 of the next frame.

## Procedures by level

A package procedure has a full version, with walking, animation, and furniture use, and a cheap one.
Most procedures run in full at High and Middle-high, and cheap at Middle-low and Low. Sandbox,
Escort, Wander, UseMagic, Shout, and Flee run in full only at High. Actors at Middle-low and Low
have no 3D, so no collision shape.

This is the cheap version at each update:

| Procedure | What it does | Result |
| --- | --- | --- |
| Travel | In the place, it takes the place's heading, if there is one. Else it walks ([no route](npc-door-travel.md#the-route-and-the-door)) | Success in the place |
| Sandbox | No pick, no activity, and no timers. Outside the place it drops its activity, gets up at once, and goes to the centre | Never ends |
| Sleep, Sit | Walks to within 50 units of the furniture and never sits. A flyer flies to its perch and counts as perched | None |
| Eat | Nothing; no item is used | Success at once |
| Patrol | Walks from marker to marker (35 units), takes the marker's heading, and waits its idle time. No furniture and no idles | Success at the end, unless it repeats. Failure with no marker |
| Follow, FollowTo | Walks to the target when it is farther than the maximum distance and no path runs. Stops within the minimum distance | Failure when the target is dead, deleted, or disabled. Success when its goal area or end condition is met |
| Escort | Walks to the goal. Waits when the player it escorts is in another space or too far behind | Success when the escort and all living, enabled actors it escorts are in the goal. Failure without a goal or anyone to escort |
| Wander | Outside the place, walks back. Inside, nothing | Never ends |
| Wait | The same as the full version | Success when the time is over |
| Guard | Looks for nobody, also at Middle-high | None |
| KeepAnEyeOn | Looks for nobody, also at Middle-high | None. Failure without a place |
| Activate | Walks to the object. Furniture is only counted. Another object is really activated. A living actor is never activated: most are passed over, and the player's sleep or wait is stopped ([Activate](activate-procedure.md#low-process-levels)) | Success when the count is done. Failure without a target |
| Acquire | No version of its own: it runs Activate on what it found | As Activate |
| Find | Does not search the world for kinds 1 and 2 ([Find](find-procedure.md#how-often-and-the-end)) | As the full version |
| UseIdleMarker | Walks to within 25 units, with the marker's heading, and stays. No idle | None |
| UseMagic, Shout | Travels to its place. No cast | None. UseMagic fails without a place |
| UseWeapon | Travels to its place | None |
| Say | Below High the line runs with no sound, and its results run at once | Success |
| ForceGreet, DialogueActivate | Away from the target it starts one walk. Near a target that is not the player it sends the dialogue event between two actors | Success in the first update, always, also with a missing target ([ForceGreet](force-greet-procedure.md#far-from-the-player)) |
| LockDoors, UnlockDoors | The same at every level: acts once on the doors of the place's interior, and does nothing in the exterior. Only at High does LockDoors wait for strangers to leave | Success |
| HoldPosition | The same at every level: stores the area for combat | None. Failure without a place |
| Orbit | Flyers only: one orbit path at a time | Success when the path is done |
| Hover | A flyer flies to its point | Success when it hovers inside the radius |
| Flee | Picks its flee place and travels there | Success on arrival, when it is there already, or with no place |
| FlightGrab | Flies to the target ([dragon grab](../world/dragon-grab.md#the-end)) | Success when the path ends, and the target dies |

A sandbox below High brings the actor to the centre in one of three ways:

- it is put there at once, when it has no navmesh and [the other
  conditions](npc-door-travel.md#the-route-and-the-door) of the straight move hold. This is tested
  first, and the cell may be loaded;
- it is put there at once, when it is in the centre's cell and that cell is not loaded. A cell that
  is loaded but not attached counts as loaded, so there the actor walks. When the centre has moved
  on along its chain, the actor is put at the new centre reference;
- else it walks a path that ends within the larger of the radius and 35 units.

The second way never happens at Middle-high, because that level needs a loaded cell. At Middle-low
it happens only when the actor's own cell is not loaded.

Wait and Patrol count the real seconds since the actor's last update: the game hours passed, plus 24
when that is below 0, × 3600 / `TimeScale`. A Patrol takes the time left over into its next markers
in the same update. The other cheap versions have no timers. As at the High level, the next step of
a Sequence starts in the next update, and only a Find lets the tree go on at once
([procedure tree](package-steps.md#procedure-tree)).

Example: at `TimeScale` 20 a Low actor updates every 2.7 s. A Wait of 10 s ends on its fourth
update, after 10.8 s.
