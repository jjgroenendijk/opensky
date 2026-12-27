---
type: Game Behaviour
title: How particles are born and move
description: Where and how a NIF particle starts, how many start in each update, and how gravity,
  drag, scale, colour, and distance change it.
tags: [rendering, particles]
---

# How particles are born and move

The block layouts are on [NIF particle systems](../formats/nif-particles.md). How a particle is
drawn is on [particle playback](particles.md).

In the formulas, `r(a..b)` is a new uniform random number between a and b, and `dt` is the time
since the particle was last moved.

## One update

The emitter controller first makes the new particles. Then the modifiers run in the order of the
file, and a modifier that is off is skipped. The position modifier adds velocity × dt.

The step is the frame time, with no fixed steps. The particles born in one update are spaced evenly,
counted back from its end: with R = birth rate × emit scale they get the ages 0, 1/R, 2/R, and so on.
Each is moved for its own age in the same update. One whose age is above its life span is not made.

There is no warm-up. A reference that is enabled later starts with no particles, and fills up over
one life span. A system runs while its reference is loaded and is not faded out by distance or
hidden by rooms. The view direction does not matter.

## Birth rate

The on/off track of the emitter controller gives spans of time in which the emitter is on. In one
update, with s the start of the span, `now` the controller time or the end of the span when that is
earlier, and `last` the time of the update before:

- X = rate × emit scale now × (now − s) − rate × emit scale before × max(0, last − s)

The rate is read at the middle of the time step. X is at least 0. Its whole part is the number of
births, and its fraction is carried. A carry of 1 gives one more birth. With an even emit scale, X is
rate × emit scale × the time passed.

- When the emit scale falls, X is a little lower than that, and it is higher when the scale grows.
  Births that fall away for this are not made up later.
- An update that crosses the end of a loop counts twice: up to the end of the last span, and from the
  start of the first one. Births stop at an off key and start at the next on key, which is the new s.
  The carry stays.
- One emitter gives at most 15 births for each span that an update touches. The rest is lost.
- Births stop when the system is full, and are not saved.
- With more than 750 live particles in all systems, the births are multiplied by (750 / total)², with
  a carry of its own. The 750 is a player INI setting.
- An emitter without an emitter controller gives no births.

## Start place

The place is in the space of the emitter object, whose transform turns, scales, and moves it. That
object can be any node of the file; it does not have to stand above the particle system.

- Its current world transform counts, with every animated node above it. It is read once per update,
  after the animations of the frame, and all births of that update use it. Nothing is spread between
  its old and its new place.
- A volume emitter without an emitter object stands at the origin of the system's space. For a system
  in world space, that is the origin of the world.

| Emitter | Place |
| --- | --- |
| Sphere | distance d = r(0..1) × radius, with two angles a and b, each r(0..2π). The place is d × (sin a cos b, sin a sin b, cos a), so it is denser in the middle and near the poles |
| Cylinder | distance r(0..1) × radius, angle r(0..2π), and Z = r(−0.5..0.5) × height |
| Box | r(−0.5..0.5) × width on X, × height on Y, × depth on Z |
| Mesh | A point on a triangle of a shape, see below |

A mesh emitter picks one of its shapes evenly, and then one triangle of it evenly. The sizes of the
shapes and of the triangles do not count. With the corners c1, c2, and c3, the point is:

| Emit From | Point |
| --- | --- |
| 1, face centre | (c1 + c2 + c3) / 3 |
| 3, face surface | c2 + r(0..1) × √r(0..1) × (c3 − c2) |

The second one is a fault of the game: the points lie on one edge of the triangle, never inside it.
With the other values, the game sets no place and no direction. A shape emits while it is hidden, and
a skinned shape emits from its bind pose.

## Start values

| Value | Formula |
| --- | --- |
| Speed | speed + r(−0.5..0.5) × variation |
| Life span | life span + r(−0.5..0.5) × variation |
| Declination | declination + r(−1..1) × variation |
| Planar angle | planar angle + r(−1..1) × variation |
| Radius | (radius + r(−1..1) × variation) × the size scale of the distance |
| Rotation angle | angle + r(−1..1) × variation |
| Rotation speed | speed + r(−1..1) × variation |

So the variation of the speed and of the life span counts for half to each side, and every other
variation counts in full.

Velocity = speed × (sin declination × cos planar, sin declination × sin planar, cos declination).
Declination 0 is the +Z of the emitter object. That object turns the velocity but does not scale it.
Its scale does not change the speed or the radius.

A mesh emitter does not use the declination and the planar angle. Its direction is one of these:

| Velocity type | Direction |
| --- | --- |
| 0, normals | The mean of the three corner normals of the triangle, turned with the shape |
| 1, random | r(−1..1) on each axis, made length 1; the shape does not turn it |
| 2, direction | The emission axis, turned with the shape |

With normals, a speed below 0 counts as positive.

A new particle in a world space system can take a share of its inherit object's velocity. The
variation is a share of the multiplier: the factor is multiplier × (1 ± variation), with a low end
of at least 0.

## Gravity

With S = strength × 1.6:

- **Planar**: velocity += axis × S × dt. A decay above 0 multiplies the pull by exp(−decay ×
  distance), with the distance from the object measured along the axis, without its sign.
- **Spherical**: velocity += (direction to the gravity object) × S × dt. A decay multiplies it by
  exp(−decay × distance), with the full distance.
- **Turbulence** adds r(−1..1) × turbulence × turbulence scale × 500 × dt to each axis, with new
  random numbers for each axis, particle, and update. The decay does not change it.
- A spherical pull with both a decay and turbulence goes along the axis, not to the object.
- Without a gravity object the modifier does nothing.

The world rotation of the gravity object turns the axis. With World Aligned set, only its rotation
relative to its parent does.

The place and the rotation of a gravity, drag, or bomb object are read at every update, so an
animated object moves its force. The scale of the object never counts.

## Drag

Drag slows only the part of the velocity along its axis:

- velocity −= axis × (velocity · axis) × min(percentage × 30 × dt, 1)

The percentage is per 1/30 s. The axis turns with the drag object. The distance d to that object is
the full distance:

| Distance | Share of the percentage |
| --- | --- |
| d ≤ range | 1 |
| range < d < range falloff | 1 − (d − range) / (range falloff − range) |
| d ≥ range falloff | 0 |

So the range falloff is the distance where the drag ends, not a length after the range. Without a
drag object the modifier does nothing. Three drags with one percentage on X, Y, and Z work like one
drag on the whole velocity.

## Wind

`BSWindModifier`: velocity += strength × 100 × wind speed × (−sin θ, cos θ, 0) × dt.

The wind speed is 0 to 1 and θ is the angle of [the weather's wind](../sky/weather.md#wind). A
strength of 1 in full wind gives 100 units/s². There is no wind in an interior. The wind is used in
the system's own space, so it turns with a system that is not in world space.

## Bomb

`NiPSysBombModifier`: velocity += direction × delta V × fade × dt. A negative delta V pulls.

| Shape | Direction | d |
| --- | --- | --- |
| Spherical | Away from the object | The full distance |
| Cylindrical | Away from the axis line | The distance to the line |
| Planar | Along the axis, away from the plane on both sides | The distance to the plane |

The fade is 1 without a decay, 1 − d / decay for a linear one, and exp(−d / decay) for an exponential
one. With a linear or an exponential decay, a particle whose full distance to the object is above the
decay gets no push, for all three shapes. Without a bomb object, the push starts at the origin of the
system.

## Example: the large smoke

`meshes\effects\ambient\fxsmokelargeclose01.nif` stores a strength of 423 and three drags of 0.08.
The pull is 423 × 1.6 = 676.8 units/s², and the drag is 0.08 × 30 = 2.4 per second. The speed ends at
676.8 / 2.4 = 282 units/s, after about half a second. The wind node points along (0.773, 0.053, 0.633),
so the smoke goes up at 178 units/s and sideways at 218. In a life of 10.67 s it rises about 1,900
units. At a reference scale of 2 it rises about 3,800.

## Example: the dragon's fire

In `meshes\magic\magdragonfire01.nif` the large puffs start on the shape below the node `EmitGeo`.
The sequence `AutoPlay` moves that node along the flame, from Y 192 to Y 762, and makes it 2.715 times
as large within 0.033 seconds. The shape has 26 triangles, all within 5° of +Y. So after the first
moment the puffs start about 690 units in front of the mouth, over a wide ring, and go straight
ahead. The scale of 2.715 changes neither their speed nor their size. The system itself has a scale
of 0.91: its speed of 1,200 to 3,600 gives 1,092 to 3,276 units per second in the world.

## Scale of the reference

A particle in world space stays behind when its reference moves or turns. The scale of the
reference still counts: it multiplies the emitter's size, the speed, every push, and the particle
size. A scale of 2 gives the same column, twice as large. The rotation turns the emitter, gravity,
and drag objects. A system that is not in world space moves, turns, and scales with its node.

## Colour over the life

`BSPSysSimpleColorModifier` replaces the colour of the emitter. t is age / life span. The colour:

| Part of the life | RGB |
| --- | --- |
| t < colour 1 end | Colour 1 |
| to colour 2 start | Linear from colour 1 to colour 2 |
| to colour 2 end | Colour 2 |
| to colour 3 start | Linear from colour 2 to colour 3 |
| after that | Colour 3 |

With colour 1 end equal to colour 2 start, colour 1 is never used. With colour 2 end equal to colour
3 start, colour 3 is never used.

The alpha follows only the two fades, not these stops:

- t < fade in: from the alpha of colour 1 to that of colour 2, by t / fade in.
- Between the fades: the alpha of colour 2.
- t > fade out: from the alpha of colour 2 to that of colour 3, by (t − fade out) / (1 − fade out).
- A fade in or a fade out of 0 means that this fade is off.

Example: the large smoke has a fade in of 0.06, a fade out of 0.25, and alphas of 0.05, 0.95, and
0.05. It is most solid from 6% to 25% of its life, and halfway through its alpha is
0.95 − 0.9 × 0.25 / 0.75 = 0.65.

A particle has no other fade at its birth or its death.

## Rotation

Each update adds speed × dt to the angle. An angle above 31.415928 becomes 0. Otherwise whole turns
come off until it is 2π or less. A negative angle is not wrapped.

## Distance

`BSPSysLODModifier` compares its begin and end with this distance:

- camera distance × (field of view / 80) / the object fade setting / 7200

The field of view is in degrees. Items and actors use their own fade setting. Below begin, the emit
scale and the size scale are 1. From begin to end they go linearly to the end values, and stay there.
The size scale counts only at the birth of a particle. The scale of the reference does not count.

Example: the large smoke stores a begin of 0.0333 and an end of 0.2333. With an object fade of 15
and a field of view of 80, that is 3,600 and 25,200 units. Beyond the end it gives a fifth of the
births, each twice as wide.
