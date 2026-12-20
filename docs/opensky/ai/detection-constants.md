---
type: Subsystem
title: Detection constants
description: Every constant in the detection formula with its source - OpenSky's own values and the inputs fixed at a neutral value.
tags: [engine, ai, perception, detection, stealth, gmst]
---

# Detection constants

The game settings the formula reads are on [the Skyrim
page](../../skyrim/ai/detection-constants.md). The formula that uses these is on the [perception and
detection](detection.md) page.

## Settings from the load order

`openskycli gmst detection` prints each value with its source: a plugin name, or `CK wiki default`
for a game default.

## OpenSky's own constants

Vanilla keeps these in AI code that no record describes. There is no game setting for a view
cone, how loud a crouching target is, how fast a guard decides, or how long it takes to forget.

| Name | Value | Meaning |
| --- | --- | --- |
| `distanceAttenuationExponent` | 2 | The attenuation exponent |
| `equippedWeightBase` | 12 | Noise with nothing equipped |
| `equippedWeightMult` | 0.5 | Noise per point of equipped weight |
| `sneakMovementMult` | 0.75 | Movement noise while crouched |
| `sprintMovementMult` | 3 | Movement noise while sprinting |
| `viewConeHalfAngleDegrees` | 95 | Half the view cone angle |
| `fullLightLuminance` | 1 | Light luminance that reads as light level 100 |
| `fullDetectionValue` | 25 | Value at which the level climbs at full speed |
| `gainPerSecond` | 100 | Level gained per second at full speed |
| `decayPerSecond` | 20 | Level lost per second when nothing is noticed |
| `suspiciousLevel` | 25 | Level at which the observer has a place to check |
| `detectedLevel` | 100 | Level at which the observer has the target |

When a secondary source and the shipped game disagree, the game wins, so the three UESP settings
stay OpenSky constants.

## Inputs

| Input | Source |
| --- | --- |
| Both skill levels | The `Sneak` actor value of the observer and of the target |
| Muffle | The target's `Movement Noise Mult` actor value |
| Invisibility | The target's `Invisibility` actor value, above zero |
| Blindness | The observer's `Blindness` actor value |
| Fighting another | The observer's combat target is not the judged target |
| Sleeping | The observer runs a sleep package |
| Armour weight | The sum of the `ARMO` weights the target has equipped |
| Action sound | The swing's `WEAP` `VNAM`, or the cast's first `MGEF` casting sound level |
| Light level | The scene light at the target ([light level](detection.md#light-level)) |

Only the player is a target, so only the player's inputs are sampled.

## Commands

- `openskycli gmst list fsneak` lists the stealth settings, and `openskycli gmst list` lists any
  other group.
