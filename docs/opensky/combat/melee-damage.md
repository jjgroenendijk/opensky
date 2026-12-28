---
type: Subsystem
title: Melee damage and blocking
description: How OpenSky reads the block, sneak attack, and skill values the game gives no source for.
tags: [engine, combat, melee, damage, gmst, perks]
---

# Melee damage and blocking

The game's formulas are on [the Skyrim page](../../skyrim/combat/melee-damage.md).

## The block formula

The install's game settings are printed with `openskycli gmst combat`.

A blow is tested against the blocker's facing twice: once for its damage, and once for its stagger.
Both ask the same rule, so they cannot disagree. The guard itself, which an NPC reads to plan its
own attack, has no direction.

Block skill is the actor's `Block` actor value. An actor whose values cannot be read uses 15, the
starting value UESP gives.

## The strike

A strike holds the damage before armour as one running number, because each perk entry point takes
the number the terms before it made. A list of factors could not carry a perk that adds points. The
player's swing, an NPC's blow, a bash, and an arrow all go through the same steps. Only the number
they start from differs: an arrow brings the damage it left the bow with.

Working out a strike changes nothing in the world, because the test for a kill move asks for the
damage before the hit lands. The landed hit reports the skill use, the notices, and the statistics.

## Sneak attacks

Only the player sneak attacks, because the player has no detection state toward an NPC.

An arrow gives 30 / 12 = 2.5 Sneak experience.
