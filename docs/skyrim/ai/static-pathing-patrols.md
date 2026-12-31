---
type: Game Behaviour
title: Static-pathing patrols
description: How a Patrol package with "Static Pathing?" set walks - one smoothed path through all its markers, no navmesh, no stuck or blocked rules, full collision - and when such a patrol ends and the next package takes over.
tags: [engine, ai, packages, navigation]
---

# Static-pathing patrols

A Patrol package has a Bool input "Static Pathing?", the last of its six inputs by the `BNAM`
names of the vanilla template `PatrolStaticPathing` (`0001722F`). When it is true, the patrol
does not search the navmesh. The opening's cart horses use it
([opening cart ride](../world/opening-cart-ride.md)).

## The path

When the patrol starts, the game builds one path. It starts where the walker stands, goes
through the start marker, and then through every linked marker to the last one. There is no
request per leg, and no navmesh search at any time.

- The marker list is made once: the start marker, then each linked reference without a keyword,
  in order. It stops when there is no next link, or when the next link is already in the list. A
  chain that loops back, on a patrol that is not repeatable, adds the marker where it loops once
  more at the end, so the walk ends back at it.
- No point is dropped or merged. A walker that already stands past the start marker walks back
  to it first. There is no distance limit, and no navmesh leg to the start marker: the first leg
  is a smooth line, even through a building.
- The input "Start At Nearest" has no effect here. The path always uses the whole list from the
  first marker.

The path is a smooth curve through the points. At each point, the curve's direction is half the
vector from the point before to the point after. The first and last points use their one
neighbour. So the line bends a little near each marker.

Example: a horse stands at (22580, -79865), and its markers are A (21406, -79363) and
B (20853, -79361). At A, the curve's direction is half of B minus the start:
((20853 - 22580) / 2, (-79361 + 79865) / 2) = (-863.5, 252).

Example of a walk back: cart horse 2 ends its first patrol at (21519, -79370). Its next start
marker is at (22580, -79865), about 1,170 units back, and the marker after it at (21406, -79363).
The direction at the horse is ((22580 - 21519) / 2, (-79865 + 79370) / 2) = (530.5, -247.5), back
toward the start marker. At the start marker it is ((21406 - 21519) / 2, (-79363 + 79370) / 2) =
(-56.5, 3.5), so the curve turns back almost sharply there. The horse turns in place, walks back
to the start marker, and turns again.

## Following the curve

The walker does not walk from marker to marker. It steers along the curve in the same way as a
walker on a navmesh path ([steering along the
curve](following-a-path.md#steering-along-the-curve)), and it [slows down in
bends](following-a-path.md#slowing-in-bends). So a walker on the curve follows its direction, and a
walker pushed off it turns back toward it, more strongly the further off it is.

The two kinds of path differ in their curve:

| Part | Static path | Navmesh path |
| --- | --- | --- |
| Direction at a point | Half the vector from the point before to the point after | [By the kind of point](following-a-path.md#the-directions) |
| Longest slope at a point | No limit | The length of the shortest stretch beside it |
| Test against the navmesh | No | Yes |

At the start of every new path, a walker that faces 15 degrees or more away from the wanted
direction first turns in place until it is within 5 degrees. Then it walks. The check runs for
every path the standard path follower gets, navmesh paths included, but not again during a walk,
and not when the walker already stands at the path's end. A standing navmesh walker turns at any
angle above 5 degrees. Before the turn, the game tries a start-moving animation whose motion ends
nearest the path, and plays it instead when one fits ([start-moving
animation](#start-moving-animation)). The turn has no time limit: it ends within
5 degrees, or when a new path replaces it. A walker moves only along its facing and turns
at its movement type's rotate speed ([NPC path following](navigation.md#npc-path-following)), so a
horse cannot step sideways.

A walker more than 5R from the curve gets an off-path result. A static path ignores every such
report, so it changes nothing. A navmesh walker reacts to it
([off the path](navigation.md#off-the-path)).

A walker that stands near a later part of the curve can jump there: if it gets 10 or more units
off its own part, for example at the sharp turn of a walk back or after a push, a nearer point on
a later segment wins. This is a side effect of the search rule, not a rule to avoid walking back.

A static patrol runs at any AI process level. A walker whose 3D is not loaded, or that is not in
full AI mode, is placed along the curve without collision.

## Slowing at the end

The walker slows down before the end of the path. With d the distance left and a the deceleration of
its movement type, its top speed is

```text
top speed = sqrt(5² + 2 x a x d)
```

The wanted speed stays at or below this, also where [stairs raise
it](failed-paths.md#the-speed-on-stairs). The real speed changes in one frame by at most the
acceleration, or the deceleration, times the frame time.

A path over the navmesh slows down in the same way. The distance left is measured along the path.
Where the walker must stop at a door or a jump link, it brakes for that point. A race's time for
acceleration, deceleration, or turning of 0.0001 or less counts as 1 s.

Example: with a deceleration of 200 and 100 units left, the top speed is sqrt(25 + 40000) = 200
units per second.

A walker past the end line keeps its last direction and brakes until it is slower than 5 units per
second. Then it has arrived. It has also arrived when it is slower than 5 and within 1 unit of the
end.

## Start-moving animation

Only an actor at the highest AI process level that has the movement parts tries it. The others, and
an actor whose test fails, use the [normal turn](path-animations.md#the-normal-turn). When it is
tried depends on the speed of the walker:

- At 5 units per second or slower, the list is read for any angle.
- Faster, it is read from a turn of 15 degrees, and only when the movement type cannot move
  sideways, as for a horse, dog, wolf, bear, or dragon. A person, draugr, or giant that moves
  already never plays a start animation.
- It is refused when the race avoids others and a collision is predicted within 1 s, and when an
  actor that cannot move sideways has a face target and must turn more than 160 degrees.
- An actor that can move sideways and has a face target of its own never plays a start animation,
  and makes no start turn. It walks off at once and keeps its face on the target.

An actor can move sideways when its movement type has all four side speeds: left and right, walk and
run. Nearly every type of a person has them. The sprint type and the drunk type have none.

1. The candidates come from the Path Start action. The game walks its idle tree depth first, and
   every idle whose conditions pass is a candidate. Before the walk it fills in the values the
   pathing-target conditions read, and it sets them back to 0 after the walk:
   - the offset is 0;
   - the angle offset is the path's direction where the actor stands minus its heading, from 0
     to 360 and growing clockwise;
   - the target speed is the walk or run speed of the actor's movement type, in units per
     second. It is 0 when the path bends more tightly at the actor than the actor's own radius,
     or when avoidance holds the actor;
   - the current speed is the actor's speed along its facing, normally 0, because it stands.
2. For each candidate the game reads the motion of its clips from the [animation
   data](../formats/animation-data.md): travel, turn, length, end speed, and two event times. This
   loads no clip file. It moves the clip's end point into the world with the walker's position,
   rotation, and scale.
3. It finds the path point closest to that end point. The candidate fits when all of these hold:
   - the signed turn to that path point has the same sign as the clip's turn;
   - with d = path left − |clip travel|, deceleration a and goal speed v0: when a ≥ 5,
     (0.8 × |clip end speed|)² < 2·a·d + v0²;
   - the distance along the path to the closest point is below 2 × |clip travel|.

   The path left runs to the next special point, such as a door, or to the goal's radius.
4. The score is the squared flat distance from the end point to its path point. The lowest score
   wins. It must have a [clip set](../animation/clip-loading.md#how-a-set-is-found), and |clip
   travel| must be at most the path left. If not, the walker turns in place; the game does not try
   the next candidate.
5. The game asks for the clip set of the chosen idle only. The walker stands still until the set is
   ready, with no time limit. A new path starts again with a new choice, and a stop ends the wait.
6. Then the game plays the chosen idle. The clip [moves the
   actor](path-animations.md#how-the-clip-moves-the-actor), turned and corrected so that it ends on
   the path: at the point that lies |clip travel| further along the path from where the actor
   stands, facing the path's direction there. Example: `NPC_TurnToWalkRight90` travels 37.5 units.
   When the path starts 100° to the right, the actor ends 37.5 units along it, with a turn of 100°.
   When the actor's graph refuses the idle, the actor walks along the path at once, without the
   normal turn.

A turn-in-place idle has no root travel, so its limit is 0 and it never fits. When only
turn-in-place idles pass their conditions, nothing from the list plays and the normal turn runs.

Example: a clip that travels 120 units on a path with 400 units left passes the last test.
Its closest path point must lie less than 240 units along the path.

The vanilla Path Start trees:

| Actor | Idles |
| --- | --- |
| Human | Under `NPCStartNoSpeed` (movement speed < 24): `NPCTurnToWalk` (target speed > 24, not sneaking, angle 22.5° to 337.5°) and `NPCTurnInPlace` (target speed ≤ 24) |
| Horse | `HorseTurnInPlace` (target speed ≤ 5, not in combat, movement speed ≤ 50) |
| Wolf | `WolfTurnInPlace` and `WolfTurnToRun` |
| Dragon | `DragonTurnInPlace` |

About 20 other creatures have Path Start roots too.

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

The walk also never reads the input "Ride Horse if possible?"
([NPC riding](../world/npc-riding.md#static-patrols)).

## What it collides with

Static pathing changes only how the walk is planned. A loaded walker in full AI mode keeps its
normal character body, with gravity, steps, and slopes. Nothing skips collision. It meets static
walls and buildings, rocks, trees, the terrain, other actors' character bodies, and other carts.
Its own character body holds it on the ground. Nothing pins it to the line's height.

What a rock on the line does depends on its height
([steps](../physics/ground-and-water-contact.md#steps)):

- An edge the body's round bottom rolls over is passed. For a horse's end sphere that is up to
  about 16.8 units.
- A higher edge that the step probe passes over is a step. The walker rides up it as a ramp
  of at most 45 degrees. For a horse that is an edge below the probe at 62.8 units.
- A higher rock is a wall. The walker slides along it, and the curve follower turns it back
  toward the line. A rock that blocks the whole way holds the walker, and it keeps pushing.

## When the patrol ends

```mermaid
stateDiagram-v2
    [*] --> Walking: package starts, path built from the walker's place
    Walking --> Walking: blocked, keeps pushing
    Walking --> Done: path follower reaches the end of the whole path
    Walking --> Walking: repeatable at the end, new path from where it stands
    Done --> NextPackage: next pick
    Walking --> Idle: movement replaced or cancelled
    Idle --> Walking: package starts again
```

- A patrol that is not repeatable is done only when the path follower reaches the end of the whole
  path. The end is reached when the walker's centre is level with or past the line through the last
  marker, measured along the last stretch of the curve. A walker beside the marker on that line
  counts. It then keeps its direction until its speed is below 5 units a second. No radius and no
  other actor plays a part, so a walker whose centre is held short of that line never finishes.
- It does not stop at the markers between.
- A repeatable patrol builds a new path from where the walker stands, through all markers again. It
  is never done, so its package does not end.
- Once it has sent its path, the patrol does not ask again. If something replaces or cancels that
  movement, the patrol stays idle until the package starts again.
- If the path fails, the patrol is neither done nor sent again, the same as when it is replaced.
  The follower fails a path only at its end, and only for a path marked that way. Being held
  never fails it.
- The patrol starts only when the walker has an active movement controller. For a rider, the
  mount's controller is used. The first marker must be in the same cell as the walker when both
  are interiors, and in the same worldspace when both are exteriors. When one is an interior and
  the other an exterior, no path is built. The check runs again every update, so such a patrol
  never finishes. A start marker that cannot be found fails the patrol.

A walk over the border of two attached cells does not touch the path. While a mount is ridden, no
package of its own can replace the path of its rider's patrol ([ridden
mounts](ai-process-levels.md#ridden-mounts)).

A Must Complete package without a duration is not let go by the 15 s pick timer while its tree is
not done ([when to pick again](package-schedules.md#when-to-pick-again)). So a horse on such a
patrol changes package only when it reaches the end. Its tree-end pick then picks the next package
at once.

## A horse that tows a cart

Steering, the stuck check, path building, and path failure treat a towing horse like any other
walker. Nothing in the patrol reads the cart. The cart
never slows or blocks its own horse: the hitch pulls the cart behind a helper that follows the
horse's spine, and no force acts back on the horse ([cart tow rig](../world/cart-tow-rig.md)).
