---
type: Subsystem
title: Static-pathing patrols
description: How a Patrol package with "Static Pathing?" set walks - one smoothed path through all its markers, no navmesh, no stuck or blocked rules, full collision - and when such a patrol ends and the next package takes over.
tags: [engine, ai, packages, navigation]
---

# Static-pathing patrols

A Patrol package has a Bool input "Static Pathing?", the last of its six inputs by the `BNAM`
names of the vanilla template `PatrolStaticPathing` (`0001722F`). When it is true, the patrol
does not search the navmesh. The opening's cart horses use it
([opening cart ride](opening-cart-ride.md)).

## The path

When the patrol starts, the game builds one path. It starts where the walker stands, goes
through the start marker, and then through every linked marker to the last one. There is no
request per leg, and no navmesh search at any time.

The path is a smooth curve through the points. At each point, the curve's direction is half the
vector from the point before to the point after. The first and last points use their one
neighbour. So the line bends a little near each marker.

Example: a horse stands at (22580, -79865), and its markers are A (21406, -79363) and
B (20853, -79361). At A, the curve's direction is half of B minus the start:
((20853 - 22580) / 2, (-79361 + 79865) / 2) = (-863.5, 252).

## Following the curve

The walker does not walk from marker to marker. Each update it steers toward a point on the curve
a little ahead of it:

1. Closest point. The follower keeps the point on the curve closest to the walker. It searches
   forward only, refining each segment about 10 times. It moves on to the next segment while the
   best distance is at least 10 units and still falls. It never goes back along the curve.
2. Target. The target lies further along the curve than the closest point, by the walker's
   horizontal distance d from the curve. A walker held in place does not push the target on.
3. Direction. With R the walker's radius, w = clamp(d / (2R), 0, 1). The wanted direction is
   w times the unit vector to the target, plus (1 − w) times the curve's own direction there.
   - For d up to 0.1 the curve's direction alone is used.
   - When the curve's direction is near zero or points away from the target, the chord to a point
     10 units further along is used instead.
   - At the end of the curve, the walker aims at the last point.

So a walker on the curve follows its direction, and a walker pushed off it turns back toward it,
more strongly the further off it is.

Example: a horse of radius 52.7 that a rock pushed 50 units off the curve has w = 50 / 105.4 =
0.47. It aims at a point 50 units ahead along the curve with almost half its direction, and keeps
the rest along the curve.

At the start, a walker that faces 15 degrees or more away from the wanted direction first turns in
place until it is within 5 degrees. Then it walks. A walker moves only along its facing and turns
at its movement type's rotate speed ([NPC path following](navigation.md#npc-path-following)), so a
horse cannot step sideways.

A walker more than 5R from the curve gets an off-path result. What the patrol does with it was not
traced.

A static patrol runs at any AI process level. A walker whose 3D is not loaded, or that is not in
full AI mode, is placed along the curve without collision.

## What the walk leaves out

A walker on this path moves with a smaller set of movement parts than a navmesh walk
([blocked walks](navigation.md#blocked-walks)):

| Part | On a static path |
| --- | --- |
| Path following, stairs help, turning, speed control | Yes |
| Stuck check, with its avoid zone | No |
| Actor avoidance: zones round standing actors, steering round actors, the 1 s blocked limit | No |
| The warp fallback after repeated failures ([a walk whose path fails](navigation.md#a-walk-whose-path-fails)) | No |
| The check that keeps a walker on the navmesh | No |
| The check that keeps a walker inside the loaded area | No |
| Avoid boxes | No |

The path request is also marked to ignore all actors. So:

- The path never fails because the walker is stuck or blocked.
- No avoid zone is made, ahead of the walker or round actors.
- No new path is planned, before or after a blockage.
- No "movement blocked" event is raised.
- The walker keeps pushing along the same curve for as long as something holds it.

## What it collides with

Static pathing changes only how the walk is planned. A loaded walker in full AI mode keeps its
normal character body, with gravity, steps, and slopes. Nothing skips collision. It meets static
walls and buildings, rocks, trees, the terrain, other actors' character bodies, and other carts.
Its own character body holds it on the ground. Nothing pins it to the line's height.

What a rock on the line does depends on its height ([steps](ground-and-water-contact.md#steps)):

- An edge the body's round bottom rolls over is passed. For a horse's end sphere that is up to
  about 16.8 units.
- A higher edge that the step probe passes over is a step. The walker rides up it as a 45-degree
  ramp. For a horse that is an edge below the probe at 62.8 units.
- A higher rock is a wall. The walker slides along it, and the curve follower turns it back
  toward the line. A rock that blocks the whole way holds the walker, and it keeps pushing.

## When the patrol ends

```mermaid
stateDiagram-v2
    [*] --> Walking: package starts, path built from the walker's place
    Walking --> Walking: blocked, keeps pushing
    Walking --> Done: path follower reaches the end of the whole path
    Done --> Walking: repeatable, new path from where it stands
    Done --> NextPackage: next pick
    Walking --> Idle: movement replaced or cancelled
    Idle --> Walking: package starts again
```

- The patrol is done only when the path follower reaches the end of the whole path. The patrol
  radius plays no part, so a walker held short of the last marker never finishes.
- It does not stop at the markers between.
- A repeatable patrol builds a new path from where the walker stands, through all markers again.
- Once it has sent its path, the patrol does not ask again. If something replaces or cancels that
  movement, the patrol stays idle until the package starts again.
- The patrol starts only when the walker has an active movement controller and the start marker
  is in the same worldspace or interior as the walker.

A Must Complete package without a duration is not let go by the 15 s pick timer while its tree is
not done ([when to pick again](package-schedules.md#when-to-pick-again)). So a horse on such a
patrol changes package only when it reaches the end. Its tree-end pick then picks the next package
at once.

## A horse that tows a cart

Steering, the stuck check, and path failure treat a towing horse like any other walker. The cart
never slows or blocks its own horse: the hitch pulls the cart behind a helper that follows the
horse's spine, and no force acts back on the horse ([cart tow rig](cart-tow-rig.md)).

## In OpenSky

OpenSky builds the same curve, from the walker's feet through every marker, and sends it as one
walk. It places points along the curve every 128 units, and the last point is the last marker
itself. The walker steers by the game's rule on that row of points: the closest point searched
forward only, the target ahead by its distance from the curve, and the blend of the two. It turns
in place at the start, and moves only along its facing. Its radius in the blend is its capsule
radius, or the end sphere radius for a long body. The walk runs with the walker's full collision
query and ground, with no stuck check, no actor avoidance, and no new path. A blocked walker pushes
on, and the patrol is done only when the walk reaches the last marker. The player, when a scene
package drives it, walks the same curve with its own capsule.

- [WARNING] The 128-unit spacing of the points along the curve is OpenSky's choice. The game's
  path follower reads the curve itself.
- [WARNING] OpenSky moves the closest point on to the next segment when it reaches the end of its
  segment, too. The game moves on only while the walker is at least 10 units off the curve.
- [WARNING] The end sphere radius as a long body's radius in the blend is OpenSky's choice.
- [WARNING] OpenSky has no off-path check at 5 radii.
- [WARNING] A walk that OpenSky cannot start, for example because every mover slot is taken,
  starts the same path again on a later update. The game's patrol stays idle until the package
  starts again.
