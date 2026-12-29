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

The first search after a disarm is 0.5 s later. After that, a wait starts when the whole pick-up ends,
so after the walk, the clip, and the arrows:

| How it ends | Wait |
| --- | --- |
| Everything was taken | 15 s |
| The NPC may not look, or found nothing | 5 s |
| There is no path, or the path fails | 5 s |
| The weapon is gone, disabled, or deleted | 5 s |
| The weapon was taken, but the arrows failed | 5 s |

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
actors. A container that nobody has opened counts too: the game reads its base list with the
changes, and a form counts when its total is above 0. The levelled items of a placed container were
already rolled when its reference was loaded. The search skips living actors, and these weapons:

- a disabled or deleted reference;
- a quest item;
- a weapon marked as not playable or not droppable;
- a weapon the race cannot equip;
- a weapon in a locked container, unless the NPC owns the container or has the key;
- a weapon outside the [area](combat-area.md) the NPC must hold, when it has one;
- anything but a bow, crossbow, or staff, when the target is unreachable.

| Kind | Extra rule |
| --- | --- |
| Bow | Needs arrows on the ground within 384 units of the bow. The arrows with the most damage count, and the nearest on a tie. Arrows the NPC carries do not count |
| Crossbow | None. Its bolts are not tested |
| Staff | Its enchantment must have an effect. The charge left in that copy must be at least 3 times the cost of the enchantment for this NPC, with its skill and perks. A copy with no charge of its own counts as full |
| Two-handed weapon | None |

No test was found for the owner of the weapon, for line of sight, for detection, or for a weapon that
still moves or that the player holds.

## Which weapon it takes

1. Each weapon gets the plain [score](equipment.md) it would have in the inventory: without the terms
   for the distance to the target and for a held item. A bow is scored with the arrows that were
   found.
2. A melee weapon on the ground then counts half. A bow, crossbow, or staff does not.
3. The weapon must score more than 1.5 times the current score. The current score is the
   best plain score of all attack items the NPC carries, in its hands or not. Bare hands (0.01 less),
   spells, scrolls, staves, and shouts count too. It is 0 only when there is no such item, and then
   any score above 0 is enough. The list is scored again about every 1 s, so the value can be that
   old.
4. The weapons left are sorted by score, the best first. Each next one gets an extra cost of
   (1 − its score / the score before it) × 4,096. The costs add up down the list.
5. The NPC takes the weapon with the lowest sum of walking distance and extra cost.

Example: the best weapon scores 10, and the second 8. The second gets a cost of (1 − 0.8) × 4,096 =
819. The NPC takes it only when its path is more than 819 units shorter.

## The walk and the pick-up

```mermaid
stateDiagram-v2
    [*] --> Walk: a weapon is chosen
    Walk --> [*]: no path, or the path fails
    Walk --> PutAway: near enough to the item
    PutAway --> Pause: the hands are down, or a draw has begun
    Pause --> Clip: 1.0 s
    Clip --> Taken: event in the clip, or after 0.01 s with no clip
    PutAway --> [*]: the weapon is gone
    Clip --> [*]: the weapon is gone
    Taken --> [*]: the clip ends
```

- "Near enough" is 48 units + the NPC's radius + the item's radius. The item's radius is half the
  horizontal diagonal of the bounds in its base record.
- The NPC runs at full speed. A sphere around the target of 256 units plus the target's radius is
  [closed ground](../ai/combat-path-search.md#closed-ground). An NPC inside it may leave it, or
  walk straight to the weapon. A weapon inside, with the NPC outside, normally gives no path. No
  time-out was found, for the walk or for putting the weapon away.
- The path ends with the NPC facing the item, the container, or the body, within 5°. Nothing was found
  that turns it after that.
- The NPC gets the order to put its weapon away at the arrival. Fists and spells count like a weapon.
  When the animation cannot start yet, the game asks again at every update. The 1.0 s starts when the
  weapon is away. An NPC whose hands are already down goes straight to it.
- The NPC does not notice during the walk that the weapon is gone. The game tests this at arrival,
  before the clip, and when the weapon is taken.
- For a weapon in a container or on a dead actor, the NPC walks to that container or actor.
- The clip is the one for `ActionActivate` on the item. For a weapon, the idle records give
  `IdleActivatePickUp` at a height value of 41 or more, and `IdleActivatePickUpLow` at 40 or less.
- The weapon goes into the inventory at the time of the event `PickUp`: 1.0 s in both clips. The time
  comes from `meshes\animationdatasinglefile.txt` and is divided by the play speed of the clip.

### What else the NPC does

On the way the NPC can still attack, block, cast, shout, drink, and change equipment, but it does not
aim. From the arrival on it starts none of these until the pick-up ends. It stands still, except
for a dodge. What it was doing at the arrival is handled like this:

| Running action | What happens |
| --- | --- |
| Block | It ends at once |
| A bow being drawn or held | The shot is cancelled |
| A spell that charges or is held | It is interrupted |
| Melee swing or shout | No stop was found. The weapon goes away when the animation graph allows it |

In combat an NPC with its weapon away is told to draw it at every update. So it begins to draw again
during the 1.0 s, and this does not start the wait again.

| Event | Effect on the pick-up |
| --- | --- |
| It dodges a danger | A pause; the pick-up goes on after the dodge |
| It is knocked down or paralysed | A pause until it is up again |
| It begins to flee | None. A fleeing NPC only starts no new search |
| It is staggered, it gets a new target, or the target dies | None was found |
| The fight ends, the NPC dies, or it is told to ignore combat | The pick-up ends |

### The weapon in hand

An NPC that is not the player's teammate equips the weapon with the most damage in its inventory at
the moment it takes a loose weapon. That need not be the new one. Its
[list of combat items](equipment.md) is also built again at each take, so the normal choice can
change the weapon soon after.

### The arrows after a bow

The arrows that were found with a bow are a second pick-up right after the first, of the whole stack.
The NPC puts its weapon away again, walks, waits, and plays the clip in the same way. Two things
differ: no ground around the target is closed, and arrows that are already gone
at the start are skipped, which counts as success. When the arrows fail later, the NPC keeps the bow.

### Containers and dead actors

- There is most likely no clip, because both pick-up idles need a target that can be carried. The
  weapon is then taken 0.01 s after the pause of 1.0 s.
- The NPC takes all copies of that weapon that the container or actor holds.
- A container plays its open sound. One whose record leaves the sound to its open animation is silent,
  because that animation starts only for the player. No sound was found for a dead actor, and no close
  sound.
- The weapon with the most damage is not equipped at once. The normal choice puts it in the hand.
- From a locked container of someone else, an NPC that has only the key gets nothing. That does not
  count as a failure, so the wait is 15 s.

## Owned weapons

An NPC that takes an owned weapon commits no crime: there is no bounty and no witness. The weapon
keeps its old owner, unless the NPC may take it, and then it loses the owner. A teammate of the player
goes through the theft rules as if the player took it, and the weapon loses its owner.
