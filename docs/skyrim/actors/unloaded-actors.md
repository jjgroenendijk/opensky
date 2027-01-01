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
| High | Has 3D or its 3D is queued to load, and its cell is attached: inside the active grid, or the player's interior | Every frame |
| Middle-high | Has 3D or its 3D is queued to load, and its cell is loaded but not attached (in the cell buffer) | 0.05 / timescale game hours |
| Middle-low | In a world's persistent cell and over 40960 units from the player, or its cell is in memory but it has no 3D | 0.15 / timescale game hours |
| Low | Its cell is not loaded | 0.3 / timescale game hours |

At the default timescale of 20, the three intervals are 9, 27, and 54 game seconds, or 0.45,
1.35, and 2.7 real seconds. A game setting controls the 40960, as 10 cells of 4096 units.
Persistent actors in unloaded cells stay at the low level, with no distance limit. A persistent
actor outdoors in the worldspace the player is in is at the middle-low level, because the
worldspace's persistent cell is loaded. Such an actor that walks out of the loaded area moves to
that cell, changes its level, and walks on. When the clock
went backwards, such as at midnight, the actor updates at once.

The lists are walked in the order Middle-high, Middle-low, Low, each resuming where it stopped. They
share a time budget per frame, so Low gets only the time that is left. The first two look at the
clock after every 10 actors, and Low after each one. High has no budget, and Wait, Sleep, and fast
travel have none either. The budget is 5 ms at 30 frames per second or more, 0.5 ms below 10,
and (0.5 + 5) × fps / 40 ms between. Low actors are also spread over worker threads.

One update covers (now − last update hour) × 3600 / timescale real seconds. An actor's first
update only notes the time; it does not catch up.

## What an unload takes

A persistent actor stays in memory when its cell unloads, and it loses these things:

- **When the 3D goes:** all casts stop, the attack state becomes "none", the weapon counts as not
  drawn, and the chosen spells of all casting sources are cleared.
- **When the actor drops to Middle-low or Low:** all its effects end, abilities included, and an
  essential actor that is down stands up. The abilities start again when the 3D loads. What the
  actor sees and detects goes too, and so do its perks while it stays there.
- **At Low only:** sneaking is switched off.

The fight is kept. The usual rules of the combat group end it. When the player rests, waits, or
travels, the fight of an actor at Middle-low or Low ends at its next update. When a save loads, the
fight ends if the actor left the High level too many game hours ago. That limit is `[unknown]`.

What conditions answer for such an actor is on [condition functions on an actor that is not
loaded](../scripting/condition-functions-unloaded.md).

## Actors that are not persistent

An actor that is not persistent takes no part in this. When its cell unloads, its combat and its
effects end, its changes (place, cell, and values) are kept, and it leaves memory. It gets no update
until the cell loads again. This also happens when the cell unloads during its walk, or when it
walks out of the loaded area: it stops there and is stored at that place. Summoned and commanded
actors are the exception. They stay.

## Where an unloaded actor stands

An unloaded actor keeps its own stored position and rotation, and its package moves that position.
Inside it also keeps its cell. Outdoors it keeps the worldspace and has no cell. When a place is
known only as a cell, the game takes the first of these in the cell:

1. the marker for travel by console;
2. a heading marker;
3. a plain marker;
4. the arrival point of the first load door;
5. the first static object;
6. the last reference.

Outdoors the point must lie in the square of the cell, and it is raised to the ground or the water.
An actor that arrives in an unloaded cell is placed again when the cell loads.

## Walking out of the loaded area

What happens at a cell border depends on the cell behind it:

| The cell | The actor |
| --- | --- |
| Attached | Changes nothing ([crossing a cell border](../ai/ai-process-levels.md#crossing-a-cell-border)) |
| Loaded, not attached | Keeps its 3D, drops to Middle-high, and goes on without collision |
| Still being read | Loses its 3D and drops to Middle-low or Low |
| Not in memory | Loses its 3D. A persistent actor drops to Low, any other is stored |

## Choosing a package while unloaded

The package is chosen as for a loaded actor, but at other times. A low actor picks at every update.
A middle-low actor picks by an hour rule ([picks at the other
levels](../ai/package-schedules.md#picks-at-the-other-levels)). A pick often changes nothing: when
the same package wins, it goes on.

A scene package does not wait for a pick. The scene's action puts it on the actor at once, at every
level, and the same procedures run it ([package
actions](../dialogue/scene-package-actions.md#the-package)). An actor that holds a scene package
makes no picks. Scenes themselves run at every level, and a line of an actor below High runs only
its script parts and ends at once.

What each procedure does at these levels is on the [process
levels](../ai/ai-process-levels.md#procedures-by-level) page. An Eat step ends at once there, and
fails when it has no food choice. At the two low levels a [ForceGreet
step](../ai/force-greet-procedure.md#far-from-the-player) starts no talk with the player and ends in
its first update.

## Moving while unloaded

The path of an unloaded actor runs over the navmesh info graph: one node per navmesh, linked by
doors. The game builds it even while those navmeshes are not loaded. A path can finish on a later
frame than it was asked for.

The path is a list of points:

1. the start;
2. for each navmesh after the first, its stored centre from the `NVMI` entry. When the navmesh is
   entered through a load door, the near and the far point of the door take the place of the centre.
   Points on the border between two navmeshes are never used;
3. the goal. When the last navmesh but one was entered through a door, its centre is left out.

With the start and the goal in one navmesh, the path is one straight line. The height runs evenly
along it, and neither obstacles nor the ground are tested. Where the first part of a path lies on
loaded navmeshes, that part is refined in detail.

A normal walk aims at the centre of the place, never at a random point.

Each update moves the actor along the path by its speed times the elapsed time. It stops when the
path left is at most the goal's radius. A radius of 0 or less counts as 35, unless the exact goal is
asked for. The actor is set to each path point it passes,
and on the last part it is placed on the straight line between two points, facing along the path.
So it slides along the path; it does not jump from point to point. A path point at a load door
takes the actor through the door, into the cell behind it. A loaded actor that goes through a
load door into a cell that is not loaded goes on here from the far door's arrival marker
([NPC door travel](../ai/npc-door-travel.md)).

The door is used at once, with no action and no fade. The lock test is the same as for a loaded
actor, and a door the actor may not pass is left out of the route.

With no route, the actor stays where it is and asks again on its next update, with no wait and no
limit. An actor with no navmesh at its place is put straight on the exact goal by a Travel or a
Sandbox, but only outdoors or in no cell, and not while it flies or rides a flying mount ([all
conditions](../ai/npc-door-travel.md#the-route-and-the-door)). Swimming does not prevent it. Indoors
the actor only asks for a path.

Travel walks also inside one unloaded cell. A Sandbox outside its area, in the same unloaded cell as
the centre, is put on the centre at once, or on its chosen furniture. In practice that is most
likely an interior. A cell that is in memory but not attached does not count. In every other case the
Sandbox walks, and stops within the larger of its radius and 35.

### The speed

| Actor | Speed |
| --- | --- |
| High, and Middle-high with a body | The speed of a [loaded walker](../ai/navigation.md#npc-path-following), with scale, height, `SpeedMult`, and worn weight. In a rest, a High actor keeps the numbers from before the rest |
| Middle-low, Low, or without a body | The plain numbers of the race's movement type, or of the default type. None of the factors above count, and neither do the race's own speed changes |

The package's preferred speed is applied only while the actor is High. Below High the actor keeps
the gait it had when it was last High, and that gait is saved. An actor that was never High walks.
With no preferred speed, a High actor walks, unless the procedure asks for another gait, such as a
flight from danger.

Worked example, with an assumed walk speed: if a resident walks at 80 units per second and updates
at the low level, every 2.7 real seconds, each update moves them 216 units along the path. A
1000-unit walk from the house door to the forge then takes 5 updates.

## Time skips

```mermaid
flowchart TD
    W[Wait or Sleep] --> W1[High actors switch to unloaded movement]
    W1 --> W2["Clock moves 900 game seconds"]
    W2 --> W3["High actors only move; then Middle-high and Middle-low actors update, with a skip of 900"]
    W3 --> W4{"3600 game seconds built up?"}
    W4 -- yes --> W5[All low actors update, no time budget, skip 3600]
    W4 -- no --> W6{Wait over?}
    W5 --> W6
    W6 -- no --> W2
    W6 -- yes --> W7["Every actor picks its package, drops its path, and is placed as on arrival"]
    F[Fast travel] --> F1["Clock moves by the travel time"]
    F1 --> F2[Every level updates once with that skip]
```

A game setting controls the 900. The fast travel time, in real seconds, is the path length divided
by the player's speed, times a factor of 1.0 that a game setting controls. A flying mount uses its
own speed, 7000 by default.

What a skip does to one actor:

- Movement uses the raw seconds of the skip, not the clock difference: 900 or 3600 in a rest, and
  the travel seconds in fast travel. So at timescale 20 an actor walks 20 times as far in a rest as
  the clock allows. Example: at 80 units a second, one step of 900 covers 72,000 units.
- Timers use the clock time in real seconds: 45 s for a step of 900 at timescale 20. A Wait takes
  that from its time. A Wait without a time lasts 10 s. In fast travel a Wait counts the full travel
  seconds.
- A Patrol does not walk in a rest. For each leg the game takes route length ÷ speed off the clock
  time and puts the actor straight on the marker, but only while fewer than 25 hours are left. In
  fast travel it jumps along its markers too.
- A line that an actor says runs only its script parts.
- A low actor with a skip over 900 can first be placed straight at a package's exact location, with
  no random point and no navmesh. This looks only at packages with the Must Complete flag that are
  not the present one, whose start falls inside the skipped time, and whose conditions pass. The
  last one wins. The actor then picks its package as usual. In a rest the batch of 3600 always
  allows this. In fast travel only a trip over 900 seconds does.

No procedure is told that time was skipped. In a rest only these act differently: Wait, Patrol, Say,
an Activate step whose target is the player ([the rest is
stopped](../ai/activate-procedure.md#low-process-levels)), and the placement of Must Complete packages.

A High actor in a rest runs no package, no combat, and no other AI. It keeps the path it has and
walks it from point to point at its normal speed, with no collision. Doors on the path are used at
once. It stops at the end of the path, which can be in another cell, and gets no new path until the
rest ends.

When a rest ends, a waiting level-up menu opens first. Then every actor picks its package and drops
its path, goes back to loaded movement, and is placed by the rule of
[arriving](#arriving-in-the-loaded-area), so on the navmesh and clear of the player. After that come
the changes of level, the [respawns](timed-respawn.md), and the unloads that waited.

In fast travel the clock moves first, then come the player's effects, and then each level from High
to Low once. High actors get a full update here, with package choice and procedures, and then their
movement. Followers take the same update and are placed at the destination after the player. There,
each High actor that is not in combat and does not follow gets one more update, when its last one is
at least 0.05 game hours old. Then all actors pick again.

## Arriving in the loaded area

```mermaid
flowchart TD
    A[Actor rises from low or middle-low, or has no valid place] --> B{"Package procedure gives a location with a radius?"}
    B -- "yes, and the actor stands inside it" --> C["Random navmesh point in the area"]
    B -- "no, or the actor is outside it" --> D[Nearest navmesh point to its place on the rough path]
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

An activity with a seat or a bed, or no activity, gives a random point too, not the furniture. The rise
does not force a new activity. Only an actor with no activity, or with one that has no object, such
as wandering, gets a pick here. That happens only while a menu pauses the game, most likely the
loading screen too, and the normal limit on searches in a frame does not count.

When the actor's 3D is ready, the [instant entry](../world/furniture-instant-entry.md) can seat it
in the furniture of its activity. So the player often sees it seated at once. It is not seated when
the instant entry does not run or refuses.

A plain Sit step names the furniture itself and has no area. So on the rise the actor is only put on
the navmesh, and not moved to the furniture.

No new walk starts from the package's start point. An actor moved through a load door into a
cell that was not loaded has no valid place, so it takes that branch when the cell loads.

An actor that flies, is dead, or is knocked down is not placed. When the point found lies in an
unloaded cell, the actor keeps its old place. For an actor that sat or slept, the level before the
rise decides:

| Before the rise | What happens |
| --- | --- |
| Middle-high, seated or in bed | It stays where it is and keeps its seat. An actor in any sit state is not placed, also when it has no valid place. After a [rest](../world/furniture.md#stuck-on-the-way-on-or-off) the same holds |
| Middle-low or Low | It [lost its seat](../ai/ai-process-levels.md#choosing-the-level) on the way down, so it is placed like any other actor |

The random point needs a location that spreads its actors: a Travel with a radius over 200 units, an
"in cell" location, or any location of a Sandbox or a step that locks doors. The radius is capped at
5000. The game tries the triangles outward from the centre, with up to 40 random points each. The
flat distance of a point from the centre must lie between the smaller of half the radius and 256,
and the radius. A Sandbox tries preferred triangles first. When no point fits, the centre is used.
The point is drawn once for each placement and is not kept.

Moving clear works like this. Each High actor within 256 units plus its own radius, and the player
or the player's mount, blocks a circle of its radius plus the arriving actor's radius. The game
searches the navmesh outward from the point, up to 512 units, and takes the first free point that
fits. With none, the actor does not move.

The actor takes the heading of the location when it has one. The old path is dropped, and the
package goes on at the same step. The placement does not end a Travel, also when the
actor is now inside its place. The actor asks for a new full path from there, and the step ends when
that path completes ([Travel arrival](../ai/package-schedules.md#travel-arrival)).

While loaded, an actor more than 2048 units from the player, or 4096 when it is in view, moves by
snapping along the navmesh instead of by physics.

## New game, enabling, and saves

At a new game, every actor other than the player goes into a placement queue. For each persistent,
living actor in it, the game picks the first package whose conditions pass at the current hour, and
places the actor at that package's location: the target reference, the cell, or the procedure's
location. The actor is put into that cell and worldspace. In a location that spreads its actors
([arriving](#arriving-in-the-loaded-area)), such as one with a radius over 200 units, a random
point is chosen. The 200 is a game setting with its default in the program; no installed plugin sets
it. What fills the queue is not known. A script that moves an actor to its package location does the
same:

1. A distance is drawn evenly between half the radius and the radius.
2. The navmesh is searched outward from the centre, with neighbours in random order. The first
   triangle is taken whose centre is at least that far away, seen from above, and where the actor
   fits.
3. The point is drawn evenly over that triangle, at the triangle's height.
4. With no such triangle, the angle is drawn evenly over the circle and the distance evenly between
   half the radius and the radius. The height is that of the land. When the placement was put off to
   a later frame, the actor stays where it is instead.

Actors that sit, sleep, are disabled, or are dead are not placed.

So a new game started in Riverwood at midday shows the blacksmith at his forge at once, not in his
house.

A step that names furniture, such as a plain Sit, puts the actor at that furniture.

For a sandbox this start placement does nothing when the actor is in any sit state. An actor with no
activity first gets a pick, with a new list and without the normal limit on searches in a frame. An
activity at an idle marker puts the actor on that marker. Any other activity puts it at a random
navmesh point in the place, with the radius capped at 5,000, also when the activity has a seat or a
bed.

An actor enabled from an initially disabled state does not get the start placement. Instead:

1. It gets fresh AI data at the Low level.
2. The game collects its packages with the Must Complete flag whose conditions pass now. A [time
   skip](#time-skips) counts only the days since the last update, but this actor has no last update.
   So most likely all its Must Complete packages count.
3. Each one puts the actor at the exact centre of its place, with no random point and no navmesh
   search. They are done in turn, so the last one wins. The order follows the schedule: month, day,
   weekday, and most likely then hour.
4. The actor picks its package as usual. A package without the flag does not place it.
5. In an attached cell its 3D is queued, and it rises to High in the next frame, before the 3D exists.

Such an actor can most likely still get a random point later: when it rises to High and then stands
inside a place that spreads its actors, the rule of [arriving](#arriving-in-the-loaded-area) holds.

A save stores each actor's place and its last update hour. Loading it keeps both, and does not pick
places again by the hour. A save also stores the actor's package, with the
[state of its steps](../ai/package-steps.md#a-save), and its path. After the load:

- The actor does not enter its package again. It moves again at its next update, not at the load.
- It goes on along its path, from the point of the path that is nearest to its place.
- A path search that was still running is asked again at the load. A path whose points no longer
  connect on the navmesh is dropped, and the step asks for a new one.
- The package is picked as usual. When another package wins, that is a normal change of package.
- An actor that was loaded at the save can stand in a place that is not loaded after the load. Its
  last update hour becomes half a game hour ago. So its first update covers half a game hour, which
  is 90 real seconds at a timescale of 20.
