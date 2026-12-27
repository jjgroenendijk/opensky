---
type: Game Behaviour
title: Difficulty and damage
description: Which losses of Health the difficulty level multiplies, and which of its two settings counts.
---

# Difficulty and damage

Each difficulty level has two multipliers for damage. The victim alone decides which one counts:

- The player loses `Health` times `fDiffMultHPToPC` of the level.
- Every other actor loses `Health` times `fDiffMultHPByPC` of the level, whoever hurts it. So on a
  hard level two NPCs also hurt each other less, and a follower takes less from an enemy.

The setting names end in the level: `VE`, `E`, `N`, `H`, `VH`, and `L`. Only `Health` is multiplied,
never `Magicka` or `Stamina`. Damage the player does to the own body counts as damage to the player.

| Loss of `Health` | Multiplied |
| --- | --- |
| Melee blow, bash, arrow, bolt | Yes |
| Blow of an explosion, a trap, or a moving object | Yes |
| Reflected melee damage | Yes, by the actor that receives it |
| Harmful magic effect, at once or over time | Yes, in every frame |
| Poison, on a blade or drunk | Yes |
| Drowning and damaging water | Yes |
| Landing after a fall | Only by a multiplier below 1 |
| Getting up after a fall as a ragdoll | Yes |
| Magic effect with the Recover flag | No |
| Script `DamageActorValue` | No |

Armour, block, and resistance come first, and the multiplier after them. Stagger and reflection use
the number before the multiplier. An effect that runs reads the level in every frame, so a new level
changes it at once.

Example: with a "to player" multiplier of 3, a fall that costs 40 still costs 40, and a fire that
costs 8 in a second costs 24. With a multiplier of 0.5 the fall costs 20.
