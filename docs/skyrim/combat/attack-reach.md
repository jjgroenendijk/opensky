---
type: Game Behaviour
title: Reach check of an attack
description: How an NPC tests that a drawn melee attack will reach - the strike time, where both fighters will stand, the free way of a long attack, and worked distances for a bandit.
tags: [engine, combat, combat-ai, npc, melee]
---

# Reach check of an attack

An NPC does not start a melee attack that it expects to miss. Every attack that the [weighted
pick](attack-data.md#the-ais-pick) draws gets its own check. The check works out where both fighters
will stand when the weapon strikes.

## The loop around it

The attack loop of a hand tries three things in order: a special attack with its own chance, an
attack with the attack chance, and a wait of 0.25 s. The first that starts wins. After an attack the
loop starts again at once.

The attack chance is rolled first, with no distance test before it. So the loop also rolls while the
target is far away. The other tests come after the roll: the NPC can attack, its group notices the
target, and the first range gate. A pass that starts nothing always waits 0.25 s and changes nothing
for the next one.

For each drawn attack the order is:

1. the attack's own second roll;
2. the cone test at 0.67 × the strike angle;
3. the reach check of this page;
4. the event to the behaviour graph.

A failure at any of them removes the attack, and the game draws again.

## The strike time

The strike time T is the time of the `HitFrame` mark in the attack's first clip, in seconds, divided
by the weapon speed of the hand that swings. An attack without a clip or without a `HitFrame` has a
strike time of 0, and is never a candidate. A bash does not use the weapon speed.

## The rule

1. **Own move L.** It is the attack's [travel](attack-data.md#the-ais-pick). For a travel of −1 it is
   the NPC's present real speed × T.
2. **Early test.** The distance now is at most L + reach + radii + the target's present speed × T.
3. **End place.** The clip's root offset at its end, turned to the NPC's facing, lies in the NPC's
   [combat area](combat-area.md).
4. **Own place at the strike.**
   - Travel −1: [predicted](movement.md#the-predicted-distance) from the real velocity, T ahead.
   - Travel from 0 to 5: the present place. The NPC's velocity is not used.
   - Travel above 5: the present place + the clip's offset at `HitFrame`, turned to the facing.
5. **Free way.** Only for a real travel above 32 units. The way must be free on the navmesh and free
   of living actors, where they will be by then. The target counts as such an actor. With too little
   free length the attack fails. With enough, the NPC's place is pulled back to where it is stopped.
6. **The target's place at the strike.** Predicted from its real velocity, T ahead. For a player who
   does not move away from the NPC, only half of T is used.
7. **Reach.** The distance between the two places is at most reach + radii when the NPC's own
   predicted move is at most 32 units. Otherwise it is at most 0.9 × reach + radii.
8. **Cone again.** Only when the NPC's own move is above 32 units. From the NPC's predicted place, the
   target's predicted place lies within 1.5 × the strike angle to each side of the present heading +
   the attack angle.
9. **Free line.** A line between the two torsos at the predicted places hits nothing, or only the
   target.

| Travel | Free length it needs |
| --- | --- |
| 32 | 0 |
| 32 to 256 | A straight line from 0 to 128 |
| Above 256 | L − 128 |

The distances in 2 and 7 are flat, from centre to centre. Height is added only when the middles of
the bodies differ by at least half the height of the taller one. The first range gate uses the full
3D distance.

There is no least distance, but two steps act like one. Step 5 stops a long attack when the target is
too near in front. Step 8 stops an attack that would end past the target.

A bash runs the same check with `fCombatBashReach` (141) as the reach.

## Facing the target

A melee loop also makes the NPC face its target within reach + 512 + radii. Within reach + 128 +
radii that wish has a higher priority. What wins is on the page about [moving
paths](moving-paths.md#where-the-face-points).

## Example: a Nord bandit

The reach is 141, the weapon speed 1, and the radii 28. So the limit is 169, or 154.9 when the
bandit's own move is above 32 units. The times come from the vanilla male one-handed clips. The run
of 370 units a second is an example.

| Event | Strike time | Travel |
| --- | --- | --- |
| `attackStart` | 0.367 s | −1 |
| `attackPowerStartInPlace` | 0.6 s | 0 |
| `attackPowerStartForward` | 0.733 s | 263.4, and 484.5 at the clip's end |
| `attackPowerStartBackward` | 1.0 s | 86.5 |
| `attackPowerStartLeft` | 0.633 s | 89.6 |
| `attackPowerStartRight` | 0.636 s | 108.2 |

| Bandit and target | Attack | Starts from at most |
| --- | --- | --- |
| Both stand | Normal | 169 |
| The bandit runs at a standing target | Normal | 154.9 + 135.8 = 290.7 |
| The target stands | Forward power attack | 154.9 + 263.4 = 418.3, and at least about 163 for the free way |
| The target stands | Backward power attack | 154.9 − 86.5 = 68.4 |
| The bandit stands, the target runs away | Normal | 169 − 135.8 = 33 |
| Both run at the same speed | Normal | 154.9 |
| The target runs away | Forward power attack | about 147 |
