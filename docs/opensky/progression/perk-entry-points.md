---
type: Subsystem
title: Perk entry points
description: Where OpenSky's rule for a perk entry point is a reading of a source rather than a measured fact.
tags: [engine, perks, combat, magic, barter, stealth, crafting]
---

# Perk entry points

The entry points and the formulas that read them are on [the Skyrim
page](../../skyrim/progression/perk-entry-points.md).

## Readings

Rules that are a reading of the wiki, not a measured fact:

- The critical chance starts at the `Critical Chance` actor value, 0 without effects, as the
  wiki says. `CRDT` "% Mult" scales the chance. The damage starts at `CRDT` damage and is added
  after every factor, before the block, so tempering does not raise it. A bash is never a
  critical. The `CRDT` spell is not cast.
- Only the first passing select-spell effect at an entry point lands. Vanilla perks such as
  Warmaster and Paralyzing Strike share one condition, so with both owned only the higher
  priority one applies. This matches the known game limit that one combat-hit spell applies per
  hit, which no primary source states.

- `IsAttackType` compares the keyword's editor ID with the attack in progress. A power attack
  has `PowerAttackTypeStanding`, `PowerAttackTypeForward`, `PowerAttackTypeBack`, or
  `PowerAttackTypeSide` for either side, and a power bash `PowerAttackBash`.

That Fortify Smithing enters the same term is read from `PerkSkillBoosts`.

The stealth perks are the player's perks, evaluated once a frame with no observer bound. No vanilla
perk at these entry points tests the observer, so the result is the same as per pair.

OpenSky reads the value as a factor on the
cast's action sound, so 0 silences it, which is what the perk text says.
