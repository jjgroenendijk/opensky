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

The attenuation exponent, the weight base, and the weight multiplier of the movement noise are such
defaults: no record in the vanilla masters sets them, but a plugin can.

## Constants

| Name | Value | Meaning |
| --- | --- | --- |
| `viewConeHalfAngleDegrees` | 95 | Half the view cone angle; the game's cone is 190 degrees in total |
| `fullLightLuminance` | 1 | Light luminance that reads as light level 100 |

## OpenSky's own constants

These values come from OpenSky's detection model, not from a game setting. The game has no per-pair
awareness meter; it recomputes an integer detection value and uses the combat stealth pool
([detection](../../skyrim/ai/detection.md#detection-state)).

| Name | Value | Meaning |
| --- | --- | --- |
| `fullDetectionValue` | 25 | Value at which the level climbs at full speed |
| `gainPerSecond` | 100 | Level gained per second at full speed |
| `decayPerSecond` | 20 | Level lost per second when nothing is noticed |
| `suspiciousLevel` | 25 | Level at which the observer has a place to check |
| `detectedLevel` | 100 | Level at which the observer has the target |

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
| Moving | The target's speed is at least 5 units per second |
| Running | The target's speed reaches the walk/run blend the jog interpolation sets; sprinting counts as running |
| Light level | The scene light at the target ([light level](detection.md#light-level)) |

Only the player is a target, so only the player's inputs are sampled.

## Commands

- `openskycli gmst list fsneak` lists the stealth settings, and `openskycli gmst list` lists any
  other group.
