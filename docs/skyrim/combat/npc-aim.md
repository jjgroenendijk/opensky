---
type: Game Behaviour
title: How an NPC aims a shot
description: Where an NPC aims an arrow, a bolt, a spell, or a shout - the lead in a fight and outside one, the release delay, where the target and the shooter will be, the noise, the tests before the release, and the line of fire.
tags: [engine, combat, combat-ai, npc, archery, magic, physics]
---

# How an NPC aims a shot

An NPC aims an arrow, a bolt, a spell, and a shout in the same way. It starts at a body point of the
target and adds a lead, because the target moves while the shot flies. When an archer shoots at all
is on the [archery](archery.md#range-and-timing) page, and when a mage casts on
[NPC casting](npc-casting.md).

## The aim

1. **Body point.** Which point of the target the NPC aims at is on
   [body points](../ai/body-points.md#the-aim-point-of-an-npc).
2. **Lead.** In a fight, this is the [lead in a fight](#the-lead-in-a-fight). A shot of a package
   or a script outside a fight has the [plain lead](#the-plain-lead).
3. **Noise.** Each axis of the aim point moves by a random amount up to ± variance × 16 units. The
   variance is 0.9 for a weapon, 0.5 for a fire-and-forget spell, and 0 for a concentration spell.
   These are program defaults with no record in the masters. The point also moves toward a second
   body point, by a random share (0 to 1) of the variance times the gap between the two points. From
   the middle, the second point is the upper or the lower one, at even odds. From the other two it is
   the middle. This step is left out for a large blast, and when the last check of the target had no
   clear line. A shot outside a fight has no noise.
4. **Arc.** The launch solves the low ballistic arc for the projectile's speed and gravity, so no
   archery tilt-up is added. A point out of range is shot at 45 degrees. A lobber counts with the
   full world gravity, whatever its `PROJ` gravity says.
5. **Spread.** A weapon shot leaves the aim line by up to `fBowNPCSpreadAngle` × clamp((100 −
   Archery) / 100, 0, 1) degrees. The setting defaults to 5 in the program, and `Skyrim.esm` sets 4.
   The angle is uniform from 0 to that maximum, not uniform over the cone's area, so shots cluster
   near the centre. The direction around the line is uniform. The sine part goes to pitch and the
   cosine part to heading. Example: an NPC with Archery 40 shoots within 4 × 0.6 = 2.4 degrees of its
   aim. At Archery 100 there is no spread.

The aim point replaces the launch direction only when the `PROJ` lacks the No Combat Aim Correction
flag (`0x400`). With the flag, the shot keeps the direction the shooter's own aim gave it. Both
weapon shots and spells check the flag.

**A large blast.** The explosion radius for the aim is the larger of the `PROJ` explosion's radius
and the spell's area times 22. Above `fCombatAimProjectileGroundMinRadius` (128), and while the line
of fire is not blocked, a fighter aims at the lower body point.

**How often.** A fighter works its aim out every `fCombatAimProjectileUpdateTime` (0.25 s). What
happens to the aim at the release depends on the shot:

| Shot | From the release on |
| --- | --- |
| Arrow, bolt, fire-and-forget spell of a hand or a staff | The aim stays as the last test found it |
| Concentration spell | The aim goes on, without noise |
| Shout | The aim goes on with each update of the AI until the spell leaves. The noise counts only in the tests before the start `[likely]` |

## The lead in a fight

The fighter guesses a time, moves the target ahead by that time, and guesses again for the new
point:

```math
t_{n+1} = d + f(p_n) \qquad p_{n+1} = \mathrm{target}(t_{n+1})
```

Here $`d`$ is the [release delay](#the-time-until-the-shot-leaves), $`f(p)`$ the flight time to point
$`p`$, and $`\mathrm{target}(t)`$ the [place of the target](#the-target-during-the-flight) after
$`t`$ seconds. The first point $`p_0`$ is the body point now.

- The time before the first round is 0. A new time that differs by less than 0.05 s from the one
  before is not used, and the rounds stop. So there is no lead at all when the delay and the first
  flight time together are below 0.05 s.
- There are at most 10 rounds. The point of the tenth one is used.
- No distance is too short or too long for a lead.
- Without gravity, the flight time is the distance ÷ the speed. With gravity it is the horizontal
  distance ÷ (speed × the cosine of the launch angle).
- A beam or a flame has infinite speed for the aim, so it gets no lead.

Example for a shot of 3600 units a second. Nearer than this distance, the target is not led:

| Delay | Distance |
| --- | --- |
| 0 | 180 units |
| 0.033 s, a bow of a standing archer | About 60 units |
| 0.067 s or more: a bow of a sneaking archer, a crossbow, a spell | Always led |

## The time until the shot leaves

The shot leaves later than the release action starts. The fighter reads this delay from the
animation: the time of the release event in the clip that the action would start, ÷ the play speed.
With several such clips the smallest time counts, and without the event the delay is 0.

| Human clip at speed 1 | Event | Delay |
| --- | --- | --- |
| Bow, standing | `arrowRelease` | 0.033 s |
| Bow, sneaking | `arrowRelease` | 0.067 s |
| Crossbow | `arrowRelease` | 0.133 s |
| Aimed spell of one hand | `MLh_SpellFire_Event`, `MRh_SpellFire_Event` | 0.167 s |
| Staff, left and right | The same | 0.334 s, 0.341 s |
| Ritual spell | The same | 0.567 s |

The delay is read once: at the first update after full draw, or when the spell is ready. Before that
it is 0, and while the shot is held it stays the same. A shout has a
[fixed delay](npc-shouts.md#while-it-runs) instead.

**Where the shooter will be.** The shooter moves on during the delay. So the shot starts from a
predicted place: on the shooter's path at its present speed, or else its place moved by its velocity.
The launch point turns with the predicted facing. That facing is the first of these that fits:

1. With a point to face, the shooter turns toward its last aim point, lead included, the shorter way
   round. It turns at most by its full turn speed × the delay. The full turn speed is the larger of
   the walk and run speeds for a turn on the spot of its movement type. Without one it is
   `fActorDefaultTurningSpeed` (6.2832 radians a second), or `fFlyingActorDefaultTurningSpeed`
   (1.5708) in flight. An actor on a path that cannot move sideways skips this `[likely]`.
2. The direction of its path.
3. Its present facing.

## The target during the flight

| The target | Its place after $`t`$ seconds |
| --- | --- |
| Follows a path | Along the path at its present speed, and no further than its end |
| A dragon on a flight curve | Along the curve |
| Anything else | Its place + velocity × $`t`$ |

In the last case, a movement over 32 units is checked on the navmesh, again in each round:

- An edge on the way holds the target at its own radius before the edge. With the edge nearer than
  the radius, the target counts as standing still.
- Water (triangle flag `0x200`) and a triangle under an opening door or an obstacle (`0x1000`) count
  as an edge.
- A target that stands on a water triangle now counts as standing still, however high it is above it.
- The height becomes the height of the navmesh.
- Without a navmesh under the target, the plain point counts.

## The speed of the target

The velocity of an NPC is that of its body at its last update, a fall included. In flight it is the
movement the actor wants. Something without a body has none.

The player's velocity is smoothed over the last second, so a short side step does not fool an
archer:

- The velocity is stored every 0.05 s. Below 0.01 units a second it counts as 0 at once.
- Entries that point less than 90 degrees away from the present direction are added up. The sum is
  divided by the number of all entries, and only its part along the present direction counts.
  Example: after half a second of standing and half a second at 370 units a second, the player counts
  with 185.
- **A turn to the right** is taken ahead. Each entry and the one before it give a turn in 0.5 s, at
  most 90 degrees, and the mean of these counts. Over 5 degrees clockwise, the velocity is turned by
  it, and its vertical part becomes 0. Example: a player who runs 370 units a second and turns right
  by 60 degrees a second counts with about 306, 30 degrees further to the right.
- A turn to the left changes nothing.

## The plain lead

A weapon shot of a package, and the cast of a script by an actor outside a fight, use a simpler lead.
It aims at the middle body point, has no release delay and no noise, and is not tested on the line of
fire.

- Up to 10 rounds, and one for a target that stands still. There is no least change of the time.
- Each round first tests the distance from the start to the point of the round before. Below 1 unit
  or above 8192 units the rounds stop, and the last point stays. Without gravity this is the distance
  in 3D. With gravity it is the horizontal distance, and a point more than 8192 units higher stops the
  rounds too.
- With gravity, the height of the aim point is the start height + the horizontal distance × the
  tangent of the launch angle of the last complete round. When the first round failed already, the
  shot leaves level.

## The tests before the release

A held arrow and a charged spell are tested when their hold time is over, and again every 0.25 s
until all tests pass:

1. **Noticed.** The combat group still notices the target. This ends 10 s after the last sighting
   that counted, or when the target is 768 units or more from the last noticed place. A spell tests
   this only when it is aimed at the combat target.
2. **Range.** The distance from the predicted start to the aim point without noise is below the range
   of the weapon or spell + both radii.
3. **Angle.** The aim lies within 15 degrees to each side of the
   [predicted facing](#the-time-until-the-shot-leaves), which is `fCombatRangedProjectileFiringArc`
   (30 degrees) in all.
4. **Line.** The line of fire is free.

An archer gives up after the [longest hold](archery.md#range-and-timing). No such limit was found for
a spell `[unknown]`.

## The line of fire

The path runs from the predicted start of the shot to the aim point with its noise, and no further:

- With gravity it is the arc, cut into 4 straight pieces of equal horizontal length. The drop is 0.5
  × gravity × (horizontal distance / (speed × cos pitch))². A point out of range has the arc of 45
  degrees. Without gravity it is one straight line.
- A ball with the projectile's collision radius moves along it. Below a radius of 5 a thin ray is
  tested too. The projectile's own collision layers count, without triggers, traps, zones, and wards.
- The path has no longest distance.

The first hit decides:

| First hit | Line |
| --- | --- |
| Nothing, or the target | Clear |
| Another actor that is also a target of the shooter's combat group | Clear |
| Any other actor | Blocked |
| The world or an object, no blast | Blocked |
| The world or an object, with a blast | Clear when the hit point is nearer to the aim point without noise than the blast radius, and a ray from just before it to the target's middle is free |

The blast radius is the explosion radius for the aim, above. A line that is blocked for more than
1.5 s without a break sets the blocked state, and one clear test ends it. The state belongs to one
shot, and each new shot starts without it. A change of target does not reset it. A flying target has
the same tests.
