---
type: Game Behaviour
title: OnHit events of magic
description: Which OnHit events a spell, a scroll, a staff, an enchantment, a rune, and a hazard send, and what their arguments name.
tags: [magic, scripting, papyrus, projectiles]
---

# OnHit events of magic

Magic sends two kinds of `OnHit`. An explosion adds [its own
events](../combat/explosions.md#the-onhit-events).

## The effect event

It is sent for each entry of the spell, each time that entry is added to an actor or renewed on it.
The spell does not have to be hostile: a heal on another actor sends it too.

| Argument | Value |
| --- | --- |
| `akAggressor` | The caster |
| `akSource` | The magic item: the spell, the scroll, the spell of a shout, or the enchantment of a staff, never the staff itself. For a weapon enchantment or a poison it is the weapon |
| `akProjectile` | The `PROJ` in the data of that `MGEF`, also when nothing flew. None when it names none |
| Power, sneak, bash, blocked | False |

It is not sent for:

- a disease, an ability, or an addiction;
- an effect with no caster;
- an effect with the "No Hit Event" flag;
- an entry that was refused by its conditions, a ghost, a full ward, absorption, or full resistance;
- a caster and a target with the same base record, so never for a cast on oneself.

An object that is not an actor never gets this event.

## The projectile event

It is sent once for each launch, to the first object or actor hit. `akAggressor` is the shooter.
`akSource` is the default weapon of the `PROJ` when it names one, else the magic item.
`akProjectile` is the `PROJ`, and all flags are false. On an actor it comes after the effect
events. A projectile that a ward stops still sends it.

## By kind

| Case | Events |
| --- | --- |
| Aimed projectile | One effect event for each entry, and one projectile event |
| Actor in the area of a hit | Effect events only, one for each entry that reaches it |
| Held flame, held beam with a `PROJ` | At each launch, one projectile event for the first object hit, and one effect event for each entry on each actor hit. A vanilla beam launches every 0.3 s |
| Held ray without a projectile | Every 0.25 s, one effect event for each entry |
| Touch, target actor | One effect event for each entry; every 0.25 s when held |
| Self spell with an area | One effect event for each entry on each other actor |
| Cone | Effect events for each actor, and one projectile event for the first actor. An object on a trigger layer gets one on every step |
| Rune that goes off | One effect event for each entry on each actor in the explosion. `akAggressor` is who placed it, and `akSource` is the spell |
| Hazard | Effect events at each hazard interval. `akAggressor` is its creator, and `akSource` is the hazard's spell. Without a creator there is no event |
| Cloak | Every 0.5 s by default, one effect event for each entry on each actor in range. `akAggressor` is the wearer, and `akSource` is the spell that the cloak applies |
| Weapon enchantment, poison | One effect event for each entry, beside the event of the weapon's own hit |

Example: a Firebolt with two entries hits a bandit. Its scripts get two effect events and then one
projectile event.

[Grab Actor](../physics/grab.md#the-end-of-a-magic-hold) sends its victim no event, neither while it
holds it nor when it throws it.

A waiting [rune](runes.md) gets a projectile event from a cone, a spell projectile, a flame, or a beam
that touches it, and then it goes off. A spell projectile can send it two, because it can pass both
the general hit and the trigger step.
