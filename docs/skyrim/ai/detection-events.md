---
type: Game Behaviour
title: Detection events
description: The sound events the game keeps per actor for detection - what makes one, its level, how long it lasts, and how an observer that sees nothing checks it.
tags: [game, stealth, detection, npc, audio]
---

# Detection events

An observer that cannot see a target can still notice a sound the target made. The game keeps
one sound event per actor for this. The page belongs to [detection](detection.md),
which holds the formula.

## The event

- Each actor keeps one last event: its sound level, its position, its time, and the reference
  that made it. A new event replaces the old one.
- An event older than `fDetectionEventExpireTime`, 5 seconds, is dropped.
- Only an actor with AI process data keeps an event.

## Sound levels

| Level in a record | Name | Value |
| --- | --- | --- |
| 0 | Loud | `iSoundLevelLoud`, 100 |
| 1 | Normal | `iSoundLevelNormal`, 50 |
| 2 | Silent | `iSoundLevelSilent`, 10 |
| 3 | Very loud | `iSoundLevelVeryLoud`, 200 |

## What makes an event

| Action | Level | Position, and whose event it is |
| --- | --- | --- |
| [A spell cast](#a-spell-cast) | The casting sound level of the costliest effect | The feet of the caster; the caster |
| An explosion with an owner actor | The explosion record's sound level, or Normal for a record without one | The explosion; its owner |
| An explosion with damage above 0 that hits an actor | The explosion record's sound level | The hit actor; the shooter |
| A projectile impact | The sound level of the impact data for the hit surface's material | The impact point; the shooter |
| Summoning a creature | Loud | The summon point; the caster |
| `ObjectReference.CreateDetectionEvent` | The level given | The reference; the owner given |

- A projectile impact makes one event. It makes none when the projectile has no impact data set,
  or the set has no impact data for the material it hit. The sound level in the projectile record
  is never read for detection.
- An explosion makes its event when it is set up. A spell's or a projectile's explosion is owned
  by the caster or the shooter. An explosion a script places with `PlaceAtMe` has no owner, so
  it makes no event.
- An explosion with damage above 0 whose projectile hit an actor also tells that actor that the
  shooter attacked it.
- A flying projectile makes no event: not at launch, and not while it flies. Observers find it
  only through the projectile check below.
- These make no event: a weapon swing, a weapon hit, a drawn bow, a footstep, a jump, a door,
  and a trap other than through its explosion or projectile.

### A spell cast

The event is made when the charge is over and the cast starts, not when the charge starts.

- The costs are cut to whole numbers, and the first effect wins a tie. An aimed spell skips the
  effects that have no projectile. A spell with no usable effect makes no event.
- Only the level of that one effect counts, not the loudest one. A level outside 0 to 3 counts as
  the value 0. The event is still made, and it still replaces the old one.
- A fire-and-forget spell makes one event.
- A concentration spell makes one event at the start. With the delivery Aimed it makes more while it
  runs. The time between them is the relaunch interval in the projectile record of the costliest
  effect. With any other delivery it makes no more. Not known: whether the first repeat comes at
  once or after one interval.
- Each event asks the perk entry point Mod Spell Casting Sound Event. The result 0 stops that event.

## The action sound

A second value feeds the Action part of the Sound term of the formula. It is not an event and
has no position of its own.

- A melee swing sets it to the weapon's sound level, or to the NPC's own sound level for an
  unarmed swing. The unarmed case is not confirmed.
- A shot from a bow or a crossbow sets it to the weapon's sound level.
- A spell cast sets it to the casting sound level, at the same moment as its event.
- It lasts `fActorAlertSoundTimer`, 5 seconds.

## Who checks an event

Not every observer checks. An observer checks a target's event only when both of these hold:

1. Its reaction to the target is not Ally or Friend.
2. The observer is in combat, the target is in combat, or the target is the player and the
   observer would be [hostile](hostility.md#teammates-and-commanded-actors) to the player.

The reaction comes from the relationship rank. Then each faction pair
[merges into it](hostility.md#how-the-game-combines-rank-and-factions):

| Rank | Reaction |
| --- | --- |
| 2 or more | Ally |
| 1 | Friend |
| 0 or -1 | Neutral |
| Below -1 | Enemy |

There are only these four reactions. The Aggression value 3, Frenzied, and being a teammate do not
change the reaction. They count only in the test for hostile. Example: a Frenzied observer whose
reaction to the player is Friend never checks the player's sound.

A teammate or a commanded actor would be hostile to the player by the
[rule for actors with a leader](hostility.md#teammates-and-commanded-actors). Any other observer
would be when it would attack the player by its own Aggression and reaction, or when it has an
[aggro radius](aggro-radius.md) with a Warn/Attack or Attack distance above 0 and its reaction to
the player is Neutral or Enemy.

So a neutral guard never checks the player's sound while neither of them fights. The check of the
target's projectiles is skipped in one more case: the target is not the player and is not in
combat. What an observer does after it hears an event, beyond the stored place, was not found.

## How an observer checks an event

When the sight value is not positive, or the target is out of range, the observer checks the
target's last sound event:

- The event counts within 1,536 units for the player's sound and 512 units for another
  actor's. A very loud sound (level 200 or more) doubles the distance.
- A sound-only form of the formula runs. Its light level is fixed at 225 indoors and 75
  outdoors, and is used only when the event position is in view. Its range for a very loud
  event is 3,072 units before the exterior multiplier. Outdoors it is also multiplied by
  `fSneakExteriorDistanceMult` (2.1), giving 6,451.2 units.
- The observer then checks the target's projectiles within 1,024 units (player) or 512 units
  (another actor), at sound level 50.
- A positive result gives the detection value 0, and stores the event position as the place the
  target was heard.

An actor with an aggro radius has one more rule. When the player's event is less than 0.1 s old,
lies inside the larger of the actor's Warn/Attack and Attack distances, and the actor does not
already fight the player, the actor reacts at once, with no warning and no detection roll. It
starts combat when it [would attack](aggro-radius.md) the player. An actor
with Aggression 0 and Confidence 0 flees instead.
