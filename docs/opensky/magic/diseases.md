---
type: Subsystem
title: Diseases
description: Where OpenSky rolls a disease for a creature's hit and how it lists the player's diseases.
tags: [engine, magic, combat, actor-values]
---

# Diseases

The game's rules are on [the Skyrim page](../../skyrim/magic/diseases.md).

OpenSky rolls the disease on an NPC's landed melee blow, blocked or not, and on
`DoCombatSpellApply`. The disease of a blow is the `ATKD` spell of the attack that landed: the one
the attack pick started, or `attackStart` when the pick started none. A miss rolls nothing.
`openskycli game state player` lists the player's `diseases` by name.
