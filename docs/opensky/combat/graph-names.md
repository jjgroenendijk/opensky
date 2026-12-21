---
type: Subsystem
title: Combat graph names and hand types
description: How OpenSky raises the combat behavior graph events, orders them with the hand type variables, and reads the hand types from the equipped set.
tags: [engine, combat, behavior-graph, hkx, weapons]
---

# Combat graph names and hand types

The names and the hand type encoding are on [the Skyrim page](../../skyrim/combat/graph-names.md).

## Events and variables

OpenSky raises both `weaponDraw` and the equip event, in that order.

When the right hand changes type while drawn, OpenSky sheathes the old hand first, then draws the
new one once the sheathe ends.

Variables are written before events are raised. So a frame that equips a sword and draws it must
write the number first.

## Hand types

One conversion function is the only place the `WEAP` `DNAM` type and the graph's hand type meet.

## The left hand

OpenSky reads the left hand from the equipped set. It reads 10 for any equipped `ARMO` that takes
the left hand or sits on biped slot 39, and 11 for a carried `LIGH` in the left hand. A weapon in
the hand wins over both.

The player and an NPC share this rule. A torch leaves the block button to the guard, as an empty
hand does.

## Commands

- `openskycli hkx ... --raise` on `0_master.hkx` shows which events a state accepts.
