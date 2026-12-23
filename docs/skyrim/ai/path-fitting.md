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

The corridor is fitted in sections. A section ends at each ledge jump and at each crossing between
land and water.

## The circles

| Obstacle | Circle radius | Kind |
| --- | --- | --- |
| A corridor corner, where the side of the corridor turns towards the path | r + 5 | Corner |
| The avoid zone of a watched actor | r + zone radius + 5 | Hard |
| An actor zone of the fallback path from the goal to the actor | r + zone radius + 5 | Hard |
| Any other avoid zone, such as the one ahead of a stuck walker, or a flee zone | r + zone radius + 5 | Soft |
| A stuck spot on any navmesh of the corridor | r + spot radius + 5 | Soft |

A capsule zone counts as one circle, at its first centre. A hard circle that holds the goal, seen
from above, becomes soft.

- Hard: a line is refused when its nearest point is closer to the centre than the radius, in 3D.
  There is one exception: a line may leave the start through its exit point, and may reach the goal
  through its entry point.
- Soft: a line may cross the circle, but the crossing can cost extra. The extra cost is E minus the
  length of the line inside the circle, when that is above 0. E is the shorter way round the edge
  between the entry and the exit point, at least 1. For an end of the line inside the circle, the
  distance from that end to the edge is added. When one end of the line belongs to a hard circle
  whose centre lies in the soft circle, the way round is halved. When both ends do, it is 0.

A zone or a spot can be passed on either side, and the cheapest whole route wins. A corridor corner
is passed only on its own side, with a turn of at most 180°.

## The search over circles

- The cost is the 3D length of the lines, plus the length of the arcs, plus the extra costs. Length
  over preferred triangles counts 0.5 times. The estimate to the goal is 0.1 times the 3D distance.
- Each line is tested against all circles. An arc is tested only against the navmesh, not against
  other circles.
- From the start or from a corner, the next corners on each side are tried in order, until 4 have
  failed. All zone and spot circles are tried. From a zone or spot circle, all corners are tried.

The navmesh tests:

- A line is walked over the navmesh three times: in the middle, and 0.9 × (r + 5) ÷ 1.01 to the left
  and to the right.
- An arc is tested in steps of 15°, at most 24 steps, at its radius and at that radius ± (r + 5) ÷
  1.01. Each point must be within 180 units of the height of the circle's centre.
- The height between two linked points may be at most the larger of 1.2 × the flat distance and 25.
  For a link to the goal, 180 takes the place of 25.

A start or goal in a tight place gets extra points:

- Inside a zone circle, one point on the edge of the circle, in the direction from the centre to the
  start. When the start is within 0.1 of the centre, the direction is from the centre to the goal.
  For a goal inside a zone, start and goal change places. A stuck spot gives no such point.
- Within r + 5 of an open navmesh edge, three points at 1/3, 2/3, and 1 × (r + 5), along the middle
  of the widest free angle. Two more circles of radius r + 5 stand to the left and right of the
  nearest point of the edge. They are offset by 1.01 × (r + 5) and moved 1% towards the start or
  goal.

## The points of the path

An arc over 20° on a circle with a radius over 50, or any arc over 120°, gets a point at its start
and at its end. Between them it gets equal steps of angle ÷ (whole part of (angle ÷ 60°) + 1). Any
other arc gets one point, in its middle, on the circle. Straight parts get extra points by the 0.25
× height rule of [the straight-line check](navigation-off-mesh.md#the-straight-line-check).

Example: an arc of 130° has a whole part of 2, so its steps are 130 ÷ 3 = 43.3°. It gets 4 points.

## When the walker does not fit

The fitting fails when no route reaches the end of a section. The sections before it stay. The game
then lists the bad edges among the triangle edges that the corridor crosses. An edge is bad when one
of these is true:

- its 3D length is below 2r + 10;
- both its ends are closer than zone radius + 2r + 10, in 3D, to the same hard zone. Stuck spots do
  not count.

The list belongs to one request and starts empty. The next pass of the triangle search multiplies
the cost of crossing a listed edge by 100, so it looks for a wider way. A request makes 3 passes by
default. A request for 0 counts as 1, and the most is 5.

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
