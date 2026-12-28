---
type: Game Behaviour
title: Actor value store
description: "How the game changes actor values at runtime: starting values, the Papyrus writes, regeneration, and stamina use."
tags: [engine, actors, gameplay, stats, runtime-state, hud, papyrus]
---

# Actor value store

The baselines are on [actor values](actor-values.md). This page covers what a session does to them.

## Starting values

The race gives the player's starting health, magicka, and stamina, and the `Player` record's
(`00000007`) `ACBS` offsets add to them. Read from the install: every playable vanilla race gives
50/50/50 and the offsets are +50 each, so the player starts at 100/100/100.

## Modifier slots

The slot names are the scripting API's own:
"While GetActorValue returns the current value, SetActorValue sets the base value ... Any modifiers
are left intact." (<https://ck.uesp.net/wiki/SetActorValue_-_Actor>)

A write that moves a primary's maximum moves the current value by the same amount. That is
documented: "ModActorValue is distinct from DamageActorValue because it adjusts the maximum value
for the AV, while DamageActorValue or RestoreActorValue only adjust the current value. For example,
if an actor has 100 Health, ModActorValue by -10 will lower the health total to 90/90, whereas
DamageActorValue by 10 will result in 90/100 Health."
(<https://ck.uesp.net/wiki/ModActorValue_-_Actor>)

## Writing from Papyrus

| Native | Writes | Quoted behavior |
| --- | --- | --- |
| `SetActorValue` | The base offset | "Sets the base value ... Any modifiers are left intact." |
| `ModActorValue` | The permanent modifier | "adjusts the maximum value for the AV" |
| `ForceActorValue` | The permanent modifier | Forces the current value to the number asked for |

The `ForceActorValue` example pins the whole model: "If an actor has a base health of 125 and you
force their health to 0, then the permanent modifier will be set to -125, and their current health
will become 0. If you then set the base health to 150, they will still have a permanent modifier of
-125, so their current health will instantly become 25 (150 - 125)."

(<https://ck.uesp.net/wiki/ForceActorValue_-_Actor>)

## Regeneration

The rates come from `RACE` `DATA`: "Health Regen: The percentage of total Health that is regenerated
each second" (<https://ck.uesp.net/wiki/Race>). So one step adds `maximum * percent / 100 * step`.
Three game settings slow it in combat (values from `Skyrim.esm`):

| Setting | Value | Effect |
| --- | --- | --- |
| `fCombatHealthRegenRateMult` | 0 | NPC health in combat. "Most NPCs do not regenerate health during combat" |
| `fCombatMagickaRegenRateMult` | 0.33 | 3% a second becomes 0.99% (UESP "Skyrim:Magicka") |
| `fCombatStaminaRegenRateMult` | 0.35 | 5% a second becomes 1.75% (UESP "Skyrim:Stamina") |

An actor whose race sets `DATA` flag `0x80000` skips the health multiplier and regenerates health at
the full rate in combat. Trolls and the werewolf set it ([actors](../formats/actors.md)).

The player's health uses its `Combat Health Regen Multiply` actor value instead, which UESP gives
as 0.7: "0.70% of your maximum health each second outside of combat and 0.49% during combat"
("Skyrim:Health").

Damage pauses the damaged value: `fDamagedHealthRegenDelay`, `fDamagedMagickaRegenDelay`, and
`fDamagedStaminaRegenDelay` (0.5 s each), and `fDamagedAVRegenDelay` (1 s) when one of them is
missing. An attack that empties Stamina can set a [longer
pause](../combat/attack-data.md#stamina). Casting stops magicka ([spellcasting](../magic/spellcasting.md)).

## Stamina use

UESP "Skyrim:Stamina" gives the costs.

```text
sprint, per second = fSprintStaminaDrainMult * (fSprintStaminaWeightBase
                     + wornWeight * fSprintStaminaWeightMult)
block              = fStaminaBlockBase + fStaminaBlockDmgMult * blocked * damageBeforeArmour
                     + 5 * stagger
```

With the vanilla 7, 1, and 0.02, a sprint costs 7 a second plus 2% for each unit of worn
weight. Worn weight is the summed weight of every equipped item. A sprint costs nothing while the
player stands still. When the bar is empty, the sprint key runs instead; it sprints again once
regeneration refills the bar. Each drain is damage, so it also starts the pause after damage
above.

A blocked hit costs the blocker stamina, for the player and for an NPC, melee or arrow. It costs
nothing when the blocked fraction or the blocker's stamina is 0. `blocked` is the [blocked
fraction](../combat/melee-damage.md#the-block-formula). `damageBeforeArmour` holds every term of the
hit up to the kill move factor and `AttackDamageMult`. `stagger` is the hit's [stagger
strength](../combat/hit-reactions.md#stagger-magnitude), and 5 is a value of the program.

Example: with the install's 0 and 0.25, a hit of 20 with no stagger and a blocked fraction of 0.5
costs `0.25 * 0.5 * 20 = 2.5`.
