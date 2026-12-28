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

Each of Health, Magicka, and Stamina has a rate value (`HealRate`, `MagickaRate`, `StaminaRate`) and
a multiplier value (`HealRateMult`, `MagickaRateMult`, `StaminaRateMult`). The gain in one second is
worked out in this order, for the player and for an NPC:

1. `maximum * rate / 100`, or 0 when the rate is 0 or less.
2. In combat, times the combat multiplier below.
3. Health only: the perk entry point `Modify Recovered Health`.
4. Times `RateMult / 100`. A total of 0 or less gains nothing; it never drains.
5. Health only: plus 5 for an essential or protected NPC that is not in combat.

- The base of a rate is the race's `RACE` `DATA` number: "Health Regen: The percentage of total Health
  that is regenerated each second" (<https://ck.uesp.net/wiki/Race>). A modifier adds percentage
  points, so `HealRate` 0.7 with +1 is 1.7 % a second.
- The base `HealRate` of an NPC is 0 when its race is playable and the NPC is neither essential nor
  protected. Such an NPC regains no health by itself, also outside combat. Creatures use their race.
- The base of a multiplier value is 100. A modifier of +50 gives 1.5 times.
- The maximum is the base value and the permanent modifier. The temporary modifier does not count,
  with one exception: for the player, an ability, a worn constant enchantment, and a potion or food
  that fortifies the value do count. The bar still fills to the whole maximum.

| Value | Combat multiplier |
| --- | --- |
| Health | The actor value `CombatHealthRegenMult`. Its base is 0, so an NPC regains nothing in combat. The player's ability `PCHealRateCombat` gives 0.7 |
| Magicka | `fCombatMagickaRegenRateMult` (0.33): 3% a second becomes 0.99% (UESP "Skyrim:Magicka") |
| Stamina | `fCombatStaminaRegenRateMult` (0.35): 5% a second becomes 1.75% (UESP "Skyrim:Stamina") |

`fCombatHealthRegenRateMult` has no effect. An actor whose race sets `DATA` flag `0x80000` skips the
health multiplier and regenerates health at the full rate in combat. Trolls and the werewolf set it
([actors](../formats/actors.md)).

Examples:

- A Nord player with 100 Health, `HealRate` 0.7, and `HealRateMult` 150 gains `100 * 0.007 * 1.5 =
  1.05` a second, and in combat `100 * 0.007 * 0.7 * 1.5 = 0.735`.
- An NPC with 200 Magicka and a rate of 3 gains `200 * 0.03 * 0.33 = 1.98` a second in combat.
- An essential Nord NPC with 100 Health gains `0.7 + 5 = 5.7` a second out of combat.

### States

| State | Effect |
| --- | --- |
| Dead or dying | Nothing regenerates |
| Down in bleedout | Health uses the [refill rate](../physics/ragdoll.md) |
| Sprinting | No stamina. The rider of a sprinting horse still gains; the horse does not |
| The player zooms a bow | No stamina |
| Casting | No magicka for the player. For an NPC when `bRegenNPCMagickaDuringCast` is false. The magicka pause does not run down either ([spellcasting](../magic/spellcasting.md)) |

Paralysis, blocking, attacking, and swimming change nothing, and god mode refuses only losses.

### Pauses

Any drop of the current value pauses its regeneration: a hit, a cost, sprinting, poison, a script,
and the end of a Fortify effect.

| Value | Pause |
| --- | --- |
| Health | `fDamagedHealthRegenDelay` (0.5 s), but none while `CombatHealthRegenMult` is not 0. So the player has none |
| Magicka | `fDamagedMagickaRegenDelay` (0.5 s) |
| Stamina | `fDamagedStaminaRegenDelay` (0.5 s) |

A new pause counts only when it is longer than the time left, and none is longer than 5 seconds. A
pause of exactly 0 ends a running one. An attack that empties Stamina can set a [longer
pause](../combat/hit-frames.md#stamina). When an NPC's fight ends, its health waits 0.5 seconds.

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
regeneration refills the bar. Each drain is damage, so it also starts the [pause](#pauses), and
stamina does not regenerate at all during a sprint.

A blocked hit costs the blocker stamina, for the player and for an NPC, melee or arrow. It costs
nothing when the blocked fraction or the blocker's stamina is 0. `blocked` is the [blocked
fraction](../combat/melee-damage.md#the-block-formula). `damageBeforeArmour` holds every term of the
hit up to the kill move factor and `AttackDamageMult`. `stagger` is the hit's [stagger
strength](../combat/hit-reactions.md#stagger-magnitude), and 5 is a value of the program.

Example: with the install's 0 and 0.25, a hit of 20 with no stagger and a blocked fraction of 0.5
costs `0.25 * 0.5 * 20 = 2.5`.
