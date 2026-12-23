---
type: Game Behaviour
title: Dragon package flight
description: How packages fly a dragon - Sky Markers, the cruise start without a take-off, patrol and
  orbit paths, and how a dragon without 3D moves.
tags: [game, actors, animation, ai]
---

# Dragon package flight

Outside a fight, a dragon's package can place it in the air and fly it. The phases and the curve
it follows are on [dragon flight](dragon-flight.md).

## In the air

Outdoors, each worldspace has a sky cell, a list of its actors in the air. When the phase of an
actor changes to 1 to 6, the actor moves into that cell, and so does a rider that is not the
player. When the phase changes to 0, it moves back to the cell on the ground.

A Sky Marker is an `XMarkerHeading` reference with the record flag `0x2000`
([xEdit](https://github.com/TES5Edit/TES5Edit) and the Creation Kit, "Sky Marker":
<https://ck.uesp.net/wiki/Reference>). It marks a point in the air.

## The cruise start

A cruise start puts a dragon straight into cruising flight, with no take-off clip:

1. Set phase 2.
2. Run `ActionFlyStart`. The phase is already 2, so the action picks `FlyStartCruise`.

The result of the action is ignored, so the phase stays 2. The dragon is not lifted or moved.

An Orbit and a Patrol to a Sky Marker remember that a cruise start is due. They run it on the
first update on which the dragon has its 3D. Any other cruise start that finds no graph is lost.

## The place set-up

An Enable, among others, puts an actor at the place of its package. For a dragon:

| Package | Place | Heading | Phase |
| --- | --- | --- | --- |
| Patrol to a Sky Marker | Exactly at the first marker, not on the ground or the navmesh | The marker's | 2 |
| Orbit | The centre + `Height` | Unchanged | 2 |
| Hover | The hover point | | 3 |
| Sit on a perch | The perch | The perch's | 5 |

At a Sky Marker the pitch is 0, and the old path is cleared.

Example: Alduin comes to Helgen with `MQ101AlduinApproachPatrol`. It is a Patrol at run speed
with a radius of 2,048 and two Sky Markers, at heights 12,671 and 11,210 and about 4,900 units
apart. His Enable puts him at the first one in phase 2. Once his 3D is there, he cruises. No
take-off clip plays.

## When the 3D is attached

When a flyer's 3D is attached, the game runs the pose set-up pass ([furniture instant
entry](furniture-instant-entry.md)). Then it sets `TweenPosition` and `TweenRotation` to the
actor's own place and heading, sets `TweenEntryDirection` 0, and makes a cruise start. It does
this only when all of these hold:

- the race has the Flies flag, and the actor has an AI process;
- the actor is in the worldspace's sky cell, so never in an interior;
- no save is loading, and the model is not only rebuilt for its distance;
- the sit state is not 3 or 7.

After the pass, the cruise start is left out when a take-off path is under way. That test reads
the movement path, not phase 1. Nothing tests `SetAllowFlying`, an injury, a death, a rider, the
height, the package, or the distance. A dragon on the ground, in phase 0, is left alone.

A save restores the phases as they were and makes no cruise start, with one exception: a cruise start
that was still due when the game was saved runs after the load. The game does not remember an earlier
cruise start, so a dragon whose 3D is attached again later gets another one.

A save also keeps the patrol: the list of markers, the present marker, the direction, the wait time,
and the step. After a load the dragon goes on from its saved place to the marker it was flying to.

## Patrol

```mermaid
flowchart TD
    A[Patrol step, each package update] --> B{Is the present marker a Sky Marker?}
    B -- yes --> C{Phase 2?}
    C -- yes --> D[Fly to the marker]
    C -- no --> E[Ask for the stand-up package, which takes off]
    B -- no --> F{Phase}
    F -- 2 or 3 --> G[Land]
    F -- 1, 4, or 6 --> H[Wait]
    F -- 0 --> I[Walk]
```

The rules for a Sky Marker at the High and Middle-high levels:

- Each marker gets its own path, and the path goes to the marker itself. It has no circle, and
  the marker's heading does not matter. A marker lower than the highest stored height there + r
  is raised to that height. r is the race's flight radius times the scale.
- The marker is reached when the dragon is within the patrol radius, flat, and at most 180 above
  or below it. A radius of 0 counts as 35. It is also reached when the whole curve to it is
  flown.
- The test runs on each package update once the path exists. So a dragon that starts on the first
  marker reaches it on the first update after its path is there.
- The marker's wait time is ignored. The next marker's path is asked for in the same update.
  Until it is ready, the dragon follows the old curve. The new curve starts where the dragon is
  then, along its heading and pitch, so there is no sharp corner.
- At the last marker of a patrol that does not repeat, the package is done, and its end event is
  sent once. The step goes on: it asks for a path to the last marker again, and tests it again.
  So the dragon keeps cruising and steers back to that marker until another package gives an
  order.

Example: Alduin's second marker is 1,461 lower than the first. He is inside the flat radius of
2,048 long before he is within 180 of its height, so the height decides when he reaches it.

## Orbit

| Input | Meaning | When missing |
| --- | --- | --- |
| `TargetLocation` | The centre | |
| `InnerRadius`, `OuterRadius` | The radius is random between the two, in any order | 3,000 and 3,500 |
| `Height` | Added to the centre's height | 1,000 |

The Orbit template itself holds 3,000, 8,000, and 4,000. Its fifth input, `Destination`, is not
used. `MQ101AlduinOrbit` holds 3,000, 8,000, and 3,000.

The points of the circle are on [the flight path](dragon-flight.md#the-flight-path). There is no
arrival radius. The step succeeds when the path is flown, about one lap, so the package is done
after its first lap. In the same update the dragon gets a new path with a new random radius. It
circles on until another package takes over.

## Travel

A Travel step never takes off. In phases 0 and 5 the dragon walks. In the air with an ordinary
target, it lands. In the air with a Sky Marker as its target, it gets no order.

## Without 3D

At the Middle-low and Low levels a dragon has no 3D and flies without its graph:

- It moves in straight legs from point to point. The distance is the speed times the real seconds
  since its last update. What is left at a point goes into the next leg. There is no collision, no
  speeding up, and no turn limit. Heading and pitch are those of the leg.
- The speed is the walk speed of the flying movement type, 2,000 for a dragon. The package's own
  speed counts only for an actor that was at the High level before; at run that is 7,400.
- A Patrol to a Sky Marker sets phase 2 at once. A marker is reached only at the end of its leg,
  and its wait time counts. At the last marker the dragon stays still. A Patrol to an ordinary
  marker sets phase 0.
- An Orbit flies no circle. The dragon flies to the centre + `Height`, the step succeeds, and it
  stays there.

Example: Alduin, never at the High level, flies the 4,895 units between his markers at 2,000 in
2.4 seconds.
