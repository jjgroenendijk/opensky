---
type: Game Behaviour
title: Velocity obstacles
description: How a walker of a race with flags 2 0x1 steers round moving actors, and who gives way to whom.
tags: [engine, navigation, pathfinding, actors, ai, avoidance]
---

# Velocity obstacles

A walker steers by velocity obstacles while `bUseVelocityObstacles:Pathfinding` is on (the
default) and its race has flags 2 `0x1`, or it has no race ([race data](../formats/race-data.md)).
Most playable races and many creatures have the bit. Horses, dogs, wolves, and dragons do not.

A walker on a static path never steers this way, whatever its race
([static-pathing patrols](static-pathing-patrols.md)). The steering takes its obstacles only from
the walk's actor avoidance and from the navmesh edges around it, and a static-path walk has
neither. Its path request also ignores all actors. So a cart horse on its patrol, or anyone on a
static patrol, keeps to its curve, and only a body in the way stops it.
The other checks on a blocked walk are in [blocked walks](navigation.md#blocked-walks).

## The steering

All tests are flat. An obstacle is a circle of both radii added, moving at the other actor's
velocity. Each frame:

1. Goal held. This needs the actor-avoidance list, so it never runs on a static path or for a
   horse. When an obstacle circle covers the path's goal circle whole, lies nearer to the
   goal than the walker, and the walker would reach the goal within 1 s, the walker stands
   (speed 0) and its blocked time grows ([the goal circle](#the-goal-circle)).
2. Wanted velocity. The wanted heading is [the direction toward the curve of the
   path](following-a-path.md#steering-along-the-curve). When the wanted heading and speed hit no
   watched actor within 1 s, standing actors included, nothing changes and the blocked time goes
   back to 0. A walker that already overlaps an obstacle counts a hit only when its own velocity
   plus the obstacle's points toward the obstacle.
3. Candidates, in this order: the direction of the curve at the point nearest to the
   walker at the wanted speed, then that direction turned
   +45°, +90°, -45°, and -90°. The first one that hits no moving actor (faster than 5 units a
   second) within 1 s, and no [open navmesh edge](#open-navmesh-edges) within the walker's stopping
   time, is taken, and the blocked time goes back to 0.
4. When the forward walk speed of the walker's movement type is below half the wanted speed,
   the wanted heading at half speed is tried last, against moving actors only. On stairs a half
   speed below 80 [becomes 80](failed-paths.md#the-speed-on-stairs) afterwards.
5. With no clear candidate the walker keeps its heading at speed 0, and the frame time adds
   to its blocked time.

The [limit in bends](following-a-path.md#slowing-in-bends) holds for the speed that comes out.

There is no cost term and no sampled velocity field: the first clear candidate wins. A steered
walker keeps facing its path when its movement type has left and right walk and run speeds
above 0. Otherwise it faces the heading it moves on.

Example: two guards walk at each other down a street. The smaller one finds its path blocked within
1 s, tries the path direction, then turns 45° and walks past. The larger one does not avoid the
smaller one, and walks straight on.

The stopping time is the wanted speed divided by the deceleration, kept between 0.25 s and 1 s. With
a deceleration of 0 or less it is 0 before these limits. The walker's own radius in all tests is
half the larger of its box's X and Y sizes times its scale, at least 16. Its collision shape is not
used.

Example: a walker that wants 370 units a second and slows by 370 units a second in each second has a
stopping time of 1 s. At a walk of 80 it is 0.22 s, so 0.25 s counts.

## The goal circle

The goal circle has the goal radius of the path request when the path ends at the real goal: on the
last leg, on a partial path, or with an exact end. On an earlier leg its radius is 10, at the end of
that leg. A request of an actor with a radius of 0 or less uses 35.

| Walk | Goal radius |
| --- | --- |
| Travel, Escort, and a Wander on its way to its area | The radius of the package location |
| Sandbox on its way to its area | The location's radius, at least 35 |
| A point of a Wander | 2.5 × the actor's radius |
| Follow | The follow radius |
| A walk to a mount | 50 |
| Patrol | The marker's own radius. An idle marker, or a marker with radius 0, gives 35 |

One marker base object of the game gets at least 35 on a patrol. Which one is not known.

## Open navmesh edges

An edge counts as open when it has no neighbour of any kind. An edge with a link, also a ledge up or
down, is not open. The walker collects the open edges near it:

- The reach is the walker's stopping distance at the top speed of a walk: speed² ÷ (2 ×
  deceleration). With a deceleration of 5 or less it is 0.
- The triangles looked at touch a flat square round the walker, with a half side of reach × √2.
  Height has no limit here.
- An edge is kept when its nearest point is closer than the reach, in 3D, and its walkable side
  faces the walker, seen from above.
- The list is made again after the walker has moved more than half the stopping distance, or after
  stopping distance ÷ speed seconds.

The kept edges are joined into chains, and each chain is moved to the walkable side by d. Here d is
half the X size of the walker's box times its scale, at least 16. Edge A joins edge B only when the
last vertex of A is the first vertex of B, by number, in the same navmesh. Edges of two navmeshes
never join, also when they touch. A chain ends where the next edge was not kept. A closed ring of
kept edges is left out as a whole.

The points of a moved chain take the height of their corner vertex:

| Corner | Points |
| --- | --- |
| Inner corner, up to 180° | One, where the two moved lines meet |
| Outer corner, a turn of at most 45° | One, where the two moved lines meet |
| Outer corner, a turn over 45° | Three, each at distance d from the vertex: square to the first edge, in the middle direction, and square to the second edge |
| Nearly straight, the sine of the turn at most 0.1 in size | One, at distance d square to the first edge |
| Start of a chain | Three at distance d from the vertex: straight back along the edge, the diagonal, and square to the edge |
| End of a chain | The same three in reverse order, with the last one straight on |

An edge with a flat length of 0.1 or less counts as missing at a corner. With both edges missing
there is no point.

The test of a candidate velocity is flat. A line goes from the walker along the candidate. The
candidate is blocked when the line crosses a moved chain from the walkable side in less than the
stopping time. When the line crosses nothing, the candidate is free if the walker is on the walkable
side of the nearest piece of a chain, and blocked at time 0 if not. So a walker that already touches
an edge is past the moved chain, and all five candidates are blocked. Only the try at half speed,
which ignores edges, can move it. Otherwise it stands.

One more check runs each frame. When the walker's present velocity would cross a moved chain outward
within 1/30 s, and the path ahead does not cross that chain, the path is asked for again from where
the walker is.

## Who gives way

The walker watches the actors that [blocked walks](navigation.md#blocked-walks) lists, at most 10,
without the [actors that the walk leaves out](navigation.md#actors-that-a-walk-leaves-out). An
obstacle's radius is half the larger of its bound's X and Y sizes, times its scale, and at least 16.
The player is watched only while the walker detects it.

A walker avoids an actor only when that actor ranks above it:

- A dead or dying actor ranks lowest, so nobody avoids it.
- A moving actor (its AI moves it faster than 5 units a second) ranks by its radius rounded down,
  then by a number that the game gives each reference while it runs. A smaller mover gives way to a
  larger one. At the same size, the mover with the lower number gives way. The number is not the
  FormID and not the load order. No record, script, or save shows it, and it may differ on each run.
- Every other actor, standing or not moved by AI, ranks highest.

The walker's own rank uses the speed it wants. Only this steering builds blocked time.

## Blocked for too long

The walk reports itself blocked when its blocked time is over `fMaxTimeBlockedByActors` (1 s), a
watched actor matters, and the path left is longer than half the walker's box length. The box length
is the Y size, at least 32, times the scale. Then:

- a loaded walker within the goal radius, and within 180 units of the goal's height, ends its walk
  as arrived;
- any other path fails, whatever the kind of walk. The failure counts for the
  [fallback](navigation.md#a-walk-whose-path-fails), and the procedure goes on as after any [failed
  path](package-schedules.md#a-walk-whose-path-fails);
- a static path ignores the report, and a flyer has no answer to it. An actor in a cell that is not
  loaded most likely never makes it.
