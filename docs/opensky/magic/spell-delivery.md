---
type: Subsystem
title: Spell delivery
description: How OpenSky delivers a spell - refusals, what a delivery carries, the shared projectile pipeline, the order of bystanders, and its own choices for wards and absorption.
tags: [engine, magic, spells, projectiles, resistances, combat]
---

# Spell delivery

The game's rules are on [the Skyrim page](../../skyrim/magic/spell-delivery.md). Casting itself
is on the [spellcasting](spellcasting.md) page.

## Which deliveries run

A refusal is the `deliveryUnsupported` failure, with a sentence and a count. A concentration cast
at a target location is refused, and no spell on the install has that shape.

A touch asks the combat side for the bodies in reach, the one closest to straight ahead first. The
player's touch then takes the first one its eye sees. A target actor cast by the player takes the
actor the activation finds, and an NPC that raises a corpse takes that corpse. Without such an actor
it falls back to the aim ray. A held touch or target actor cast picks again at each application.

The entries whose effect explosion has the chain flag are worked out from the
`EXPL` record in the adapter, so the hit rules stay free of record reads.

A self cast with an area is read per entry: an entry with no area still applies to the caster.
The area entries land like a blast at the middle of the caster's capsule, by the rules on the
Skyrim page.

The runes wait in the magic of the session, not among the flying projectiles. So a cone, a spell
projectile, a flame, and a beam each report the way they took, and a rune on that way goes off on its
next step. The runes are also kept in the world state on the player, for every caster, and are read
back from there when a load changes it.

Every delivery runs except a concentration cast at a target location, which none uses.

What a delivery carries is fixed once, when the spell is cast: the spell, its plugin, the caster,
the whole effect list, whether any entry is hostile, the `SPEL` "Ignore Resistance" flag, and the
`PROJ` its `MGEF` names. A bow's damage follows the same rule. A spell in the air must apply the
spell that was cast, not whatever the caster has readied when it lands.

## Spell projectiles

There is one projectile pipeline. An aimed fire-and-forget cast fires its `PROJ` through the same
runtime an arrow flies through, with the same update, integrator, impact query, and range and
lifetime limits. The arrow-only parts (spending ammunition, the
draw-scaled speed, and the upward tilt) apply only to an arrow
([projectiles](../combat/projectiles.md)).

A spell whose `MGEF` names no `PROJ`, whose `PROJ` the load order lacks, or whose `PROJ` is hitscan
or has no speed launches nothing. That is a counted refusal, not a projectile standing still in the
caster's face.

OpenSky follows the rule for the ground below a cone, on the Skyrim page. A ripple's size becomes a
water ring whose strength is the size ÷ 100, at most 1.

OpenSky pushes bodies, casts the spell on objects, sends `OnHit` to trigger objects, checks a keyed
activator, and sets off runes by the cone rules on the Skyrim page.

A held flame spell, such as Flames, has two parts. Its effects reach an actor through the aim ray,
once per second. Objects take damage from the
[launches of the flame](../../skyrim/scripting/papyrus-destruction.md#held-flames): each launch casts
its rays from the casting hand along the aim. No `PROJ` flies.

## What a projectile shows

The light fades and the use of the velocity for the model's facing are OpenSky's choices. A beam
uses the fade duration (0x30); the decal link (0x54) is read by xEdit but not used.

## What a landed spell reaches

- Bystanders are ordered by distance and then by key, so the order is always the same.
- Distance is measured to the actor's capsule, not its feet, so a blast at head height catches
  someone standing beside it.

Every scaled entry records the effect, the target, the resistance value, the base magnitude, and the
multiplier.

## Defences

That a ward comes before absorption is OpenSky's choice; no source orders the two.

Ward Power regenerates at 40 points a second, which refills a lesser ward in about a second, as UESP
describes it charging. The rate and the break stagger strength are OpenSky's choices. `IsWardState`
answers 1 while Ward Power is above 0 and 2 for one second after a break. Those values are taken
from the statuses of the Papyrus `OnWardHit` event, because the condition's own Creation Kit page
gives none. Treat them as unconfirmed.

## What a hit tells the fight

A landed spell reports to the [combat loop](../combat/loop.md) as an arrow does: the target is
angered, put in the fight, and staggered. Death is unchanged: the effect moves health, and the death
component answers when it reaches zero.
