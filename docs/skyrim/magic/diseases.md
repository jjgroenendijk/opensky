---
type: Game Behaviour
title: Diseases
description: How a creature's hit gives an actor a disease in the game - the race attack spell, the DiseaseResist roll, and the notice the player sees.
tags: [game, magic, combat, actor-values]
---

# Diseases

Some creatures carry a disease. Their hits can give it to the target. The player then sees a
notice with the disease's name.

## Which creatures carry one

The disease is the attack spell in the attacker's attack data, from its race or its own record.
The hit carries it. In the race, this is the `ATKD` attack data. The spell's type is Disease.
Examples from `Skyrim.esm`:

| Race | Disease |
| --- | --- |
| `WolfRace`, `FoxRace` | `DiseaseRockjoint` |
| `SkeeverRace` | `DiseaseAtaxia` |
| `SabreCatRace` | `DiseaseWitbane` |
| `ChaurusRace` | `DiseaseRattles` |
| The bear races | `DiseaseBoneBreakFever` |
| `HagravenRace` | `DiseaseBrainRot` |

## Contracting it

This runs on every hit that carries an attack spell. It needs an attacker and a loaded body on
the target. A swing that finds no actor gives no disease.

1. The spell must be of the Disease type.
2. resist = the target's `DiseaseResist`, cut to a whole number, or 100 with no actor target.
3. chance = 100 − min(resist, 100), in percent.
4. A roll from 0 up to 100. The disease is contracted only when chance is above the roll. Else
   nothing happens, and no notice shows.
5. The spell is cast on the target. This works on any actor, not only the player. A target that
   already has the spell is skipped, and the cast fails.
6. If the cast worked and the target is the player, the notice shows as a HUD notification:
   the game setting `sContractedDisease` ("You have contracted"), a space, the spell's `FULL`
   name, and a full stop. For example: "You have contracted Ataxia." The "Diseases Contracted"
   statistic goes up by one.

So `DiseaseResist` 100 or more never contracts, and a negative value always does.

Example: a player with 50 `DiseaseResist` is bitten by a skeever. The chance is
50%, so about every second bite gives Ataxia, if the player does not have it already.

```mermaid
flowchart TD
    H[Hit with an attack spell] --> T{Spell type Disease?}
    T -- no --> X[Normal attack spell]
    T -- yes --> R["chance = 100 − min(DiseaseResist, 100)"]
    R --> Roll{chance above a roll in 0 to 100?}
    Roll -- no --> N[Nothing happens]
    Roll -- yes --> C{Target already has it?}
    C -- yes --> N
    C -- no --> Cast[Cast the disease on the target]
    Cast --> P{Target is the player?}
    P -- no --> Done[Done]
    P -- yes --> Notice[Notice with the disease name,<br/>Diseases Contracted + 1]
```

A blocked hit still rolls. The spell is applied after both the blocked and the unblocked result,
and nothing tests the block.

## Which sources show the notice

| Source | Roll | Notice |
| --- | --- | --- |
| A creature's melee hit that carries the attack spell | yes | yes |
| `Actor.DoCombatSpellApply` with a disease spell | yes | yes |
| A miss that applies the spell with no target | no | no |
| `Actor.AddSpell`, or a spell or projectile delivered as usual | no | no |

`DoCombatSpellApply` also takes abilities and ordinary spells, with no disease roll
([the native](../scripting/papyrus-spell-natives.md#docombatspellapply)).

A script that adds a disease with `AddSpell` shows no contracted notice. The chance uses two
built-in game settings, a base of 0 and a factor of 1.0, as `base + factor × (100 − resist)`;
`Skyrim.esm` does not change them, so the formula above holds.
