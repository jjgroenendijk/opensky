---
type: Game Behaviour
title: Combat path search
description: How the game searches a path for a fighter, what a step costs, which ground is closed, and
  which avoid zones each combat movement brings.
tags: [engine, navigation, navmesh, pathfinding, combat]
---

# Combat path search

A fighter has its own search over the navmesh triangles. It does not use the costs of [the normal
search](navigation.md#search). The steps before the search, such as the straight-line check, are on
[combat paths](navigation-off-mesh.md#combat-paths).

## The cost of a step

A step goes from the path point of one triangle to the path point of the next. It costs its length in
3D, height included. Only [avoid zones](#avoid-zones) change that.

The tests run in this order. The first one that fails drops the step:

1. The edge leads to another triangle, and not back to the one the search came from.
2. [The search limit](#limits).
3. The list of bad edges.
4. The ledge rule.
5. The "no large creatures" flag, then water, then obstacles and doors.
6. [The combat area](#limits).
7. The length and the zones.

| Rule of the normal search | In the combat search |
| --- | --- |
| Edge width | Does not apply |
| Preferred triangles, also for giants and mammoths | Does not apply |
| Water costs | Does not apply. Water costs the same as land |
| Water for an actor that cannot swim | Closed. It does not help that the actor can fly |
| Land for an actor that cannot walk | Closed |
| "No large creatures", for a path radius above 80 | Closed |
| Bad edge | Closed |
| Ledge down | A plain step, with the drop in its length |
| Ledge up | Closed |
| Obstacles and doors | A refusal of the lock and owner check closes the step, and so does a request without a check. A pass costs nothing extra, also for a door with Minimal Use |
| Edge to another navmesh | A plain step, when that navmesh is loaded |
| Load door | Never crossed |
| Start or goal beside the navmesh | The distance to the navmesh costs nothing |

A movement that asks again while its old path still runs [keeps the old way more
easily](#planning-again).

A flank multiplies the cost of its steps: by 5 or more for a way that is not the middle one, and by
10 x (n + 1) / 2 on ground squares of 32 units with a mark n above 0. What writes the marks is not
known.

## The path point

The path point lies on the edge through which the triangle is entered. It is the point of the edge
nearest to the path point before it, in 3D. Then it moves 2% of the way to the centre of the triangle,
which is the mean of its three vertices.

- The start triangle has the exact start position.
- The goal triangle has a normal path point during the search. Afterwards the exact goal takes its
  place. That last piece has no price, and no zone tests it.
- When a cheaper way into a triangle is found, its cost, edge, and path point are replaced. The
  triangle is searched again, also when it was already done. Its estimate stays the first one.

Example: a fighter stands at (0,0). The next triangle is entered through the edge from (50,20) to
(50,80), and its centre is (80,50). The nearest point of the edge is (50,20). Moved 2%, the path point
is (50.6, 20.6), so the step costs 54.6.

## The order of the search

- The estimate of the way left is the 3D distance from the path point to the goal. A flee uses the
  distance still missing, also a flee to cover, for its 1,024 units. A distant flank uses 0. A
  [search](../combat/search.md) for an unseen part uses the distance to the most urgent point, or 0
  without one. The wander of a search uses the distance to its random point.
- The triangle with the smallest cost + estimate goes first. Of two equal sums the newer one goes
  first. The edges of a triangle are tried in the order 1, 2, 3.
- The search ends when the goal's triangle is taken out as the cheapest one.
- Most combat requests refuse a partial path. Surround, plain flee, and the wandering of a search
  allow one.

With several goals, such as the weapons of [a pick-up](../combat/weapon-pickup.md), the search starts
at all goals and ends at the fighter. Each goal starts with its own extra cost, so the smallest extra
cost + path cost wins. The test of water, land, and doors then looks at the triangle that the fighter
leaves.

## Planning again

A running movement that asks for a new path puts the rest of its old path into the search first. Each
of these steps costs 0.67 times its normal cost, [zones](#avoid-zones) included. So the fighter tends
to keep its way. A new movement starts without this.

- The old way starts at its point nearest to the fighter. The game looks from the start of the old
  path and stops at the first piece less than 10 units away. That point costs 0.
- An old path that was joined from sections, with points it must pass, starts at the last of the
  points still ahead. A flank does not do this.
- It ends at the old goal, also when the goal has moved. The estimates go to the new goal. Each old
  triangle stays open, so the search can leave the old way anywhere.
- The path point of an old triangle is where the old line crosses the edge, moved 2% to the centre.
- The old steps skip the tests for ledges, water, large creatures, obstacles and doors, bad edges, the
  search limit, and the combat area. A step that leaves the old way is tested as usual.
- A closed zone does not refuse an old step. It gives it an extremely large cost, so any other way
  wins.
- When an old point ahead is off the navmesh, or is a jump, the search runs as for a new path. When
  the walk along the old line fails on the way, the part before stays. It has at most 1,000
  triangles.

## Limits

Some requests close every triangle whose centre is too far from the fighter's start. The distance
is a straight line in 3D, and not the length of the path.

| Movement | Limit |
| --- | --- |
| Walk to a weapon | [Greatest search distance](../combat/weapon-pickup.md#how-far-it-looks) + 384 |
| Search for a place to attack from | 1,024 |
| Search for cover to fight from | 1,536 to 3,072, by the style ([ranged movement](../combat/ranged-movement.md)) |
| Flee to cover | 3,072 |
| Look at a door while searching | 512 |
| Advance, chase, flank, distant flank, fall back, back off, circle, strafe, plain flee | None |

A fighter that stands inside [its combat area](../combat/combat-area.md) at the start has a second
limit. Path points further from the centre of the area than its radius + the fighter's radius are
closed, and a goal outside fails.

## Avoid zones

This search takes every zone as a sphere round its first point. The line of each step is tested
against it.

- A step that does not touch the zone costs its length.
- For any other step, f is the part of its length inside the zone, m the mean distance of that part
  from the centre, and R the radius. The step costs its length x ((1 − f) + f x 2π x m / R x the cost
  of the zone).
- A step that touches several zones is multiplied by the factor of each.
- A closed zone counts with cost 1 for a step that may leave it. No other step may touch it.

So with cost 1 a unit costs almost nothing at the centre, 3.14 at half the radius, and 6.28 at the
edge.

Example: R is 280, and a step of 50 units lies inside, with a mean distance m of 140. It costs
50 x 3.14 = 157. With a factor of 2 from a second zone, it costs 314.

The mean distance is an estimate from a few 3D distances. S and E are the ends of the part inside the
zone, and C is the distance of the point of the line nearest to the centre:

- When that point lies between S and E, t is its place along the part, from 0 at S to 1 at E. Then
  m = (S + C) / 2 x t + (C + E) / 2 x (1 − t), with the distances of S and E.
- When it lies at an end or outside, m = (S + 2 x the distance of the middle + E) / 4.
- For a part of no length, m is the distance of S.

Example: R is 100, and a step goes from edge to edge through the centre. C is 0 and t is 0.5, so m is
50.

### Closed ground

- No step goes into a closed zone or through it, except one of [the old path](#planning-again).
- A step that starts inside is allowed when its end point is already past the point of the line
  nearest to the centre. With several goals, the step must lead away from the centre from its start.
- The straight-line check fails on a zone, unless the fighter stands in it. Then the zone does not
  count for the check. So a fighter inside can walk straight to its goal, even past the target.
- A goal inside the zone, with the fighter outside, normally gives no path. It works only when the
  goal's triangle is entered from outside, or when the search comes within the arrival distance.

### Zones of each movement

| Movement | Centre | Radius | Cost | Kind |
| --- | --- | --- | --- | --- |
| Walk to a weapon | Target | 256 + target's radius | Closed | Soft |
| Advance, chase, flank | Target | Goal distance − the fighter's path radius − 16 | 1 | Soft |
| Flank, second zone | Target | Target's radius + 11 | 24 | Hard |
| Distant flank | Target | The flank distance | 10 | Soft |
| Search for a place to attack from | Target | 384 + target's radius | Closed | Soft |
| Search for cover to fight from | Target | 256 + target's radius | Closed | Soft |
| Flee in a fight: to an ally, a door, cover, or a far place | Each foe within 3,072 units | 256 + that foe's radius | Closed | Soft |
| Flee in a fight, the last try | The same | The same | 1 | Soft |

The kind is for [the path fitting](path-fitting.md#the-circles). A flank skips the fitting and walks
the raw path points.

A flight [outside a fight](../combat/fleeing.md#the-run-without-a-door) has a search of its own.

The walk to arrows, a circle, a fall back, a back off, a strafe, and a step to the side bring no zone.

The zone of an advance, a chase, and a flank needs three things: the goal is less than 2,048 units
away, a free place at the target was found, and the fighter is further from the target than the goal
distance. The goal distance is the reach for a chase and a flank, and the reach + [the inner
radius](navigation-off-mesh.md#the-inner-radius) for an advance.

### Other actors

The first path of a combat walk has no zones for other actors, so it can lead through someone who
stands there. When [the actor check](navigation.md) asks for a new path, each actor that it watches
gets the normal zone: its radius + 11, cost 24, hard. The target can get one too.
