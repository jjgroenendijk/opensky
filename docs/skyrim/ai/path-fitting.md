---
type: Game Behaviour
title: Fitting a path through its triangles
description: How the game turns a route of navmesh triangles into a walkable line round corners, avoid zones, and stuck spots, and what happens when the walker does not fit.
tags: [engine, navigation, navmesh, pathfinding, avoidance]
---

# Fitting a path through its triangles

The [search](navigation.md#search) gives a row of triangles, the corridor. The game then fits a line
through the corridor that is wide enough for the walker. This page describes that second step. It is
itself a search: its nodes are circles, and straight lines and arcs join them. In this page r is the
walker's path radius ([the straight-line check](navigation-off-mesh.md#the-straight-line-check)).

## Sections

The corridor is fitted in sections. It is split at each ledge down, and at each edge where only one
of the two triangles is water. A section ends inside the triangle it leaves, and the next one starts
inside the triangle after the edge. Both points are in the path. At a ledge the first one carries
the jump. Each point is found on its own side of the edge:

1. The first candidate is where the line between the centres of the two triangles crosses the edge,
   or the middle of the edge when that line misses it.
2. The next candidates lie 1, 2, 3 ... times r along the edge from the first, to each side in turn,
   up to the ends of the edge. The side of the edge's first vertex comes first.
3. A candidate is good when five walks over the navmesh pass: r inward, again r inward, r to each
   side along the edge, and from each side place 1.5 × r inward.
4. The point is r inward from the first good candidate.

When one side has no good candidate, there is no split at that edge, and at a ledge no jump.

Example: r is 22, the edge runs from (0,0) to (200,0), and the first candidate is x = 120. The next
ones are 98, 142, 76, and 164. When 120 is good, the points are (120,22) and (120,-22).

## The corners of the corridor

All vertices of the crossed edges are candidates, on an open border or not. They form a left and a
right list, in walking order. The first crossed edge gives one vertex to each list. Each later edge
shares a vertex with the one before, and its new vertex goes to the other side.

A vertex V is a corner when its side turns outward there: the left side to the left, the right side
to the right. P and N are the vertices before and after V in its list. a is the flat unit vector
from V to P, b the one from V to N. For the left list c = aₓ·b_y - a_y·bₓ, for the right list the
negative.

| Case | V is a corner when |
| --- | --- |
| V is alone in its list | Always |
| a·b is above 0, so the side turns back by more than 90° | c is below 0.02 |
| Else | c is below -0.02, a turn of about 1.15° |

For the first vertex, P is the point where a line from V touches the circle of radius r + 5 round
the start, on the same side. When the start is nearer than r + 5, P is the start. The last vertex
uses the goal in the same way.

Example, left list: P (0,0), V (100,0), N (200,50). a is (-1,0) and b is (0.894,0.447), so c is
-0.447 and V is a corner. With N at (200,-50), c is 0.447, and V is not.

## The circles

| Obstacle | Circle radius | Kind |
| --- | --- | --- |
| A corridor corner | r + 5 | Corner |
| The avoid zone of a watched actor | r + zone radius + 5 | Hard |
| The zones along [a mount that the walker wants to get on](../world/npc-riding.md#when-a-step-wants-a-path) | r + zone radius + 5 | Hard |
| An actor zone of the fallback path from the goal to the actor | r + zone radius + 5 | Hard |
| Any other avoid zone, such as the one ahead of a stuck walker, or a flee zone | r + zone radius + 5 | Soft |
| A stuck spot | r + spot radius + 5 | Soft |

The centre keeps its own height. A capsule zone counts as one circle, at its first centre. A hard
circle that holds the goal, seen from above, becomes soft. All zones of the request count, in its
order, wherever they are. Then come all stuck spots of each navmesh of the section.

A line meets a circle when the nearest point of the line to the centre, in 3D, is closer than the
radius. So a line far below a zone does not meet it. A line with a flat length² below 0.1 meets
none.

- Hard: a line that meets the circle is refused.
- Soft: a line may cross the circle at an extra cost.
- Corner: it never blocks a line.

### The extra cost of a crossing

For each circle that a line meets:

1. Find where the line enters and leaves the circle, seen from above. For an end of the line inside
   the circle, take the edge point in the direction from the centre to that end, at the centre's
   height. Within 0.1 of the centre the direction is +X.
2. Measure both ways round the circle between these points. When both are above 10 units, E is the
   longer one, else the shorter one. A line from the start to a hard circle always takes the shorter
   one. E is at least 1.
3. When one end of the line belongs to a hard circle whose centre lies in this circle, halve E. When
   both ends do, E is 0.
4. Add the 3D distance from each end inside the circle to its edge point, except for an end that
   belongs to such a hard circle.
5. Subtract the length of the line between the two points. When the result is above 0, it is the
   extra cost.

Example: a soft circle of radius 91. A line through its centre is 182 long inside and has 285.9
units on both sides, so it costs 103.9 extra. A line 60 units beside the centre is 136.8 long
inside. The ways round are 154.9 and 416.9, so it costs 280.1 extra. In practice a path crosses a
soft circle only when there is no way round.

## The search over circles

- A node is a circle with a direction, clockwise or anticlockwise. A left corner is only passed
  anticlockwise, and a right corner clockwise. Zones and spots have both. The start, the goal, and
  the extra points below are circles of radius 0.
- The cost is the 3D length of the lines, plus the length of the arcs, plus the extra costs. A line
  over preferred triangles counts 0.5 times. The estimate is 0.1 times the 3D distance from the
  circle's centre to the goal.
- Only a cheaper arrival replaces an older one at the same node, and the node is then searched
  again. Of two equal totals the newer one goes first. There is no limit on nodes.
- Two circles are joined by tangent lines only: an outer one, which keeps the direction, and an
  inner one, which changes it. The outer one needs centres at least the difference of the radii
  apart, the inner one at least their sum. So a path goes from one of two overlapping circles to the
  other along their outer line, never where their edges cross.
- There is no link back to the same circle or to the one before it. There is none either when the
  heights of the centres differ by more than the larger of 1.2 × their flat distance and 25. For the
  goal 180 takes the place of 25.
- The turn at a corner is at most 180°, at any other circle below 360°.
- An arc is not tested against other circles, and a line not against the two it joins.

From each node the goal is tried first, then corners, in this order:

| From | Corners |
| --- | --- |
| The start | The right list, then the left list |
| A corner | The later ones of its own list, then those of the other list that come after it |
| Any other circle | The whole right list, then the whole left list |

From the start and from a corner, a list ends after 4 failures. A failure is a corner that a tangent
line leads to, but every such line was refused. A success does not end the list. After the corners
all other circles and extra points are tried, with no limit.

### The navmesh tests

A line or an arc walks from triangle to triangle over the whole navmesh, so it may leave the
corridor. It stops at an edge with no neighbour or one that is not loaded, at a ledge up, at a "no
large creatures" triangle when r is 80 or more, at a triangle whose water the walker may not enter
or leave, and at the 1000th triangle. Doors and ledges down do not stop it.

- A line is walked three times: in the middle, and 0.9 × w to the left and to the right, where w is
  (r + 5) ÷ 1.01. At the start and at the goal, a side line is 0.45 × the smaller of w and the
  line's length shorter.
- An arc is walked in steps of 15° at its radius and at that radius ± w. An inner radius below 1 is
  not tested, except the walk to its place.
- A point takes the height of the triangle that the walk ends in. The end of an arc and the end of a
  line must be less than 180 units above or below the centre of their circle.

A section that starts in water has no height tests. Its points are lifted to the plane through its
start and its end.

### A start or goal in a tight place

The direct ways stay possible. These extra points are added:

- Inside a zone circle, seen from above, one point on its edge: the centre plus (radius ÷ flat
  distance) × the vector from the centre to the start. Within 0.1 of the centre, the vector to the
  goal is used. For a goal inside a zone, start and goal change places. The line between the start
  and its point ignores all hard circles, and still pays the extra cost. A stuck spot gives no such
  point.
- Within r + 5 of an open edge of its own navmesh, three points at 1/3, 2/3, and 1 × (r + 5), along
  the middle of the widest free angle. Two more circles of radius r + 5 stand to the left and right
  of the nearest point of the edge. They are offset by 1.01 × (r + 5) and moved 1% towards the start
  or goal. The edge may be at most 64 below the point and 180 above it.

Example: a hard circle of radius 91 at (200,0), the start at (150,0), and the goal at (400,0). The
point on the edge is (109,0). The path costs 41 to get there, 1 extra, 185.9 along the edge, and
178.1 to the goal.

## The points of the path

An arc over 20° on a circle with a radius over 50, or any arc over 120°, gets a point at its start
and at its end. Between them it gets equal steps of angle ÷ (whole part of (angle ÷ 60°) + 1). Any
other arc gets one point, in its middle, on the circle. Straight parts get extra points by the 0.25
× height rule of [the straight-line check](navigation-off-mesh.md#the-straight-line-check).

Example: an arc of 130° has a whole part of 2, so its steps are 130 ÷ 3 = 43.3°. It gets 4 points.

Example: r is 22, the start is (0,0), the goal is (400,0), and a hard zone of radius 64 lies at
(200,0). Its circle has a radius of 91. The tangent lines are 178.1 long and the arc is 54.1°, so
the path is (0,0), (158.6,81), (241.4,81), (400,0) and costs 442.2.

The points are not moved afterwards. The actor walks [a smooth curve through
them](following-a-path.md).

## When the walker does not fit

The fitting fails when no route reaches the end of a section. The sections before it stay, and so
does the route to the circle nearest to the end, when it has at least 2 points. The game then lists
the bad edges among the triangle edges that the corridor crosses. An edge is bad when one of these
is true:

- its 3D length is below 2r + 10;
- both its ends are closer than zone radius + 2r + 10, in 3D, to the same hard zone. Stuck spots do
  not count.

The list belongs to one request and starts empty. The next pass of the triangle search multiplies
the cost of crossing a listed edge by 100, so it looks for a wider way. A request makes 3 passes by
default. A request for 0 counts as 1, and the most is 5. A [combat
path](navigation-off-mesh.md#combat-paths) stops as soon as a pass finds no new bad edge.

```mermaid
flowchart TD
    A[Fit the corridor] --> B{Every section reached?}
    B -- yes --> P[Path complete]
    B -- no --> C[List the bad edges]
    C --> D{"A pass left, and new bad edges found or this was pass 1?"}
    D -- yes --> E[Search the triangles again, bad edges x 100] --> A
    D -- no --> F{At least 2 points so far?}
    F -- no --> X[Path fails]
    F -- yes --> G{End within the goal radius?}
    G -- yes --> P
    G -- no --> H{Partial path allowed?}
    H -- yes --> Q[Partial path]
    H -- no --> X
```

Example: a walker of radius 40 meets a gap 85 units wide. 85 is below 2 × 40 + 10 = 90, so the edge
across the gap becomes bad, and the next pass takes a wider way if there is one.

A request can also carry a largest radius round a point. The default is no limit, and no game
behaviour that sets it is known.

## Stuck spots

When a walk [fails because the walker is stuck](failed-paths.md#the-stuck-check), the walker's place
joins a list of stuck spots that all actors share. A spot has a radius of
`fDefaultStaticAvoidNodeRadius` (32).

- A spot belongs to the navmesh at its place. With no navmesh there, no spot is added.
- A new spot less than 25 units, in 3D, from an old one joins it. The radius becomes the larger of
  the old radius and the distance plus the new radius.
- Spots have no timer. A spot goes when its cell leaves the active grid, or when the player leaves
  the interior. A cell that stays in the buffer has already lost its spots. Spots are not saved.
- A spot does not change the cost of a triangle. It only bends the fitted line, as a soft circle.
- A fighter within the radius of a spot, in 3D, does not ask for its [combat
  path](navigation-off-mesh.md#combat-paths) again.

Example: a spot of radius 32 gets a new spot 20 units away. Its radius becomes the larger of 32 and
20 + 32, so 52.
