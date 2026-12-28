---
type: Subsystem
title: Runtime navigation
description: The loaded navmesh graph, path replacement, path fitting, NPC path following,
  where the walk position is saved, and the world-space debug overlay.
tags: [engine, world, navigation, navmesh, streaming, pathfinding, rendering, overlay]
---

# Runtime navigation

The game's search rules and blocked-walk rules are on [the Skyrim
page](../../skyrim/ai/navigation.md).

Navigation turns the decoded [navmesh](../core/navmesh.md) into a graph that can be searched, and
moves NPCs along the paths it finds. The graph follows [cell streaming](../world/cell-streaming.md).

## Loaded graph

The cell builder decodes each cell's `NAVM` records on its background queue. The cell scene owns
them. When a scene loads or is rebuilt, its navmeshes are added. When it leaves, its geometry and
doors are removed at once. This is the same rule physics uses.

A triangle is named by the pair (`NAVM` FormID, triangle index). Neighbors inside a navmesh come
from the triangle. An edge-link flag sends the neighbor through the navmesh's edge link table
instead. Such a link counts only while the other navmesh is loaded too, so a cell border never
leaves a path pointing at nothing. A neighbour value of -1 is no neighbour, with or without the
flag. Deleted triangles and triangles with zero area are never used.

Open doors and obstacle references cut the navmesh in batches ([the
rule](../../skyrim/formats/navmesh.md#obstacle-references)). `CellStreamer.NavigationSteps` holds
the doors that wait for the next batch. A batch cuts in one frame here.

The cell build keeps the collision bodies of each door that is not a load door and not a sliding
door. While the door is not closed, they cut the navmesh where the closed door stands.

## Path requests

`NavigationPathRequest` runs one request by [the game's
steps](../../skyrim/ai/navigation-off-mesh.md): it puts both ends on the navmesh, plans the load
doors on the route over whole navmeshes, and finds a path for each leg between two doors. A leg
tries the straight line first (`NavigationStraightLine`) and then the triangle search. The ground
walk beside the navmesh runs within the request, so its answer does not come a frame later. A graph
without a physics world has no ground walk.

## Search

Without preferred triangles in the graph, the estimate is the distance times 0.5, the lowest factor
a step can then have. Both keep the same best path and search fewer triangles.

The search reuses its heap and tables between queries.

The path holds its waypoints, its door crossings, the nodes searched, and the triangle count. It
also keeps the state of the cells it passes and the original target, to tell when it is out of
date.

## Fitting the corridor

`NavigationFit` turns the corridor into the waypoints
([path fitting](../../skyrim/ai/path-fitting.md)). `FitSections` splits it at ledges and at water,
`FitMap` lists the circles of one section, and `FitSearch` finds the cheapest route over them.
`FitWalk` answers whether a line or an arc stays on the navmesh. The search and the fit run up to
three times. A pass that finds no new bad edge ends the request, because the next pass would give
the same corridor.

The points where walkers got stuck are in the graph, by navmesh. They go when their cell leaves the
graph, and a cell that is only rebuilt keeps them.

`WalkLimits` holds what one walk adds: the actor it ignores, zones of its own, and whether it may
stop short.

## Replacing a path

A path is current while every cell on it has the same state as when it was found, and the target
has moved less than 64 units. An unload, a rebuild, or a larger target move queues a new search.
Requests merge per follower and keep their order. At most two are run per frame. Direct queries
for user actions and inspection are not limited.

## NPC path following

Any number of NPCs can walk at once. A mover exists only after a path is found. An actor with no
target has no capsule, controller, or work.

Each mover has a standard actor capsule and its own walk controller. It uses the same 120 Hz steps,
terrain, collision, slope rules, and sliding as the player ([walk mode](../world/walk-mode.md)). A
long frame is clamped to 100 ms, so it cannot jump.

- OpenSky sends the same movement intent the player does: forward, with a gait. Without the flag on
  the package, a leg longer than 512 units runs and a shorter one walks.
- An NPC has only the walk and run gaits, so jog plays the run and fast walk the walk. Their speed
  sits between the two, as the blend gives.
- [WARNING] The 512-unit rule is OpenSky's choice; the game's default speed rule is not documented.
- An NPC's weapon counts as drawn while it fights.
- `NavigationPathSmoothing` gives each stretch between two waypoints the slopes of [its
  curve](../../skyrim/ai/following-a-path.md), and `PathCurveFollower` steers a mover along it. A
  path without slopes, such as a walk over open ground, is a row of straight lines.
- A static path has extra waypoints on its curve, at most 128 units apart, with slopes that keep the
  curve the same.
- A door, a jump, or the end counts as reached within 12 units. A static path's end follows its own
  rule ([when the patrol ends](../../skyrim/ai/static-pathing-patrols.md#when-the-patrol-ends)).
- A walker that is [off its path](../../skyrim/ai/navigation.md#off-the-path) searches again at
  once, from where it is to the same target, and a failed search gives up.
- A walker whose race has ramps
  [slows before the end](../../skyrim/ai/static-pathing-patrols.md#slowing-at-the-end), and before
  each door and ledge crossing on its path.
- `NPCMover` tests the box for [the doors on its
  path](../../skyrim/ai/navigation.md#doors-on-the-path), and the cell streamer finds the door: the
  one with the lowest FormID whose collision, where it is now, touches the box. The new path at an
  open door is found within the frame. `NPCDoorTurns` lets the walkers take turns, two in a frame.
- At a load door, the mover stands at the door point until its [door
  trip](npc-door-travel.md#in-opensky) moves its capsule to the paired door.
- At a ledge crossing, the mover leaves its walk controller and follows an arc to the landing
  point. The arc peaks 32 units above the higher end. It takes the horizontal distance over the
  run speed, between 0.35 and 1.2 seconds. The controller starts again at the landing.
- In water, the mover swims by the player's rule ([ground and water
  contact](../../skyrim/physics/ground-and-water-contact.md#water)). It walks
  out where the ground rises under it. A swimmer uses the swim gait and the swim speed, and reaches
  a waypoint on the bed below it.
- Other actors' bodies are solid to a walker: the player and every actor, each an upright capsule of
  its radius, or a walking long body's end spheres and body capsule. A walker plans round the
  standing actors ahead and fails its path when bodies hold it ([blocked
  walks](../../skyrim/ai/navigation.md#blocked-walks)). A rider, the player included, is no body: it
  takes up its vehicle's space. A horse that tows a cart does not meet the actors on or pulling the
  same carts ([opening cart ride](../world/opening-cart-ride.md#tullius-at-the-gate)). A marker
  another actor stands on counts as reached, or both would wait for it. The game has no such rule;
  it is OpenSky's own.

A walker that is stuck, that actors hold too long, or whose path stops short of its goal fails its
walk at once ([when a path fails](../../skyrim/ai/failed-paths.md)). The mover does not search again
by itself: the procedure of the actor's package decides that. Each package walk names its goal
radius, and a walk that names none uses 35.

## Blocked walks

OpenSky builds the avoid zones and the zone just ahead of a stuck walker. `NPCAvoidanceMemory` holds
the actors a walker watches, and the walker plans again by the
[game's rules](../../skyrim/ai/navigation.md#blocked-walks). An actor's box is the bound of its
skeleton, and its capsule stands in without one. The search runs within the frame, so no old path is
followed meanwhile.

`TouchedBodies` keeps the list of near bodies for the [stairs
rule](../../skyrim/ai/failed-paths.md#on-stairs-material), one list for each walk. All the shapes
of a reference count as one body. A list that starts with several bodies puts the land first, then
the fixed bodies, the carts, and the other actors.

`NPCStuckCheck` is the window of the stuck check. The movement runtime reports how each navmesh walk
ended, and the cell streamer counts the failures and plans the fallback. Both searches of the
fallback run within the frame. The count and the waiting move are a world-state component, so the
`PTHF` chunk [saves](../formats/save.md) them. `state packages <ref>` shows the count as
`moverFailures`, with the fallback point while the actor waits to move there.

## Position and triggers

While an actor walks, drawing, melee targeting, and combat read the mover's position. The saved
transform is written only at four moments: arrival, giving up, entering a new navmesh cell, and
just before a save. The cell builder applies saved transforms to actors too, so a rebuilt actor
starts where it was. No fixed step writes it.

A walk or a turn starts where the actor is drawn. That is the mover's own pose when it has one.
After a load the movement runtime is empty, so it is the saved transform, and only then the
placed `ACHR`.

The published heading follows the placement rule: `angleZ` turns clockwise from north
([player camera](../camera/player-camera.md)). A walk direction is an angle counter-clockwise from
+X, so the heading is a quarter turn minus the walk angle. An actor that walks east is drawn
facing east.

### Standing height

An `ACHR` height can sit inside the road or floor mesh the actor stands on. In Helgen, the
prisoners are placed up to a knee deep in the cobbled road. The game's character controller
pushes an actor out of the floor. The cell build does the same: it lifts an actor onto the
highest walkable static surface above its feet, up to half the actor capsule. A floor higher than
that is a roof or a bridge over the actor, so the actor stays where it is. An actor is never
moved down.

Each moving actor checks which trigger volumes it is in once per frame. The trigger event carries
the actor when it is not the player, so scripts get that actor as `akActionRef`. When a move ends,
the actor leaves any volumes it is still in.

## Animation and its cost

Movement and animation meet in one value: actor, direction, gait, yaw, and frame time. It has no
writable transform, so a later combat or package system can use it without becoming a second owner
of movement. The app plays `mt_walkforward.hkx` or `mt_runforward.hkx` for the actor's gender. The
clips play in place while the capsule moves the actor. Combat clips still interrupt and return
([actor animation](../animation/actor-animation.md)).

Eight walkers have a CPU budget of 2 ms in a 16.67 ms frame. Why NPCs
use in-place clips instead of full behavior graphs was measured, not guessed: eight vanilla
behavior graphs cost more than the whole 2 ms budget even in an optimized build, before
collision, paths, triggers, or drawing. The clip drive uses a small part of the budget.
`make test PLAN=Perf` measures both ([testing](../testing.md)).

## Debug overlay

The navigation overlay reads the same graph as the search. It fills triangles with one colour per
cell, highlights the latest current corridor, and draws its waypoint line. Both toggles are off by
default. `openskycli render --navmesh-overlay` captures it ([CLI](../tools/cli.md)).

## Swimming after the player

OpenSky keeps one trail: while the player swims, it drops a point every 128 units and keeps the last
64. When a move finds no navmesh path, and its target is within 512 units of the newest point, the
actor joins the trail at its nearest point, within 1,024 units, and swims along it to the target.
Leaving the water keeps the trail, so a follower left on the far bank still crosses.
