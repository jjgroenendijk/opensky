---
type: Game Behaviour
title: Ranged combat movement
description: How an archer or a mage moves in a fight - the range band, cover, the search for a place to attack from, the strafe or circle, and the slow approach.
tags: [engine, combat, combat-ai, npc, archery, magic]
---

# Ranged combat movement

An NPC whose held item has a range, less the radii, above 1,024 units uses the ranged branch of
[combat movement](movement.md). The item can be a bow, a crossbow, a spell, or a staff. The movement
loop runs beside the attack loop, so an archer moves while it draws and aims.

`O` is the offensive and `Df` the defensive multiplier of the [combat
style](../formats/combat-style.md). "Radii" is the sum of both actors' radii. A three-point blend is
on the [combat style](../formats/combat-style.md#the-general-block) page.

## The loop

| Step | Out of the band | In the band |
| --- | --- | --- |
| 1 | Use cover | Use cover |
| 2 | Find an attack location | Find an attack location |
| 3 | Move to its range | Strafe or circle |
| 4 | Strafe or circle | Wait 0.25 s |
| 5 | Wait 0.25 s | |

Two distances shape the loop:

- low = the minimum range of the item + radii, or 0 when the
  [ideal set](equipment-movement.md) has a shorter range than the set in use;
- high = the preferred distance + radii. The preferred distance is a three-point blend of 1,024,
  1,280, and 1,536 units over `Df − O`: 1,024 for a fully offensive style and 1,536 for a fully
  defensive one.

The band runs from low − 256 units, at least 0, to high + 512, at most the greatest range. The test
uses the 3D distance [predicted 0.5 s ahead](movement.md#the-predicted-distance).

### Move to its range

The goal lies on the line from the target to the NPC: at high when the NPC is farther away than
high, otherwise at low. The NPC moves at fast walk, forward or backward, and always faces the
target. The first check comes after 0.5 s, then one every 0.1 s.

### The 20 degree rule

At the NPC, the rule compares the direction to its own path point with the direction to the target.
The move goes on only when that angle is between 20 and 90 degrees, or above 160 degrees. It is
cancelled at 20 degrees or less, and from 90 to 160 degrees.

- Straight back is 180 degrees, so a retreat goes on.
- Straight forward is 0 degrees, so an approach is cancelled at its first check, 0.5 s after its
  start. A cancelled move counts as done, not as failed. So the loop starts again at once, without
  the wait of 0.25 s, and tries cover, an attack location, and then the approach again.
- When the path bends 20 to 90 degrees away from the target, the move goes on without a break.

So a player sees a slow approach in short parts. Its speed was worked out and not measured: a human
with a bow moves at fast walk, about 80 + 0.33 × (370 − 80) = 176 units a second, and with the bow
drawn at only 120 to 135. From 6,000 units away, an archer of a middle style stops near 1,820 units,
which is 1,280 + radii + 512. For those 4,180 units it needs at least about 24 s, plus the small
stops. Cover or an attack location can move it faster in between.

## Use cover

Cover is the first choice, in and out of the band. It needs a projectile with a range above 1,024
units. It is skipped for 5 s after a failed search.

A cover is a navmesh edge with a cover height, or a ledge. What the flags mean, and where the NPC
hides and leans out, is on the [navmesh cover](../formats/navmesh-cover.md) page. These rules pick
the place:

- A cover that is no ledge is at least 64 units high. The edge is at least 2 radii long and cuts the
  line to the target.
- A cover object that moved in the last second does not count.
- The distance from the target is at least the larger of 768 units and low − 512. It is at most the
  smaller of high + 768 and the greatest range. The hiding spot and the attack spot must keep to
  this. The middle of the edge may lie 256 units beyond the greatest distance.
- The search closes ground further than `1536 + 1536 × Df` units from the NPC, in a straight line.
- Other enemies seen in the last 5 s are at least 512 units away. None of them has a clear line
  within 2,048 units.
- The place is in the [combat area](combat-area.md).

What the NPC does there:

1. It runs to the spot, one radius + 16 units behind the edge, or 128 units more at a ledge.
2. It hides, and crouches when the cover is low. The wait is a three-point blend of 1.5, 2.5, and 5
   s over `Df − O`.
3. It comes out at fast walk. Over low cover it shoots from the same spot. Otherwise it steps 2
   radii + 16 units past an open end of the edge. At a ledge it steps forward to the edge.
4. It waits up to 10 s for a view of the target.
5. It attacks for a three-point blend of 2, 4, and 8 s over `O − Df`. It goes back early when the
   target faces it within 60 degrees to each side and has it in range. This is checked every 0.25 s.
6. It repeats from step 2.

The spot is tested every 0.5 s. The step ends when the target is nearer than the larger of 512 units
and half of (low − 512), or farther than 1.25 × (high + 768), at most the greatest range. When the
target faces the spot within 45 degrees to each side, the cover must still block the line.

In vanilla, 11,401 of 19,272 navmesh records list cover triangles, so the data exists in many
places. How often a fight meets all the rules is not known.

## Find an attack location

All of these are needed:

- at least 5 s have passed since the last total failure;
- the NPC has a projectile to aim;
- the target was not seen for 3 s, or something blocked the aim line for more than 1.5 s.

Three searches run in order, and the first success wins:

1. **Step sideways.** The NPC must face the target within 30 degrees to each side, be in range, and
   not be driven by an animation. The first side is random, then the other side is tried. Points at
   64, 128, 256, 384, and 512 units are tested. The first with a clear shot is taken, at fast walk.
2. **Path search.** The search closes ground further than 1,024 units from the
   NPC in a straight line, and stays at least the target's radius +
   384 units away from the target. The first reached point with a clear shot in range is taken, at a
   jog, and the NPC faces its way. Places are not rated: the cheapest path wins.
3. **Go to an ally.** This is used only when the NPC does not see the target and its group has more
   than one member. The ally must be 256 to 4,096 units away and within range of the target. The NPC
   runs there and stops once it sees the target.

Each search also ends at its path's end or failure. When all fail, the step waits 5 s.

## Strafe or circle

One roll is made: 0.75 × the style's `CSLR` strafe value. The loop reaches it about four times a
second. After a pass, the movement data of the race picks one of the two, with no second roll:

- a strafe, when the left and right walk and run speeds are all above 0;
- a circle otherwise.

**A strafe:**

- starts only on the navmesh, while the NPC faces its target within 30 degrees to each side, and
  while its movement is not driven by an animation;
- goes sideways, at right angles to the line from the target to the NPC, to a side drawn at even
  odds; the other side is tried once when the first fails;
- goes a random distance from 96 to 256 units, and at least 3 times the NPC's radius;
- has a [least length](movement.md#the-tests-of-every-move) of the larger of 2 × radius and 96
  units, inside the combat area;
- walks at fast walk.

A strafe that fails does not go on to a circle. **A circle** is the same step as in [close
movement](../formats/combat-style.md#close-range-movement), with the same angle and the same end. It
does not roll its own circle chance.

There is no pause after a strafe that ends well: the loop starts again at once. After a failed roll
or a failed strafe it waits 0.25 s.
