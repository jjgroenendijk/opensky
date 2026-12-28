---
type: Game Behaviour
title: Hit frames
description: "What an attack does at each hit frame: which hand strikes, how many blows a dual or unarmed power attack lands, and the stamina each one costs."
tags: [engine, combat, melee, actors, gmst]
---

# Hit frames

The clip of an attack sends the event `HitFrame` at the moment of a blow. What an attack is, and its
stamina multiplier and flags, is on [attack data](attack-data.md).

## Blows

Each hit frame of an attack pays, looks for a target, and lands a full blow of its own, for the
player and for an NPC. The same target can be hit at every one. There is no minimum time between
them, and the combo window plays no part.

A hit frame strikes with one hand. The text after the event's name chooses it:

| Text | Hand |
| --- | --- |
| `Left` | Left |
| None, or any other | Right, or left for an attack with flag `0x8` |

A hand without a weapon strikes as a fist. But when the event says left, the left hand is empty, and
the right hand holds a two-handed weapon, a bow, or a crossbow, then the right weapon strikes.

| Attack | Hit frames in the human clips |
| --- | --- |
| `attackStartDualWield` | Left and right, both at 0.636 s |
| `attackPowerStartDualWield` | Left at 0.433 s, right at 0.767 s, left at 1.233 s |
| `attackPowerStartH2HCombo` | The right fist at 0.503, 1.001, and 1.461 s |

## Stamina

| Attack | Cost |
| --- | --- |
| Normal | 0 |
| Bash | `fStaminaBashBase` (35) times the stamina multiplier |
| Power bash | `fStaminaPowerBashBase` (55) times the stamina multiplier |
| Power attack | `(weight * fStaminaAttackWeaponMult + fStaminaAttackWeaponBase) * fPowerAttackStaminaPenalty`, then the power attack stamina entry point, then times the stamina multiplier |

`weight` is the weight of the right-hand weapon, also for a left-hand strike, or 1 with no weapon. The
entry point uses the right-hand weapon too. Every cost is paid at the hit frame, not when the swing
starts, whether the swing hits or misses. An attack with several hit frames pays at each one. It
starts only with Stamina above 0; its later frames have no such test.

Example: a power attack with a 10-weight sword costs `(10 * 1 + 20) * 2 = 60` before perks. A dual
power attack has a stamina multiplier of 0.5 and three hit frames, so it costs 30 at each and 90 in
all. A three-hit unarmed combo costs 42 at each and 126 in all.

Stamina stops at 0. The payment starts the usual [pause](../progression/actor-value-store.md#regeneration)
of `fDamagedStaminaRegenDelay`. When it leaves Stamina at 0, a second delay is worked out:

```text
delay = min((cost - Stamina before the payment) / Stamina regained per second, 5)
```

The longer of the two counts. When the cost is exactly the Stamina that was left, the delay is 0 and
the pause ends at once. The 5 seconds are a program default. The regained Stamina counts the
maximum, the rate, the rate multiplier, and the lower rate in combat. It is the same for the player
and an NPC.

Example: a maximum of 100 at 5 % a second in combat gives 1.75 a second. A cost of 60 with 55 left
waits `5 / 1.75 = 2.86` seconds. With 45 left it would be 8.57, so it waits 5.
