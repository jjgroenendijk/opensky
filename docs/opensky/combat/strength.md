---
type: Subsystem
title: Combat strength and combat music
description: How OpenSky decides battle music, and the readings of its own.
tags: [engine, combat, music, ai]
---

# Combat strength and combat music

The game's rules are on [the Skyrim page](../../skyrim/combat/strength.md).

## In OpenSky

OpenSky decides battle music by these rules, with these readings of its own:

- The player detects an actor for the music check by OpenSky's own test, described in the
  [unverified combat values](unverified-values.md).
- An NPC readies a spell only to cast it in OpenSky. An NPC with no spell in hand counts the
  best attack spell it could cast as its readied spell.

`openskycli game state music` shows the decision under `threat`: `playerStrength`, the
`enemyStrength` total of the enemies the player detects, the `threatRatio`, the `fairFights`
count, whether music is `wanted`, and `musicOn`.
