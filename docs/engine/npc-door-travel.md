---
type: Subsystem
title: NPC travel through load doors
description: Where a package location "in cell" points, how a loaded actor's route picks a
  load door, and what happens to the actor at the door, on both sides of a cell load.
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
    G --> H[Fade out over 0.5 s]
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
- An actor that left the loaded world walks the rest of its route as an unloaded actor
  ([moving while unloaded](unloaded-actors.md#moving-while-unloaded)). One with no valid place is
  put on the navmesh when its cell loads
  ([arriving](unloaded-actors.md#arriving-in-the-loaded-area)).
- An actor that leads followers lands ahead of the marker along its heading, by the sum over all
  its followers, followers of followers included, of (2 x that follower's collision radius + 10),
  minus the first follower's radius, plus its own radius. The point stays on the navmesh where it
  can. An actor with no followers lands on the marker.
- The 0.5 s fades and the 150 units are fixed in the program.

The same steps serve every load door, so an actor in a loaded interior whose place is outdoors,
or in another interior, leaves the same way. The player's distance, sight, and following play no
part, and the actor does not wait for the player.

An NPC going through a load door never takes the player with it, a leader or an escort included.
The player crosses only by their own use of the door, an automatic door, or a script. The pull
works only the other way: when the player uses a door, the player's followers are placed at the
far side. The 150 units and the 0.5 s fade of an NPC's automatic door are its own path; the
player's 350 and 700 unit distances do not apply to it
([automatic doors](doors.md#automatic-doors)).

## In OpenSky

- The "in cell" point follows the order above over the cell's persistent references, for a loaded
  actor and for one outside the loaded area. A point in an exterior cell is not raised to the land
  or the water.
- A loaded actor whose goal is in an interior cell that it is not in asks for a route into that
  cell. The route search runs over the navmesh-info graph, with the door costs above, and the path
  ends in straight lines past the last loaded navmesh. The door point is the arrival marker in
  front of the door, the one the far door's `XTEL` names, because the door reference often stands
  in a wall; the far-side point is the door's own `XTEL` marker. This is OpenSky's choice.
- At a load door the actor's walk jumps to the far side, and the door's open sound plays at the
  door. When the far cell is not loaded, the actor is put on the arrival marker, with its heading
  and pitch 0, in the far cell, and it leaves the loaded world. The off-screen schedule then runs
  its package there.
- The activate action, the 0.5 s fades, and the landing offset of a leader with followers are not
  built.
