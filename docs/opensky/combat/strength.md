---
type: Subsystem
title: Combat strength and combat music
description: How OpenSky decides battle music, and the readings of its own.
tags: [engine, combat, music, ai]
---

# Combat strength and combat music

The game's rules are on [the Skyrim page](../../skyrim/combat/strength.md).

## In OpenSky

OpenSky decides battle music by these rules, over the [combat groups](groups.md). A fighter's best
attack is the one its last [equipment choice](../../skyrim/combat/equipment.md#scores) scored
highest.

`openskycli game state music` shows the decision under `threat`: `playerStrength`, the
`enemyStrength` total of the enemies the player detects, the `threatRatio`, the `fairFights`
count, whether music is `wanted`, and `musicOn`.
