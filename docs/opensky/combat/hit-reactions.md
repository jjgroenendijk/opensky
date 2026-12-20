---
type: Subsystem
title: Hit reactions
description: How OpenSky runs the game's hit reaction rules, and the pain reaction it starts.
tags: [engine, combat, animation, behaviour-graph]
---

# Hit reactions

The game's rules are on [the Skyrim page](../../skyrim/combat/hit-reactions.md). OpenSky follows
this rule; the sections below say what it leaves out.

## Pain reaction

OpenSky skips the image-space flash while the kill cam plays. `openskycli game state player` lists
the last 8 reactions under `pain`.

## In OpenSky

The player's hit on an NPC, an NPC's blow on the player, and an arrow that lands on an NPC or
on the player go through the rule above.

- S comes from the attack data of the attacker's race for the attack's graph event. An attacker
  without attack data uses its weapon's stagger value.
- A target runs when it is the player at a run or sprint, or an NPC that closes on its target.
- A target recoils while it plays the recoil of its own blocked blow.

`openskycli game state assist` lists the last 8 hits under `hitReactions`, each with the values
of the magnitude, the `staggerMagnitude` and `staggerDirection` written to the graph, and which
of `largeRecoil`, `blockHit`, and `attackerRecoils` it gave.

- An arrow has no attack data, so S is the stagger value of the bow. A bow always staggers when
  the magnitude is above 0. A spell projectile has no stagger value, so it never staggers by
  this rule; a spell staggers through its own effect.
- A bash on an NPC that winds up a blow gives the Large Recoil. Any other bash staggers with no
  roll, when its magnitude is above 0. A blocked bash gives the basher no recoil.
  and sneak attack messages are shown by the damage code, not here.
- [INFO] The critical and sneak attack messages are shown by the damage code, not here.
