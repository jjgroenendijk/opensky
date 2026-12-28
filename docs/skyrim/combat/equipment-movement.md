---
type: Game Behaviour
title: Equipment and combat movement
description: How the best set of items of an NPC in a fight changes its movement, and the score and range of a set.
tags: [engine, combat, ai]
---

# Equipment and combat movement

An NPC's combat AI works out [two sets](equipment.md#two-sets) of equipment each second. It equips the
use-now set. The ideal set can change where the NPC walks.

The movement looks at the two sets again every 0.25 s with the [movement branch](movement.md). It
uses the range of the use-now set, or the range of the ideal set when both of these hold:

1. The maximum range of the ideal set is smaller.
2. The target is nearer than the [near border](equipment.md#classes-and-passes), or the ideal score
   is above the use-now score times a factor: 10 for a defensive style, 2 for a middle one, and 1.5
   for an offensive one, blended by the defensive minus the offensive multiplier.

## The score and range of a set

Only the attack items of a set count: weapons, bare hands, and attack spells, staffs, scrolls, and
shouts. The game goes over them in the order they were taken. An item counts when its score is above
0.1 × the sum so far, and its maximum range reaches the distance limit of the set.

- The score of the set is the sum of the scores of the counted items. These are the plain scores: no
  +0.1, and no distance term, in both sets.
- The maximum range of the set is the smallest maximum of the counted items. Its best range is the
  smallest best range of them. The radii are added afterwards. A sword beside Firebolt has the range
  of the sword.
- When no item counts, the score is 0, and both ranges are the general maximum combat range, 4,096
  units. This is also the limit for the range of a spell without a projectile.

| Set, with a sword that scores 7 | Score |
| --- | --- |
| Sword and shield, or sword and empty-hand block | 7 |
| Two equal swords | 7 + 6.99 = 13.99 |

A sword chosen while the target is far away does not reach the near border, so it does not count.
The use-now score is then 0, the ideal melee set wins, and the NPC walks in.

## The target's range

It is the longest maximum range of what the target has equipped now. Items it only carries do not
count. A sheathed weapon most likely counts. The rule is the same for the player.

| Equipped by the target | Range |
| --- | --- |
| Melee weapon | Its reach, without the 256 |
| Bare hands, with both hands empty and no other range | The unarmed reach of the race × scale, 96 for a Nord |
| Bow or crossbow | The flight range of the equipped ammunition, or 0 without any |
| Aimed hostile spell | 0.9 × the projectile's range, at most 4,096 |
| Hostile spell on an actor or a place | The general maximum combat range |
| Shield, torch, ammunition, a spell on itself or by touch, or one that is not hostile | 0 |

A shout counts as the spell of its current word. The radii are added only to a range above 0.

## What the NPC does

| Case | What the NPC does |
| --- | --- |
| The ideal set is used, and it is melee | It uses close movement and walks in to its [melee distance](movement.md#distances). The bow or spell stays in hand on the way |
| The same, on the way | It may still shoot or cast. The weapon changes when the normal choice picks the sword, at about 425 units |
| It is not used | It keeps ranged movement, at its preferred distance |
| It is shorter but not used, and the foe comes closer | The low edge of its range is 0, so an archer never backs away |

When the ideal set has the longer range, nothing changes: the use-now set decides. The next choice,
at most 1 s later, can bring the old set back, and the movement follows within 0.25 s.

The ideal set asks for `Magicka` of twice the cost. Below that it becomes a weapon. So a mage that
runs low on `Magicka` comes in close when the target is near.

Example: a bandit holds a bow and carries a better sword. The bow scores 2.625, and the
sword 7 in the ideal set. 7 is above 2 × 2.625, so a bandit of a middle style walks in from any
distance. A fully defensive one needs 10 × 2.625, so it walks in only when the target is near.
