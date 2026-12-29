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

Only the navmeshes of the cell that contains the point count. A cell with no `NAVM` record has none,
so every point in it is off the navmesh. Which cell contains a point:

- outdoors, the cell of the worldspace whose grid square holds X and Y (each divided by 4096 and
  rounded down). Height does not count, and the persistent cell is never used for this;
- indoors, the cell of the reference;
- for a package location, its worldspace and coordinates, or else the cell it names.

A triangle holds the point when the point lies inside it seen from above, in X and Y. When several
triangles hold it, as on a bridge over a path, the one nearest in height wins. The search stops at
the first triangle less than 40 units away in height. Triangles with the Overlapping flag (`0x20`)
are skipped. There is no height limit and no reach to the side. A point inside no triangle is off
the navmesh.

Example: an actor stands on a rock 30 units beside the navmesh edge. No triangle holds its
feet, so it is off the navmesh, even though the edge is close.

## Joining the navmesh

A point off the navmesh in a cell with loaded navmeshes is joined by an edge search:

1. Collect the open edges, edges with no neighbour, of the navmeshes near the point. Outdoors these
   are the navmeshes of the cells that a square of 512 units to each side of the point touches.
   Indoors they are those of the cell. Loaded navmeshes linked to them that touch the square are
   added. Triangle flags do not count: the edge of a water, obstacle, "no large creatures", or
   deleted triangle is taken too.
2. For each edge, take the point on it closest to the point, moved 10% towards the centre of
   its triangle. Keep only points less than 512 units away in X and Y.
3. Put the points in order. Those with a good height come first: the searching point's height minus
   the edge's height is above -64 and below 180. Inside each group the nearest in X and Y comes
   first. Keep the first 10, and try each with a ground walk (below).
4. The first point the walk reaches joins the path. It is moved another 10% of the rest towards the
   centre, so it ends 19% of the way there. The actor walks to it, then on along the navmesh. The real
   start stays in the path as its own first point. The same extra 10% is added at the goal when a
   ground walk joins it, but not to a point within the goal radius or to the nearest edge point.

A ground walk tests with physics rays, not with the navmesh. It moves in steps of max(path radius,
32) units, and has no width. The path radius is on [the straight-line
check](#the-straight-line-check). Each step casts a level ray 32 units above the ground and fails
when it hits something. It then casts a ray down to 256 units below the ground and fails when it
finds no ground. The last step lands on the target point, and the ground there must be less than 64
units from that point's height. The slope is not tested. A request made on the main thread queues
the walk, so its answer comes on a later update.

Both rays test on the path picking layer, `COLL` layer 42:

- They hit statics, animated statics (so doors and moving scenery), transparent objects (large,
  small, and small animated), trees, water, terrain, ground, large debris, invisible walls,
  collision boxes, cone projectiles, and objects with no layer.
- They pass through living and dead actors, clutter, weapons, props, traps, projectiles, small
  debris, and triggers.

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
  the path on, off the navmesh, to the goal. The goal is then its own last point. A partial path
  does not get it.
- Else the path goes to the nearest edge point. When the closest point of that edge to the goal
  is within the goal radius, with the same height test, the path is complete. Otherwise it is
  marked incomplete.
- With no edge point at all, the path fails.

A goal in a cell with no navmesh data is reached only by the direct ground walk below. The same
holds when only one of the two cells has navmesh: no route is planned, and the request fails unless
that walk works.

A direct ground walk from the start to the goal is also tried:

- after a start failure, when the goal is less than 512 units away in X and Y;
- when the start and goal are closer in X and Y than twice the sum of their distances to their
  nearest edge points;
- after the navmesh search fails, when the start and goal are less than 512 units apart in X and
  Y, the actor's radius is under 80, and a navmesh line between them is blocked.

The navmesh line of the last case is one line, from the start triangle towards the goal. It has no
width and does not look at water or land. It is blocked when the start is on no triangle, at an edge
with no neighbour, at a navmesh that is not loaded, at a ledge up, or after 1,000 triangles. When
the line is clear, no ground walk is tried, and the path has failed.

When the direct ground walk passes, the path is the start point and the goal point.

## The straight-line check

With `bUseStraightLineCheckFirst` on, the default, the game tries a straight line before every
navmesh search. It is skipped when the request has avoid zones, and when the goal asks for a facing:
to stand at an angle, or to look at a point. It does not look at [stuck
spots](path-fitting.md#stuck-spots), so a clear line runs right through one.

These walks ask for a facing:

| Walk | When |
| --- | --- |
| Follow, Wander, Use Idle Marker | Always |
| Travel, Flee | To an idle marker, an `XMarkerHeading`, or a stored point with an angle |
| Patrol | To an idle marker or an `XMarkerHeading` |
| Activate | At an actor, at furniture or an idle marker whose entry point is known, or at a place by the rule of Travel |
| A spectator of a fight that backs away | Always |

Sit, Sleep, and a walk to a talk partner ask for none. Combat ignores the facing.

The check walks the navmesh, triangle to triangle, along three lines. Both ends must be on a
triangle, after any joining above.

- The centre line goes from the start to the goal and must end in the goal's own triangle.
- Two side lines sit to the left and right, offset by 0.9 x the actor's path radius. That radius is
  half the X size of the actor's box times its scale, at least 16. For a flyer it is the flight
  radius of its race times its scale. Each side line is pulled in at both ends by 0.45 x the radius,
  or by 0.45 x the distance when that is shorter than the radius.
- The first triangle of a side line is found by a walk over the triangles from the start's triangle
  to the line's first point. The line may end in any triangle.
- Every line fails at an edge with no neighbour, at a navmesh that is not loaded, and at a ledge up.
  The centre line also fails at every other edge link that is not a portal, so at a ledge down. A
  side line crosses it.
- The centre line fails at each triangle border where one side is water, for every actor. So over
  water the check passes only when the start and the goal are in the same triangle.
- An actor with a radius of 80 or more stays off "no large creatures" triangles. The triangle search
  closes them only above 80.
- The lines do not look at the obstacle flag, so they run through closed and locked doors. The door
  is tested when [the walker reaches it](navigation.md#doors-on-the-path). They pass deleted
  triangles too.
- A line fails at its 1,000th crossing. There is no length limit.

The check runs for each leg of a route. A leg ends at a load door or at the last loaded navmesh.
[Combat](#combat-paths) has other rules for its lines.

When all three lines pass, no search runs. The path is the start, then the goal, with extra points
where the ground is not flat.

The extra points come from a walk along the centre line. The points looked at are the start, each
point where the line crosses a triangle border, at navmesh height, and the goal. The first anchor is
the start. For each later point E, the game tests all points between the anchor and E. When one of
them is 0.25 x the actor's height or more, in 3D, from the straight line between the anchor and E,
the point just before E joins the path and becomes the new anchor. The actor's height is the height
of its box times its scale, or 128 by default.

Example: an actor 128 units tall crosses a ridge 40 units high. The limit is 32 units, so the path
gets a point on the ridge. A bump of 20 units adds none.

## Combat paths

Combat builds its paths by its own steps:

1. Both the fighter and the goal must stand in cells with navmesh data. Otherwise the path fails
   at once.
2. A fighter off the triangles, with the target at most 1,024 units away, tries a straight
   ground walk.
3. A fighter or goal off the navmesh is joined by the edge search, 512 units each. Only navmeshes
   joined by edge links, directly or through others, to the fighter's navmesh are searched.
4. The straight-line check of combat runs (below), then the [triangle search of
   combat](combat-path-search.md), which has its own costs. A partial path counts
   only when the request allows it, which most do not, and its end is more than 64 units from its start.

The lines of combat differ from [the ordinary ones](#the-straight-line-check):

- The centre line uses the triangle search's rules for water and for large actors. At an obstacle
  triangle it asks the lock and owner check. For a race that never opens doors it fails there.
- It must end less than 180 units above or below the goal, in any triangle.
- The side lines are offset by the full path radius and are not pulled in. The triangle that holds
  their first point is searched for, and the check fails when there is none. They fail only at an
  open edge or a ledge up.
- Every line crosses a ledge down as plain ground, so the path has no jump there.
- Avoid zones do not skip the check. A line that meets a zone the fighter does not stand in fails.
- The path is the start and the goal, with no extra points for the height.

An advance, a chase, a flank, and a distant flank skip the check. They always run the search.

The advance looks for a place to stand near the target. When the target stands off the triangles,
the advance goes to the target's own position. While no movement runs, a fighter on a triangle, not
inside a [stuck spot](path-fitting.md#stuck-spots), asks for the path again every 0.25 s. Otherwise
it waits until 1 s has passed since the advance began, and the advance fails. The fighter does not
move in that time. The retry is for the advance only: a chase and a flank fail at once.

A failed advance gives the target an unreachable distance: the advance's [inner
radius](#the-inner-radius), plus 0.75 times the reach of the present weapon, plus both bodies'
radii. A failure only because no [place](../combat/movement.md#which-place) around the target was
free sets no distance. While it is set, a weapon or spell whose own distance, 0.75 times its reach
plus both radii, is not more than that distance counts as out of range. Equal is out. One case stays
in range: a weapon whose least reach plus both sizes is already at or past that distance. So the
fighter equips a bow or a ranged spell if it has one. The ranged movement takes over when the chosen
item's reach minus the bodies' sizes is over 1,024 units. A fighter with no ranged item keeps
advancing: it stands, tries again, and fails again about once a second. Every 3 s the game tests a
path to the target, and clears the mark when the path's end comes within the two bodies' radii of
the target.

Example: a bandit with a sword and a bow stands in a cell with no navmesh. Its advance fails after
one second. The sword reaches 141 units, the two radii add up to 40, and the inner radius is 0. So
the unreachable distance is 0.75 × 141 + 40 = 145.75. The sword's own distance is the same, so it is
out of range, and the bandit draws its bow. A wolf has no ranged item, so it stands and retries.

Every walking actor follows these rules; the advance tests no race. Only fliers have their own
branch.

### The inner radius

The inner radius of an advance is `fCombatAdvanceInnerRadiusMax` (256) times the defensive
multiplier minus the offensive multiplier of the combat style. It is 0 when that is 0 or less. In
the player's fight, the offensive value is lowered when many fight one target. The radius is also 0:

- against a staggered target;
- when the fighter was last hurt more than 10 s ago;
- when the fighter's own reach and the enemy's reach differ by more than the inner radius.
