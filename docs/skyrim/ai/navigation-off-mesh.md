---
type: Game Behaviour
title: Paths off the navmesh
description: How the game puts a path's start and goal on the navmesh, joins a point beside it, tries a
  straight line before the search, and what a fighter does when no path reaches its target.
tags: [engine, navigation, navmesh, pathfinding, combat]
---

# Paths off the navmesh

A path request has a start and a goal. Before the search in [navigation](navigation.md#search)
runs, the game puts both ends on a navmesh triangle. This page describes that step, the
straight-line check that can skip the search, and how combat handles a target no path reaches.

## A point on a triangle

Only the navmeshes of the cell that contains the point count. A cell with no `NAVM` record has
none, so every point in it is off the navmesh.

A triangle holds the point when the point lies inside it seen from above, in X and Y. When
several triangles hold it, as on a bridge over a path, the one nearest in height wins. The
search stops at the first triangle less than 40 units away in height. There is no height limit
and no reach to the side. A point inside no triangle is off the navmesh.

Example: an actor stands on a rock 30 units beside the navmesh edge. No triangle holds its
feet, so it is off the navmesh, even though the edge is close.

## Joining the navmesh

A point off the navmesh in a cell with loaded navmeshes is joined by an edge search:

1. Collect the open edges, edges with no neighbour, of the navmeshes within 512 units.
2. For each edge, take the point on it closest to the point, moved 10% towards the centre of
   its triangle. Keep only points less than 512 units away in X and Y.
3. Try the 10 nearest points, nearest first, with a ground walk (below).
4. The first point the walk reaches joins the path: the actor walks to it, then on along the
   navmesh.

A ground walk tests with physics rays, not with the navmesh. It moves in steps of
max(actor radius, 32) units. Each step casts a level ray 32 units above the ground and fails
when it hits something. It then casts a ray down to 256 units below the ground and fails when
it finds no ground. The last step lands on the target point, and the ground there must be within
64 units of that point's height. A request made on the main thread queues the walk, so its
answer comes on a later update.

A start that no point joins fails. A start in a cell with no navmesh data, or whose navmeshes
are not loaded, fails at once: the game does not look for navmesh further away.

```mermaid
flowchart TD
    P[Start point] --> C{Its cell has loaded navmesh?}
    C -- no --> F[Start fails]
    C -- yes --> T{A triangle holds it?}
    T -- yes --> S[Search from that triangle]
    T -- no --> E[Edge search, 512 units, 10 points]
    E --> W{A ground walk reaches a point?}
    W -- yes --> J[Walk to the point, then search]
    W -- no --> F
    F --> D{Goal less than 512 units away in X and Y?}
    D -- yes --> G{Ground walk straight to the goal?}
    G -- yes --> R[Path: start, goal]
    G -- no --> N[No path]
    D -- no --> N
```

A goal off the navmesh, in a cell that has navmesh, uses the same edge search round the goal:

- An edge point within the goal radius in X and Y ends the path there. The goal radius is 35 when
  the request gives none. The height test is: goal height minus point height above -64 and
  below 180.
- Else a ground walk from each edge point to the goal is tried. The first that passes carries
  the path on, off the navmesh, to the goal.
- Else the path goes to the nearest edge point. When the closest point of that edge to the goal
  is within the goal radius, with the same height test, the path is complete. Otherwise it is
  marked incomplete.
- With no edge point at all, the path fails.

A goal in a cell with no navmesh data is reached only by the direct ground walk below.

A direct ground walk from the start to the goal is also tried:

- after a start failure, when the goal is less than 512 units away in X and Y;
- when the start and goal are closer in X and Y than twice the sum of their distances to their
  nearest edge points;
- after the navmesh search fails, when the start and goal are less than 512 units apart in X and
  Y, the actor's radius is under 80, and a navmesh line between them is blocked.

When it passes, the path is the start point and the goal point.

## The straight-line check

With `bUseStraightLineCheckFirst` on, the default, the game tries a straight line before every
navmesh search. It is skipped when the request has avoid zones, and when the goal point carries
a special mark, probably a door crossing.

The check walks the navmesh, triangle to triangle, along three lines. Both ends must be on a
triangle, after any joining above.

- The centre line goes from the start to the goal and must end in the goal's own triangle.
- Two side lines sit to the left and right, offset by 0.9 x the actor's path radius. When the
  whole distance is shorter than the radius, the offset is 0.9 x the distance. Each side line is
  pulled in at both ends by half the offset.
- A line fails at an edge with no neighbour, and at an edge link of type 1.
- The search's triangle rules hold: an actor with a radius over 80 stays off "no large creatures"
  triangles, an actor that cannot swim or fly stays off water triangles, and an actor that cannot
  walk stays on water triangles.
- A line crosses at most 1,000 triangles. There is no length limit.

When all three lines pass, no search runs. The path is the start, then the goal, with extra
points where the navmesh height along the line changes sharply.

## Combat paths

Combat builds its paths by its own steps:

1. Both the fighter and the goal must stand in cells with navmesh data. Otherwise the path fails
   at once.
2. A fighter off the triangles, with the target at most 1,024 units away, tries a straight
   ground walk.
3. A fighter or goal off the navmesh is joined by the edge search, 512 units each.
4. The straight-line check runs, then the triangle search. A partial path counts only when the
   request allows it and its end is more than 64 units from its start.

The advance looks for a place to stand near the target. When the target stands off the
triangles, the advance goes to the target's own position. While no movement runs, a fighter on a
triangle, outside a known unreachable place, asks for the path again every 0.25 s. Otherwise it
waits until 1 s has passed since the advance began, and the advance fails. The fighter does not
move in that time.

A failed advance gives the target an unreachable distance: the advance's [inner
radius](#the-inner-radius), plus the greatest reach of the present weapon, plus both bodies' sizes.
While it is set, a weapon or spell whose greatest reach plus both bodies' sizes is not more than
that distance counts as out of range. Equal is out. One case stays in range: a weapon whose least
reach plus both sizes is already at or past that distance. So the fighter equips a bow or a ranged
spell if it has one. The ranged movement takes over when the chosen item's reach minus the bodies'
sizes is over 1,024 units. A fighter with no ranged item keeps advancing: it stands, tries again,
and fails again about once a second. Every 3 s the game tests a path to the target, and clears the
mark when the path's end comes within the two bodies' radii of the target.

Example: a bandit with a sword and a bow stands in a cell with no navmesh. Its advance fails after
one second. The sword reaches 141 units, the two sizes add up to 40, and the inner radius is 0. So the
unreachable distance is 181. The sword reaches exactly 181 with the sizes, so it is out of range,
and the bandit draws its bow. A wolf has no ranged item, so it stands and retries.

Every walking actor follows these rules; the advance tests no race. Only fliers have their own
branch.

### The inner radius

The inner radius of an advance is `fCombatAdvanceInnerRadiusMax` (256) times the defensive
multiplier minus the offensive multiplier of the combat style. It is 0 when that is 0 or less. In
the player's fight, the offensive value is lowered when many fight one target. The radius is also 0:

- against a staggered target;
- when the fighter was last hurt more than 10 s ago;
- when the fighter's own reach and the enemy's reach differ by more than the inner radius.
