---
type: Game Behaviour
title: When a path fails
description: How the game sees that a walking actor is stuck, how it counts failed paths, and how the
  fallback after three failures can move the actor.
tags: [engine, ai, navigation, pathfinding, actors]
---

# When a path fails

An actor on a path can meet something that the path does not know. The [stuck
check](#the-stuck-check) sees this, the game [counts the failure](#counting-failures), and after
three failures at one spot the [fallback](#the-fallback) can move the actor. The other checks of a
walk are on the [navigation](navigation.md#blocked-walks) page. A static path has none of this
([static-pathing patrols](static-pathing-patrols.md)).

## The stuck check

The check compares where the walker wanted to go with where it went. Each frame in which it follows
a path adds two lengths, both in 3D:

- the wanted length: from the walker's last real place to the wanted place, which is the last place
  plus the planned velocity times the frame time;
- the miss: from the wanted place to the real place now.

The walker is stuck when both of these are true:

- the time in the window is more than T;
- the summed miss is more than 0.9 times the summed wanted length.

This is not the same as a move of less than 10%, because a walker that is pushed sideways also
builds up a miss.

T is at least 1 s. D, the limit for a small move, is at least 0.66 times the walker's radius. When
the walker has an acceleration and a deceleration above 0, both can be larger:

- T = |wanted speed - present speed| ÷ the acceleration, or ÷ the deceleration when it slows;
- D = (present speed + half the speed change) × T.

The window slides. Its length is the larger of T + 0.5 s and 2 s, and the oldest frame drops out
while the rest is still longer than that. A new path, a teleport, a clip that moves the body, and a
move by the [fallback](#the-fallback) empty it. A small move that does not fail the path does not,
and neither does a [knockdown](../physics/ragdoll.md#the-walk-and-the-package). The whole way the
walker was thrown is then a miss in its first update. This check goes before the one for a walker
[off its path](navigation.md#off-the-path).

```mermaid
flowchart TD
    A[Stuck] --> B{"Within the goal radius, seen from above, and less than 180 units from its height?"}
    B -- yes --> C[The walk ends as arrived]
    B -- no --> D{Summed wanted length over D?}
    D -- yes --> E[The path fails; an avoid zone is made]
    D -- no --> F{"On the navmesh of its present path point, or both on no triangle?"}
    F -- yes --> G[Nothing happens]
    F -- no --> H[The path fails]
```

The goal and its radius count only on the last leg of a complete path. With a load door ahead, or on
an incomplete path, the check tests the end of the present leg instead, with a radius of 10 units. At
a door the walker then goes through it. The end of an incomplete path is a failure, however near the
goal is.

The avoid zone is a sphere with the walker's radius and the cost `fDefaultAvoidNodeCost` (32). Its
centre is one walker radius beyond the wanted place, in the 3D direction from the real place to the
wanted place. It goes into the next request only. The walker's place also joins the [stuck
spots](path-fitting.md#stuck-spots) that all actors share.

A frame with no wanted speed adds 0 to both sums, while the time goes on. So a walker that stands is
never stuck. A [wait at a door](navigation.md#doors-on-the-path) adds nothing, and a turn in place
and an idle most likely add nothing too. The check is off [on stairs
material](#on-stairs-material).

Example: a walker of radius 20 wants 80 units a second and pushes against a fence. It has no
acceleration values, so T is 1 s and D is 13.2 units. Just after 1 s the wanted length and the miss
are both a little over 80. The miss is over 0.9 × 80, and 80 is over 13.2, so the path fails.

### On stairs material

The check is off while the last body that the walker touches has a stairs material: a `MATT` record
with `FNAM` bit 0. The slope does not matter. For example, the flat road inside Helgen's gate is
made of `MaterialStoneAsStairs`. A walk that only this road holds never fails, and the
[fallback](#the-fallback) never starts from it.

The game keeps a list of the bodies near each character. It reads the list after each physics step:

- A body joins at the end when its bounding box meets the character's box, which is a little larger
  than the character. When a body leaves, the last one of the list takes its place. Nothing sorts
  the list, and the ground has no special place in it.
- The game visits the list from first to last. A body with no contact point is skipped. Any other
  body replaces the result of the one before it.
- The material of a body is the one of its first contact point whose normal points up or is level.
  The normal points from the body to the character. A point counts up to about 7 units (0.1 Havok
  units) away.
- A body whose normals all point down, a body with no material, and another character are not
  stairs.
- When no body has a contact point, the last result stays.

So a cart, a wall, or another character that the walker meets on such a road normally decides,
because it joined the list after the road. The check then runs. The window is emptied whenever the
check turns off or on, so the walk fails just over 1 s after the cart began to hold the walker. When
the check was on before, on an ordinary road, the window still holds up to 2 s of free walking. The
walk then fails after about 1.8 to 2 s.

Example: the list is an old wall, the road, and a cart. The walker leaves the wall behind, and the
cart takes the wall's place. Now the road is last, and the check is off.

These rules are for a rigid-body controller, which every human NPC has. A proxy, such as a dragon's,
keeps the first material it finds in each update.

The window is measured on stairs too. Only its result is not used there.

### The speed on stairs

The same result raises a slow walk. On stairs material, a wanted speed from 5 up to 80 units a second
becomes 80. The 5 is fixed, and the 80 is a setting of the pathfinding group of the INI file. Neither
depends on the size of the actor. The order in each update is:

1. The path and the [steering](velocity-obstacles.md#the-steering) choose a heading and a speed. A
   stop stays a stop. A half speed of 40 becomes 80 in the next step.
2. The stairs rule raises the speed.
3. The [brake for the end of the path](static-pathing-patrols.md#slowing-at-the-end) lowers it.
4. The run speed of the movement type limits it.
5. The acceleration or the deceleration limits how fast the real speed follows.

Example: a walker stands, wants 60, and accelerates at 370. On stairs it wants 80 and has it after
0.22 s.

The rule holds for every loaded actor that walks a path, a horse on a static-pathing Patrol
included. It does not hold for the player, a horse that the player rides, a flyer, or an actor that
is not loaded.

A walker on a navmesh path that is held on stairs also brakes less. Held means that both conditions
of the stuck check are true; the small-move limit D does not count. The speed that the brake aims at
is then at least 80, not 5, until no distance is left.

## Counting failures

The game counts path failures per actor. Each of these is a failure:

- the search found nothing;
- the walker is [stuck](#the-stuck-check), and the path fails;
- the walker is [off its path](navigation.md#off-the-path), and no new request can start;
- other actors blocked the walker for more than 1 s;
- the walker reached the end of an incomplete path.

A partial path most likely does not count while it is walked. A combat request does not count.

Only failures at about the same spot add up. The actor's place must be at most `fMinFailureDistance`
(50) units, in 3D, from its place at the last failure, and in the same worldspace or the same
interior cell. Otherwise the count starts again at 1. The count goes back to 0:

- when a path is completed. Getting a new path is not enough;
- when a request that does not count failures fails, such as a combat request;
- when the actor is in dialogue with the player;
- when the actor unloads;
- when both searches of the [fallback](#the-fallback) are finished, whatever they found.

The count is saved. A change of package does not clear it, and a fight alone does not either. A
change of cell clears it only through the test of the place.

## The fallback

At `iWarpMaxPathFailureCount` (3) or more failures the game runs two searches in the background:

| | Path A | Path B |
| --- | --- | --- |
| From, to | From the goal to the actor | From the start of the failed request to its goal |
| Radius | The actor's own | 5, a very thin actor |
| Avoid zones | Up to 32 other actors within 512 units, each with its own radius and a cost of the same number | None |
| Partial path | Allowed | Counts as no path |

The goal is the goal of the request, also when the failed path was incomplete. When a load door was
still ahead, path A starts at that door instead. The start of path A must lie on a loaded navmesh
triangle, which a goal in another cell normally does not. Without a triangle no search runs. The
count then stays at 3 or more, and the game tries again at the next failure.

```mermaid
flowchart TD
    A[Both searches are finished] --> B{"Path B works, and the actor stands on a triangle?"}
    B -- yes --> C[No move; the count goes back to 0]
    B -- no --> D{"Path A gave a path, also a partial one?"}
    D -- no --> E[No move; the count goes back to 0]
    D -- yes --> F["Target: 100 units along path A, from its end near the actor towards the goal, at navmesh height"]
    F --> G{"No path runs, and 5 s are over or nobody can see it?"}
    G -- no --> G
    G -- yes --> H[The actor jumps to the target]
```

The 5 s start when the target is known. They go on while a path runs, but a running path holds the
move back. "Nobody can see it" needs two things: the actor was not drawn in the last frame, and the
target is off the main camera. For the target the game tests a sphere of the walker's radius, with
its centre one radius above the point. The sphere is off the camera when it lies wholly outside the
left, right, top, or bottom edge, or beyond the far depth. There is one odd case: a sphere wholly in
the lower half of the picture also counts as off the camera. A point behind the camera most likely
counts as seen.

While the move waits, these things happen:

| Event | Effect |
| --- | --- |
| A later path is completed, or a combat request fails | The move is dropped |
| The actor is in dialogue with the player, or unloads | The move is dropped |
| The actor is dead, knocked down, unconscious, or getting up | The move waits, and the 5 s stand still |
| It rides a mount, or plays a paired animation | The same |
| A later path fails, a fight starts, or the package changes | Nothing |

A save keeps the target and the time that is left, and a load goes on with them. Searches that still
run are not saved.

The actor keeps its facing, and a mount and its rider move together. A seated actor leaves its seat
at once, with no exit clip. The count and the window of the stuck check are cleared, and the
procedure asks for a new path. Combat walks, static paths, and
actors in dialogue with the player get no fallback. Followers and actors in a scene most likely do.

Example: a guard fails three times at a fallen log. The thin path B is blocked too, and path A comes
from the goal to the far side of the log. The target is the point 100 units back along path A. The
player looks at the guard, so he jumps there after 5 s.
