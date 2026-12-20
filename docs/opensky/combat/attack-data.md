---
type: Subsystem
title: Attack data
description: "What OpenSky builds of the attack data rules: the AI pick, the hit cone at contact, stamina, stagger, the knockdown push, and the attack events of an NPC."
tags: [engine, combat, melee, actors, gmst]
---

# Attack data

The game's rules are on [the Skyrim page](../../skyrim/combat/attack-data.md).

OpenSky builds the AI's pick, the hit cone at contact, the attack's stamina and stagger, and the
knockdown push.

`openskycli game state assist` lists each NPC's picked attack under `attackPicks`.

## Attack events

In OpenSky an NPC with a running graph gets its picked entry's event; one whose graph does not
take it plays the attack clip. The pick takes the entries of the hand the combat machine chose,
and of those only the ones whose event has clip data in the project for the actor's hand types.
The left hand's type is its weapon's, else a shield's, else unarmed. Before the project's clip
data loads, every entry of the hand passes.
