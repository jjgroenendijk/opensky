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

OpenSky reads `fBlockAmountWeaponMult` from its name: it multiplies the weapon branch only. At 1 it
changes nothing.

Block skill is the actor's `Block` actor value. An actor whose values cannot be read uses 15, the
starting value UESP gives.

### Two bonus terms

They are separate because they act on opposite sides. One term would let the target's ring change
the attacker's damage. The attacker's term applies after the blocked fraction, because the block
formula scales on the base `WEAP` damage, not the enchanted damage. So a fortified attacker deals
more through a block, without the block growing to match.

## Skill, sneak attacks and armour

OpenSky reads `fCombatSneakAttackBonusMult` as a percent scale on the same product. Only the player
sneak attacks, because the player has no detection state toward an NPC.

An arrow gives 30 / 12 = 2.5 Sneak experience.
