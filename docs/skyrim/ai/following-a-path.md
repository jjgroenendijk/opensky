---
type: Game Behaviour
title: Following a path
description: The curve through the points of a navmesh path, how a walker steers along it, and how it slows down in bends.
tags: [engine, navigation, ai, movement]
---

# Following a path

A walker does not go straight from point to point of [its path](path-fitting.md#the-points-of-the-path).
The game joins the points with a curve and steers along it. A [static-pathing
patrol](static-pathing-patrols.md) has another curve, but the same steering.

## The curve

Between the points A and B the curve is a cubic with the tangents Ta and Tb. t runs from 0 to 1:

```text
P(t) = (2t³ - 3t² + 1) A + (t³ - 2t² + t) Ta + (3t² - 2t³) B + (t³ - t²) Tb
```

This gives x and y. The height lies on the straight slope from A to B, by the flat progress along
A to B. Each point has one tangent for both sides, so the curve has no kink.

### The directions

| Point | Direction |
| --- | --- |
| On an arc | The direction of travel along the circle |
| An extra point for the height rule | The direction of its straight part |
| Any other point | From the point before to the point after |
| The first or the last point | From or to its one neighbour |
| The start, with a start heading and more than 64 units to the next point | That heading |
| The goal, when it asks for a facing and is more than 64 units from the point before | That facing |

A point whose two neighbours are less than 0.1 apart has no tangent.

A request has a start heading when the actor already follows a walk, when it flees, when it backs
away from a fight as a spectator, and in combat. The heading is dropped when one of these is true:

- the goal lies inside the actor's turning circle, whose radius is speed ÷ turn speed;
- the heading points more than about 134° away from the second point;
- the way back from about 256 units ahead to the second point is not clear for the actor's width.

### The lengths

The stretches are done one at a time, the shortest first. D is the vector from A to B. a and b are
the unit directions, and Ma and Mb the lengths of the tangents.

1. Neither length is set: each is 3 × (D · its direction), kept between 0 and |D|.
2. Only Ma is set: Mb is the smaller of Ma and 3 × (|D|² - D · a × Ma ÷ 3) ÷ (D · b). When D · b is
   0.01 or less, or the top of the fraction is not above 0, the limit is the larger of 0 and
   3 × D · b. With only Mb set, the rule is mirrored.
3. Both are set: they stay.
4. When the two handles pass each other along D in case 2 or 3, rule 1 is used for both.

So a tangent is about as long as the shortest stretch beside it.

The handles are A + a × Ma ÷ 3 and B - b × Mb ÷ 3. The game walks three lines over the navmesh: from
A to its handle, from B to its handle, and from handle to handle. In case 2 the end that was set
before is not tested, and the last line starts at that point itself. An edge with no neighbour and
a ledge stop a line.

- A blocked line to a handle shortens that tangent to 3 × the flat distance to the block.
- When the line between the handles is blocked, the lengths under test are halved. After three tries,
  at 1, 1/2, and 1/4 of the length, they are 0.

A stretch between two tangents of length 0 is straight. The lines have no width, so the curve can
pass closer to a wall than the fitted line. Nothing tests the curve against avoid circles.

When a point has no loaded triangle, the whole leg stays straight. Each leg between two load doors
has a curve of its own.

### Example

The points are (0,0), (158.6,81), (241.4,81), and (400,0). The middle two are the ends of an arc of
radius 91 round (200,0). The first two directions are (0.891,0.455), the last two (0.891,-0.455).
The middle stretch is the shortest, 82.8 long: 3 × 82.8 × 0.891 = 221 is capped at 82.8. The others
get the same length, so the long stretches are straight.

| t on the middle stretch | Place | Direction | Bend radius |
| --- | --- | --- | --- |
| 0 | (158.6,81.0) | (0.891,0.455) | 74.7 |
| 0.25 | (178.5,88.1) | (0.976,0.219) | 93.1 |
| 0.5 | (200.0,90.4) | (1,0) | 101.3 |

A straight line would pass 81 units from the centre. The curve passes 90.4 units from it.

## Steering along the curve

The walker keeps a place on the curve, which never moves back. Each update it searches the nearest
point from there on, over chords of a tenth of a stretch. It goes on to the next stretch only while
the best distance is 10 units or more, and a tie goes to the later stretch. The distance is flat
while the curve is within 180 units above or below. It is 3D for a swimmer, a flyer, and the first
search on a new path.

R is the walker's path radius.

1. d is the flat distance from the walker to the nearest point.
2. The target is the point ahead on the curve that lies d from the nearest point in a straight line.
   With d of 1 or less it is the nearest point.
3. e is the flat distance from the walker to the target, and w = e ÷ 2R, between 0 and 1.
4. The wanted direction is w × the unit vector to the target plus (1 - w) × the direction of the
   curve at the target. With e of 0.1 or less only the direction of the curve counts.

When the curve has no direction there, or it points away from the target, the chord to a point 10
units further on takes its place. Near the end it is the last 10 units of the curve.

Example: R is 52.7, and the walker is 50 units beside a straight part. The target is 50 units ahead,
so e is 70.7 and w is 0.67. The walker heads about 31° back to the curve.

The points between are not tested one by one. The leg ends when the place on the curve reaches its
last point, or when the walker is slower than 5 units a second, within 1 unit, and in the last tenth
of the last stretch. A ledge point ends the walk for the jump.

[Velocity-obstacle steering](velocity-obstacles.md) starts from this wanted direction. When it has to
turn aside, it takes its other directions from the curve at the nearest point.

## Slowing in bends

The game looks ahead along the curve as far as the walker needs to brake, v² ÷ (2 × deceleration),
in steps of a tenth of a stretch. r is the bend radius of the curve, seen from above. ω is half the
turn speed while moving of the movement type, times 1 for a walk and 2 for a run.

- At the bend the speed is at most r × ω.
- s units before it, the speed is at most √((r × ω)² + 2 × deceleration × s).
- When braking takes less time than reaching ω, it is at most r × ω + deceleration × the time to
  reach ω.

The limit is never below 0.75 × the walk speed. It holds on a static path too, and also while the
walker steers round others.

Example: a person turns 3.14 rad/s, walks 80.1, and runs 370 units a second. At a bend radius of
74.7 the limit for a run is 74.7 × 3.14 = 235, and with a deceleration of 370 the braking starts 111
units before. For a walk it is 117, so nothing changes.
