---
type: Subsystem
title: Combat blocking and bashing
description: How OpenSky's combat machine blocks and bashes, and which values it chose.
tags: [engine, combat, melee, ai]
---

# Combat blocking and bashing

The game's rules are on [the Skyrim page](../../skyrim/combat/blocking.md).

## In OpenSky

Every actor runs the block loop and bashes as described on the Skyrim page. One without its own
combat style uses the [default style](combat-style.md#actors).

- A missing `CSME` bash value reads as 1.
- A bash with a weapon plays `1hm_blockbash.hkx`, and a bash with a shield plays
  `shd_blockbash.hkx`, whatever the weapon type and the power flag. A rig without the clip plays
  the plain attack clip.

These values are OpenSky's ([unverified combat values](unverified-values.md)).
`openskycli game state assist` lists each fighter's guard and bashes under `guards`.
