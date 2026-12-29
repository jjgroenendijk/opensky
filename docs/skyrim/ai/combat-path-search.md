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

When a path is planned again while the old one still runs, the search first puts in the rest of the
old path. Its steps cost 0.67 times their length, so the fighter tends to keep its way.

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
  distance still missing. A distant flank uses 0.
- The triangle with the smallest cost + estimate goes first. Of two equal sums the newer one goes
  first. The edges of a triangle are tried in the order 1, 2, 3.
- The search ends when the goal's triangle is taken out as the cheapest one.
- Most combat requests refuse a partial path. Surround, plain flee, and the wandering of a search
  allow one.

With several goals, such as the weapons of [a pick-up](../combat/weapon-pickup.md), the search starts
at all goals and ends at the fighter. Each goal starts with its own extra cost, so the smallest extra
cost + path cost wins. The test of water, land, and doors then looks at the triangle that the fighter
leaves.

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

A zone is a sphere, or a capsule round a line. The line of each step is tested against it.

- A step that does not touch the zone costs its length.
- For any other step, f is the part of its length inside the zone, m the mean distance of that part
  from the centre, and R the radius. The step costs its length x ((1 − f) + f x 2π x m / R x the cost
  of the zone).
- A closed zone counts with cost 1 for a step that may leave it. No other step may touch it.

So with cost 1 a unit costs almost nothing at the centre, 3.14 at half the radius, and 6.28 at the
edge.

Example: R is 280, and a step of 50 units lies inside, 140 from the centre. It costs 50 x 3.14 = 157.

### Closed ground

- No step goes into a closed zone or through it.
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
| Flee | Each foe within 3,072 units | 256 + that foe's radius | Closed | Soft |
| Flee, the last try | The same | The same | 1 | Soft |

The kind is for [the path fitting](path-fitting.md#the-circles). A flank skips the fitting and walks
the raw path points.

The walk to arrows, a circle, a fall back, a back off, a strafe, and a step to the side bring no zone.

The zone of an advance, a chase, and a flank needs three things: the goal is less than 2,048 units
away, a free place at the target was found, and the fighter is further from the target than the goal
distance. The goal distance is the reach for a chase and a flank, and the reach + [the inner
radius](navigation-off-mesh.md#the-inner-radius) for an advance.

### Other actors

The first path of a combat walk has no zones for other actors, so it can lead through someone who
stands there. When [the actor check](navigation.md) asks for a new path, each actor that it watches
gets the normal zone: its radius + 11, cost 24, hard. The target can get one too.
