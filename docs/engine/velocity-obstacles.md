---
type: Subsystem
title: Velocity obstacles
description: How a walker of a race with flags 2 0x1 steers round moving actors, who gives way
  to whom, and how OpenSky's steering differs from the game's.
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
   (speed 0) and its blocked time grows.
2. Wanted velocity. When the wanted heading and speed hit no watched actor within 1 s,
   standing actors included, nothing changes and the blocked time goes back to 0. A walker
   that already overlaps an obstacle counts a hit only when its own velocity plus the
   obstacle's points toward the obstacle.
3. Candidates, in this order: the path direction at the wanted speed, then that direction
   turned +45°, +90°, -45°, and -90°. The first one that hits no moving actor (faster than
   5 units a second) within 1 s, and no open navmesh edge within the walker's stopping time
   (kept between 0.25 s and 1 s), is taken, and the blocked time goes back to 0.
4. When the forward walk speed of the walker's movement type is below half the wanted speed,
   the wanted heading at half speed is tried last, against moving actors only.
5. With no clear candidate the walker keeps its heading at speed 0, and the frame time adds
   to its blocked time.

There is no cost term and no sampled velocity field: the first clear candidate wins. A steered
walker keeps facing its path when its movement type has left and right walk and run speeds
above 0. Otherwise it faces the heading it moves on.

Example: two guards walk at each other down a street. The smaller one finds its path blocked
within 1 s, tries the path direction, then turns 45° and walks past. The larger one does not
avoid the smaller one, and walks straight on.

## Who gives way

The walker watches the actors that [blocked walks](navigation.md#blocked-walks) lists, at
most 10. An obstacle's radius is half the larger of its bound's X and Y sizes, times its
scale, and at least 16. The player is watched only while the walker detects it.

A walker avoids an actor only when that actor ranks above it:

- A dead or dying actor ranks lowest, so nobody avoids it.
- A moving actor (its AI moves it faster than 5 units a second) ranks by its radius rounded
  down, then by a fixed number per actor. A smaller mover gives way to a larger one.
- Every other actor, standing or not moved by AI, ranks highest.

The walker's own rank uses the speed it wants. Only this steering builds blocked time. Past
`fMaxTimeBlockedByActors` (1 s), with more than half the walker's radius of path left, the
walk reports itself blocked, and the path's owner may fail the path.

## In OpenSky

OpenSky builds the steering, the ranks, and the 1 s blocked limit. It differs in these ways:

- An obstacle's radius is its character capsule's radius, at least 16, not its bound's.
- Movers of one size give way in the order of their reference's object ID.
- A walker has no deceleration, so the navmesh edges are judged over 1 s.
- The goal circle is the waypoint tolerance, 12 units. The game uses the path's own goal radius.
- An open edge counts when one of its triangle's corners lies within 128 units of the walker's
  feet in height. An edge the walker already touches counts only while it moves toward it.
- A walker held past the 1 s limit gets one new search. A Patrol then walks to the same point
  again on the next update. Other procedures fail as
  [package schedules](package-schedules.md#in-a-session) describes.
- An actor that walks but has no mover, such as a fighter, counts as standing.

`openskycli game debug avoidance on|off` sets the switch, and `state packages <ref>` shows
`moverSteering`: `zones`, or `velocityObstacles` with the heading taken and the blocked time.
