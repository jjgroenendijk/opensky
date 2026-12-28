---
type: Game Behaviour
title: Diseases
description: How a creature's hit gives an actor a disease in the game - the race attack spell, the DiseaseResist roll, the notice, how long it lasts, what cures it, and addictions.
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
5. The spell is cast on the target. This works on any actor, not only the player. A target with a
   live effect of that disease is skipped, and the cast fails. A live effect is one that nothing
   has dispelled yet. It counts too when its conditions fail or when it waits to start.
6. If an effect landed and the target is the player, the notice shows as a HUD notification:
   the game setting `sContractedDisease` ("You have contracted"), a space, the spell's `FULL`
   name, and a full stop. For example: "You have contracted Ataxia." The "Diseases Contracted"
   statistic goes up by one.

The hit only puts the effects on the actor. The disease does not go into the spell list, so
`HasSpell` stays false. The spell list is not tested either. An actor whose list has the disease,
but who has no live effect of it, can contract it.

So `DiseaseResist` 100 or more never contracts, and a negative value always does.

Example: a player with 50 `DiseaseResist` is bitten by a skeever. The chance is
50%, so about every second bite gives Ataxia, if no effect of Ataxia is live on the player.

```mermaid
flowchart TD
    H[Hit with an attack spell] --> T{Spell type Disease?}
    T -- no --> X[Normal attack spell]
    T -- yes --> R["chance = 100 − min(DiseaseResist, 100)"]
    R --> Roll{chance above a roll in 0 to 100?}
    Roll -- no --> N[Nothing happens]
    Roll -- yes --> C{Live effect of it on the target?}
    C -- yes --> N
    C -- no --> Cast[Cast the disease on the target]
    Cast --> P{Target is the player?}
    P -- no --> Done[Done]
    P -- yes --> Notice[Notice with the disease name,<br/>Diseases Contracted + 1]
```

A blocked hit still rolls. The spell is applied after both the blocked and the unblocked result,
and nothing tests the block.

## Which sources show the notice

| Source | Roll | Notice | `INFC` story event |
| --- | --- | --- | --- |
| A creature's melee hit that carries the attack spell | yes | yes | no |
| `Actor.DoCombatSpellApply` with a disease spell | yes | yes | no |
| A miss that applies the spell with no target | no | no | no |
| `Actor.AddSpell` | no | no | when no effect of it was live and one landed |
| A spell or projectile delivered as usual | no | no | no |

`DoCombatSpellApply` also takes abilities and ordinary spells, with no disease roll
([the native](../scripting/papyrus-spell-natives.md#docombatspellapply)).

A script that adds a disease with `AddSpell` shows no contracted notice. The chance uses two
built-in game settings, a base of 0 and a factor of 1.0, as `base + factor × (100 − resist)`;
`Skyrim.esm` does not change them, so the formula above holds.

## How long it lasts

The effects of a disease, an ability, or an addiction never end by time. The game ignores the
duration in the effect entry. Example: both entries of `DiseaseRockjoint` have duration 0, and they
stay. Resistance does not change their magnitude.

An entry whose own conditions fail at the start is added too, but it is inactive. It is tested again
at a fixed interval, and it can start, stop, and start again. An effect whose `MGEF` conditions fail
at the cast, or that is fully resisted, is never added.

The effects end through:

- a cure, `DispelSpell`, or `RemoveSpell`;
- death, unless the `MGEF` has the No Death Dispel flag;
- an NPC that drops to one of the two lowest activity levels.

## What cures it

The Cure Disease archetype ends every live effect whose source spell has the type Disease. It does
not matter where the disease came from: a hit, `AddSpell`, the actor's record, or the race. The
actor can contract the same disease again at once.

| Way to lose the disease | Effects end | Leaves the spell list | `CURE` story event |
| --- | --- | --- | --- |
| Cure Disease effect | all diseases | no | no |
| `DispelSpell` | that spell | no | no |
| `RemoveSpell` | that spell | when it was added | yes, also when the actor did not have it |

## Addictions

An addiction is a spell of the type Addiction, which a consumed item can give. It works as a disease
does: only its effects are put on the actor, only live effects are tested, and it never ends by
time. The differences:

- The item has an addiction and a chance. Perks can change the chance. The game rolls a whole number
  from 0 to 99 and compares it with chance × 100. `DiseaseResist` plays no part, and
  `DoCombatSpellApply` with an addiction has no roll.
- The Cure Addiction archetype ends every live effect whose source spell has the type Addiction.
- No story event is sent.
- An addiction remembers its item. While the actor is addicted, the item's costliest effect is not
  added again, and the addiction's effects are inactive while that effect of the item runs.
