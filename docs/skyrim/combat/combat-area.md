---
type: Game Behaviour
title: Combat area
description: The area a fighter may not leave - its centre and radius, when it moves, how a fighter returns to it, and what a player sees who runs away from a fight.
tags: [engine, combat, combat-ai, npc]
---

# Combat area

Every fighter has a combat area. It is made by the game: no record and no script is needed. It stops
a fighter from chasing a target across the whole world.

## Centre and size

| Point | Rule |
| --- | --- |
| Shape | A sphere: the 3D distance to the centre must be below the radius. A move can add a margin, such as the body's radius |
| Centre | Where the actor stood when the fight began. A flying actor's centre takes the target's height at each check |
| Radius | 4,096 units, or 8,192 when it was attacked in the last 1,000 s |
| Flying actor | Twice the radius |
| Flying mount with a rider | No limit |
| Off | While the actor flees, and below the High process level |

The time of the last attack starts as "never" in each fight. So a fight starts with a radius of 4,096,
and the first hit makes it 8,192 for the next 1,000 s.

The centre is checked once a second. It moves to the actor's present place in three cases:

- it was attacked in the last 1 s;
- a target faces it within 30 degrees and is near enough. The limit is 4,096 units when the target
  looks straight at it, falls to 1,024 at 30 degrees, and has the radii added. It needs no clear
  line and no detection;
- the area becomes active again.

"Attacked" is the same event as the [combat event](strength.md#combat-events) of the threat ratio. A
hit by another actor sets it, and so does a hostile spell. So does every loss of `Health` while the
actor has `Health` above 0: each tick of damage over time refreshes the time.

A package that holds a position gives a second area, and that one wins. Its centre is the package's
place, and its radius is the package's, at least 256 units. It is off while the actor flees, and
when the actor's range is under 1,024 units.

## What it limits

- The [choice of a target](loop.md) takes 2,000 points off a target outside it.
- The return to the area, below.
- The search points and the centre that a [searching](search.md) member goes to. The area is off
  while the actor flees, so it limits no flight goal.
- Places around a target, and path length.
- The goal of a combat move. A goal outside is pulled back along the line to where
  the line leaves the sphere. When the line never crosses the sphere, the goal becomes the start
  point.

## Returning to the area

A fighter outside its area runs, at level 2, toward the centre. It stops as soon as it is inside
again, so it does not go to the centre itself. This move ranks above ranged movement, close
movement, and the search. It ranks below fleeing and hiding. Attacks and shots go on beside it.

A player who runs away from a fight sees this:

1. The NPC follows only to the edge: 4,096 units from the centre, or 8,192 when it was attacked in
   the last 1,000 s.
2. It stays at the edge, and still shoots or casts when it can.
3. When the target is lost, it searches. Then it goes back to its package.

The chase can go further, because the centre can move to the NPC, as above. Example: a player turns
round and looks at a bandit 1,500 units away. The bandit's area now starts where the bandit stands.
