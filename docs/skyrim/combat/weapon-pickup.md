---
type: Game Behaviour
title: Weapon pick-up
description: When an NPC in combat looks for a weapon to pick up, which weapon it takes, and how it walks to
  it and takes it.
tags: [engine, combat, ai, items]
---

# Weapon pick-up

An NPC in combat can walk to a better weapon and pick it up. A
[disarm](../magic/world-effects.md#disarm) makes it look sooner, but any NPC can do it.

## Who may look

- The race uses equipment and has the flag "Can Pickup Items" (`0x10000000`,
  [race data](../formats/race-data.md)).
- Its Confidence is above 0, and it is not fleeing.
- A near target can block the search. Only the NPC's own combat target counts, not other enemies.

| State | Does a near target block the search? |
| --- | --- |
| Disarmed less than 2 s ago | No |
| Nothing in either hand | No |
| Something in a hand | Yes, unless the target is more than 384 units away |

The test is made before the search. No test was found that stops the walk when an enemy comes near.

The first search after a disarm is 0.5 s later. After a failed search the NPC waits 5 s, and after a
successful one 15 s.

## How far it looks

The distance is a straight line from the NPC to the item. The first row that fits is used.

| State | Greatest distance |
| --- | --- |
| Disarmed less than 2 s ago | 2,048 |
| The target is known as unreachable, or the equipped item reaches more than 1,024 units, such as a bow or an attack spell | 2,048 |
| Nothing in either hand | 2,048 |
| Anything else, such as a melee fighter with a weapon | 768 |

The game also works out a shorter distance for a weapon that is only a little better, from 256 or
512 units up. A mistake in its formula makes this distance too large to leave anything out, so only
the greatest distance counts.

An item more than 256 units from the NPC is skipped when it lies less than 256 units from the target.

## Which weapons count

The search covers loose weapons in the loaded cells, and weapons inside containers and on dead
actors. It skips living actors, and these weapons:

- a disabled or deleted reference;
- a quest item;
- a weapon marked as not playable or not droppable;
- a weapon the race cannot equip;
- a weapon in a locked container, unless the NPC has the key;
- a weapon outside the [area](combat-area.md) the NPC must hold, when it has one;
- anything but a bow, crossbow, or staff, when the target is unreachable.

| Kind | Extra rule |
| --- | --- |
| Bow | Needs arrows on the ground within 384 units of the bow. The arrows with the most damage count, and the nearest on a tie. Arrows the NPC carries do not count |
| Crossbow | None. Its bolts are not tested |
| Staff | Needs charge for at least 3 casts |
| Two-handed weapon | None |

No test was found for the owner of the weapon, for line of sight, for detection, or for a weapon that
still moves or that the player holds.

## Which weapon it takes

1. Each weapon gets the [score](equipment.md) it would have in the inventory. A bow is scored with the
   arrows that were found.
2. A melee weapon on the ground then counts half. A bow, crossbow, or staff does not.
3. The weapon must score more than 1.5 times the current score. The current score is the one of the
   best attack item the NPC has chosen, and 0 when it has none. At 0, any score above 0 is enough.
4. The weapons left are sorted by score, the best first. Each next one gets an extra cost of
   (1 − its score / the score before it) × 4,096. The costs add up down the list.
5. The NPC takes the weapon with the lowest sum of walking distance and extra cost.

Example: the best weapon scores 10, and the second 8. The second gets a cost of (1 − 0.8) × 4,096 =
819. The NPC takes it only when its path is more than 819 units shorter.

## The walk and the pick-up

```mermaid
stateDiagram-v2
    [*] --> Walk: a weapon is chosen
    Walk --> [*]: no path, or the weapon is gone
    Walk --> Ready: 48 units + the NPC's radius from the item
    Ready --> Clip: the weapon in hand is fully drawn, or after 1.0 s
    Clip --> [*]: the weapon is gone
    Clip --> Taken: event in the clip, or after 0.01 s with no clip
    Taken --> [*]: the clip ends
```

- The NPC runs at full speed and does nothing else on the way. No time-out was found.
- The path keeps out of a circle around the target of 256 units plus the target's radius.
- For a weapon in a container or on a dead actor, the NPC walks to that container or actor.
- The clip is the one for `ActionActivate` on the item. For a weapon, the idle records give
  `IdleActivatePickUp` at a height value of 41 or more, and `IdleActivatePickUpLow` at 40 or less.
- The weapon goes into the inventory at the time of the event `PickUp`: 1.0 s in both clips. The time
  comes from `meshes\animationdatasinglefile.txt` and is divided by the play speed of the clip. A clip
  without the event gives the weapon after 0.01 s.
- The NPC takes one weapon. After a bow it also fetches the arrows that were found, the whole stack.

An NPC that is not the player's teammate then equips the weapon with the most damage in its
inventory. That need not be the new one. Its [list of combat items](equipment.md) is also built
again, so the normal choice can change the weapon soon after.

## Owned weapons

An NPC that takes an owned weapon commits no crime: there is no bounty and no witness. The weapon
keeps its old owner, unless the NPC may take it, and then it loses the owner. A teammate of the player
goes through the theft rules as if the player took it, and the weapon loses its owner.
