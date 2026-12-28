---
type: Subsystem
title: Hit reactions
description: Which values OpenSky reads for a hit reaction, how long a stagger lasts, and what a pain
  reaction and a weapon hit show.
tags: [engine, combat, animation, behaviour-graph]
---

# Hit reactions

The game's rules are on [the Skyrim page](../../skyrim/combat/hit-reactions.md). OpenSky follows
them. This page says which values OpenSky reads for each hit, and where the results go.

## In OpenSky

Three hits go through one rule, `HitReactionRule`: the player's own blow, an NPC's blow on the
player or on another NPC, and an arrow or bolt. A spell projectile does not. A spell staggers
through its own effect.

- The weapon stagger is the weapon record's value. An NPC's arrow carries the value of its bow.
- The attack stagger comes from the attack data of the attacker's race, for the graph event of the
  attack. An arrow reads the data of the draw event, `bowAttackStart` or `crossbowAttackStart`.
  Without attack data the value is 0, so only `BowStaggerBonus` can make such a hit stagger.
- A target's present speed is the player's planned ground speed, or the ramped speed of the NPC's
  mover. An NPC that something holds in place has speed 0. The walk and run speeds hold the speed
  multiplier, the worn weight, and the scale, because the present speed does too.
- An NPC recoils while it plays the recoil of its own blocked blow.
- The player starts an attack while its graph winds up or swings. An NPC does so in its windup.
- The "blocked" flag needs a raised guard and a hit from the
  [front](../../skyrim/combat/melee-damage.md#what-a-block-needs).

Example: a draugr bashes the player, who raises an axe for a swing. The player plays the large
recoil and does not stagger.

The events go out in this order: the large recoil or the stagger, the target's Block Hit, the
attacker's recoil. `staggerMagnitude` and `staggerDirection` are written before the stagger event.

## The stagger mark

The mark starts and ends with the graph events `staggerStart` and `staggerStop`. It ends after
`fStaggerMaxDuration` at the latest. The player's mark blocks a new swing. An NPC's mark holds its
combat machine. An NPC without a running graph keeps the mark for 0.7 s, the length of the clip.

## Pain reaction

A pain reaction starts only for an actor that is alive and resident in the world. An actor in a
knock state, an essential actor that kneels in bleedout, and a reanimated actor get none. The
player gets a flash and a rumble, and an NPC says its Hit line. The active effect runtime asks for
one when it [starts a hostile effect](../../skyrim/formats/magic-records.md#mgef-data), so a cloak,
a hazard, and a poison cause it like a projectile does. The hit report itself says no Hit line for
a spell.

## The flash of a weapon hit

A weapon hit on the player starts `GetHit` and rumbles the controller. The player's own melee blow
on an actor only rumbles. The big motor is the low-frequency one. The kill cam skips the flash and
keeps the rumble.

## Reading it

- `openskycli game state assist` lists the last 8 hits under `hitReactions`. Each has the values
  of the strength, the `staggerMagnitude` and `staggerDirection` written to the graph, and which
  of `largeRecoil`, `blockHit`, and `attackerRecoils` it gave.
- `openskycli game state player` lists the last 8 pain reactions under `pain`, and the last
  rumble.
