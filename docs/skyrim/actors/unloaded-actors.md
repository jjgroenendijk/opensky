---
type: Game Behaviour
title: Actors outside the loaded area
description: How the game keeps actors on their package schedules while their cell is not loaded, through time skips, on arrival, and at a new game.
tags: [engine, ai, packages, streaming]
---

# Actors outside the loaded area

A town resident is placed by the editor inside a house, but by day the game shows them outside, at
work or in the market. Their packages ([package schedules](../ai/package-schedules.md)) keep
running when the player is far away. This page describes how the game keeps them on schedule.
A process level is how much work the game spends on one actor.

## Process levels

Every actor with AI is in one of four levels. The level is worked out again from a queue once per
frame. It does not change while Wait, Sleep, or a fast travel runs.

| Level | Which actors | Update |
| --- | --- | --- |
| High | Has 3D, and its cell is attached: inside the active grid, or the player's interior | Every frame |
| Middle-high | Has 3D, and its cell is loaded but not attached (in the cell buffer) | 0.05 / timescale game hours |
| Middle-low | In a world's persistent cell and over 40960 units from the player, or its cell is in memory but it has no 3D | 0.15 / timescale game hours |
| Low | Its cell is not loaded | 0.3 / timescale game hours |

At the default timescale of 20, the three intervals are 9, 27, and 54 game seconds, or 0.45,
1.35, and 2.7 real seconds. A game setting controls the 40960, as 10 cells of 4096 units.
Persistent actors in unloaded cells stay at the low level, with no distance limit. When the clock
went backwards, such as at midnight, the actor updates at once.

The middle and low lists are walked in turn, each resuming where it stopped. They share a time
budget per frame, checked every 10 actors: 5 ms at 30 frames per second or more, 0.5 ms below 10,
and (0.5 + 5) × fps / 40 ms between. Low actors are also spread over worker threads.

One update covers (now − last update hour) × 3600 / timescale real seconds. An actor's first
update only notes the time; it does not catch up.

## Choosing a package while unloaded

Each low or middle update runs the same package choice as for a loaded actor. The package is
picked again every 15 s, but an unloaded actor checks this only when it updates, so in effect
every 15 s rounded up to its next update.

## Moving while unloaded

The path of an unloaded actor runs over the navmesh info graph: one node per navmesh, linked by
doors. The game builds it even while those navmeshes are not loaded. A path can finish on a later
frame than it was asked for.

Each update moves the actor along the path by its package's speed (walk, run) times the elapsed
time. It stops at the goal minus the goal's radius. The actor is set to each path point it passes,
and on the last part it is placed on the straight line between two points, facing along the path.
So it slides along the path; it does not jump from point to point. A path point at a load door
takes the actor through the door, into the cell behind it. A loaded actor that goes through a
load door into a cell that is not loaded goes on here from the far door's arrival marker
([NPC door travel](../ai/npc-door-travel.md)).

Worked example, with an assumed walk speed: if a resident walks at 80 units per second and updates
at the low level, every 2.7 real seconds, each update moves them 216 units along the path. A
1000-unit walk from the house door to the forge then takes 5 updates.

## Time skips

```mermaid
flowchart TD
    W[Wait or Sleep] --> W1[High actors switch to unloaded movement]
    W1 --> W2["Clock moves 900 game seconds"]
    W2 --> W3[High and middle actors update with a skip of 900]
    W3 --> W4{"3600 game seconds built up?"}
    W4 -- yes --> W5[All low actors update, no time budget, skip 3600]
    W4 -- no --> W6{Wait over?}
    W5 --> W6
    W6 -- no --> W2
    W6 -- yes --> W7[High actors switch back]
    F[Fast travel] --> F1["Clock moves by the travel time"]
    F1 --> F2[Every level updates once with that skip]
```

A game setting controls the 900. The fast travel time, in real seconds, is the path length divided
by the player's speed, times a factor of 1.0 that a game setting controls. A flying mount uses its
own speed, 7000 by default.

What a skip does to one actor:

- Movement uses the clock difference, so the actor walks its path for the whole skipped time.
- A low actor with a skip over 900 is first placed straight at its package's location, then picks
  its package as usual. In Wait the skip is in game seconds, so the hourly batch of 3600 always
  places them. In fast travel it is in real seconds, so only a trip over 900 real seconds does.
- A high or middle actor runs its current procedure and is told that time was skipped.

## Arriving in the loaded area

```mermaid
flowchart TD
    A[Actor rises from low or middle-low, or has no valid place] --> B{"Package procedure gives a location with a radius?"}
    B -- yes --> C["Random navmesh point near it: search radius half the location radius, at most 256; the location radius is capped at 5000"]
    B -- no --> D[Nearest navmesh point to its place on the rough path]
    C --> E[Move clear of high actors and the player by the two radii added]
    D --> E
    E --> F[Build a full navmesh path from there]
```

"Rises" means straight to the High level. A rise to Middle-high gives no placement, and neither does
a later one from Middle-high to High, unless the actor has no valid place. While a save loads there
is no placement.

An actor whose step is a [sandbox](../ai/sandbox.md) is placed by its place and its activity:

- inside its place, at a random navmesh point in it, clear of other actors and the player;
- outside its place, or with an idle marker as its activity, it stays where it is and is only put on
  the navmesh.

For an activity with a seat or a bed the point is not certain: it may be at that furniture. The rise
does not force a new activity. Only an actor with no activity, or with one that has no object, such
as wandering, gets a pick here. That happens only while a menu pauses the game, most likely the
loading screen too, and the normal limit on searches in a frame does not count.

The actor loses the seat it had before. Afterwards the [instant
entry](../world/furniture-instant-entry.md) can seat it.

No new walk starts from the package's start point. An actor moved through a load door into a
cell that was not loaded has no valid place, so it takes that branch when the cell loads.

While loaded, an actor more than 2048 units from the player, or 4096 when it is in view, moves by
snapping along the navmesh instead of by physics.

## New game, enabling, and saves

At a new game, every actor other than the player goes into a placement queue. For each persistent,
living actor in it, the game picks the first package whose conditions pass at the current hour, and
places the actor at that package's location: the target reference, the cell, or the procedure's
location. The actor is put into that cell and worldspace. When the location radius is over 200 units
(a game setting), a random point inside it is chosen.

So a new game started in Riverwood at midday shows the blacksmith at his forge at once, not in his
house.

An actor enabled from an initially disabled state is also placed straight at its package location.
For a sandbox this start placement does nothing when the actor is in any sit state. An actor with no
activity first gets a pick, with a new list and without the normal limit on searches in a frame. An
activity at an idle marker puts the actor on that marker. Any other activity puts it at a random
navmesh point in the place, with the radius capped at 5,000. For an activity with a seat or a bed
this is not certain here either: the point may be at the furniture.

A save stores each actor's place and its last update hour. Loading it keeps both, and does not pick
places again by the hour.
