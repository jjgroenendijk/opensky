---
type: Game Behaviour
title: NPC travel through load doors
description: Where a package location "in cell" points, how a loaded actor's route picks a load door,
  and what happens to the actor at the door.
tags: [engine, ai, packages, navigation, doors]
---

# NPC travel through load doors

A loaded actor whose package place is in another cell walks there through load doors. A load
door is a door that moves whoever uses it to another cell. Example: in Riften at 23:00, Marise
Aravel's package changes to `RiftenMariseSleep23x6`, whose location is "in cell"
`RiftenMariseAravelsHouse`. She walks from her market stall to her house door, goes through it,
and sleeps inside.

## The point of an "in cell" location

The point is chosen once, when the location is made, from the references that the target cell
holds in memory. For a cell that is not loaded, these are its persistent references. The first
match wins:

1. a `COCMarkerHeading` reference, with its position and rotation;
2. an `XMarkerHeading` reference, with its position and rotation;
3. an `XMarker` reference, with its position only;
4. the arrival point of the first load door found in the cell: the teleport point stored on the
   door at the other end, so inside the cell, in front of its own door;
5. the first reference whose base is a static;
6. the last reference in the cell's list.

In an exterior cell a candidate counts only if it lies inside the cell's 4096-unit grid square,
and a point below the land, or below the water in a cell with water, is raised to that height.
Interior cells have neither rule. An "in cell" location has no radius: its radius field is not
read. Example: `RiftenMariseAravelsHouse` has no heading marker. Its one persistent `XMarker`
stands at (2061.953, 2612.255, 176.0), and that is Marise's goal. Her house has one load door.

## The route and the door

A loaded actor plans a route to a goal in another cell over the navmesh-info graph: one node per
navmesh, linked by doors
([how the game uses an entry](../formats/navmesh.md#how-the-game-uses-an-entry)). The triangle
search then runs leg by leg inside the navmeshes on that route ([navigation](navigation.md)).

The route of lowest total cost wins, not the nearest door by straight distance and not the first
door in a list. Each door leg costs 3 x (the distance to the door + the distance from the far door
to the next navmesh centre or to the goal), so the goal point inside the cell also decides which
door wins. When the forward search ends in a navmesh that is not the goal's, a second search runs
back from the goal, and the two are joined. Each door on the route needs its near-side point and
its far-side point. Without either, the whole route fails, and the actor gets no path.

A goal near a reference keeps its place when that reference is disabled. What an actor does with no
route depends on its [process level](ai-process-levels.md):

| Level | With no route |
| --- | --- |
| High | The failed path is dropped, and the actor asks again on a later update. There is no time-out, no failure, and no jump |
| Middle-high | A Travel step ends with success, unless one package flag is set. Which flag is not certain; it may be Must Complete |
| Middle-low, Low | The actor asks again, or is moved |

At Middle-low and Low the actor is moved straight to its goal only when all of these are true: it is
not at the goal, no path runs, its own position has no navmesh, it does not fly, and it is not in an
interior. Swimming and riding may prevent the move too, but that is not certain.

## At the door

Each door on the route becomes an activate step for the path follower. When the actor reaches the
door point, it is asked to activate the door. The request is ignored while the actor already
handles the same door.

```mermaid
flowchart TD
    A[Actor reaches the door point] --> B{Automatic door, flag 0x2?}
    B -- yes --> C[Fade out over 0.5 s, started 150 units before the door]
    C --> M[Move to the arrival marker at the door]
    B -- no --> D{High process level?}
    D -- yes --> E[Play the activate action; use the door on its done event]
    D -- no --> F[Use the door at once]
    E --> G[Door open sound and door animation]
    F --> H
    G --> H[Fade out over 0.5 s, together with the sound and animation]
    H --> M
    M --> L{Far cell loaded?}
    L -- yes --> I[Take the marker's heading, pitch 0]
    I --> J{Cell attached, in the player's area?}
    J -- yes --> K[Fade in over 0.5 s]
    J -- no --> N[Unloaded levels at once]
    L -- no --> O[No valid place; unloaded levels at once]
```

- The open sound is the door's `SNAM`, played in 3D at the door. It does not restart while it
  plays. If the activate action cannot start, the door is used at once.
- The move puts the actor on the door's teleport point, the arrival marker in front of the far
  door, and into the far cell and worldspace, the way a script's `MoveTo` does.
- An actor that left the loaded world walks the rest of its route as an unloaded actor ([moving
  while unloaded](../actors/unloaded-actors.md#moving-while-unloaded)). One with no valid place is
  put on the navmesh when its cell loads
  ([arriving](../actors/unloaded-actors.md#arriving-in-the-loaded-area)).
- An actor that leads followers lands ahead of the marker along the marker's heading, by the sum
  over its followers of (2 x that follower's collision radius + 10), minus the first follower's
  radius, plus its own radius. The point is kept on the navmesh. Where that fails, a walk along the
  line limits it. At 0 or less, or with no followers, the actor lands on the marker.
- The followers are the actors registered as following the leader, and their followers in turn. Each
  counts once, and the leader never counts. Each must have running AI. Distance, cell, and a loaded
  body play no part. An actor is registered by its running package, not by the teammate mark: a
  follow or accompany procedure, the game's own "follow my master" package of a summoned or commanded
  creature, or the package that keeps an NPC with the player during a talk or a warning. It stays
  registered while that package has the leader as its target.
- When the game places a leader directly, because it is not loaded or its path failed, the followers
  out of view are set in a line behind it: the first at the sum of the two radii, each next one
  farther by the two radii between them.
- A summoned creature fades over 3 s instead of 0.5 s.
- The "done" event is an animation event of the actor's own graph. No timer replaces it.
- The 0.5 s fades and the 150 units are fixed in the program.

Example: a leader of radius 20 has two followers of radius 20. It lands 50 + 50 - 20 + 20 = 100
units ahead of the marker.

The same steps serve every load door, so an actor in a loaded interior whose place is outdoors,
or in another interior, leaves the same way. The player's distance, sight, and following play no
part, and the actor does not wait for the player.

An NPC going through a load door never takes the player with it, a leader or an escort included.
The player crosses only by their own use of the door, an automatic door, or a script. The pull
works only the other way: when the player uses a door, the player's followers are placed at the
far side. The 150 units and the 0.5 s fade of an NPC's automatic door are its own path; the
player's 350 and 700 unit distances do not apply to it
([automatic doors](../world/doors.md#automatic-doors)).
