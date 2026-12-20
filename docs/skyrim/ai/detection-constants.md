---
type: Game Behaviour
title: Detection constants
description: Every game setting in the detection formula - values from the load order and defaults the executable supplies.
tags: [game, ai, perception, detection, stealth, gmst]
---

# Detection constants

The formula that uses these is on the [detection](detection.md) page.

## Settings from the load order

Values on the local install:

| Editor ID | Value | Meaning |
| --- | --- | --- |
| `fSneakBaseValue` | -15 | Where every detection value starts |
| `fSneakMaxDistance` | 2500 | Range over which both senses fade |
| `fSneakExteriorDistanceMult` | 2.1 | Range multiplier outdoors |
| `fSneakSoundsMult` | 1 | Scales the whole sound term |
| `fSneakSoundLosMult` | 0.3 | Scales the sound term through a wall |
| `fSneakRunningMult` | 2 | How much louder running is than walking |
| `fSneakActionMult` | 2 | Scales an action sound |
| `fSneakSkillMult` | 0.5 | Turns a skill level into a skill factor |
| `fSneakPerceptionSkillMin` | 0 | Noticer skill at skill 0 |
| `fSneakPerceptionSkillMax` | 100 | Noticer skill at skill 100 |
| `iSoundLevelSilent` | 10 | Action sound of a silent weapon or spell |
| `iSoundLevelNormal` | 50 | Action sound at the normal level |
| `iSoundLevelLoud` | 100 | Action sound at the loud level |
| `iSoundLevelVeryLoud` | 200 | Action sound at the very loud level |
| `fSneakLightMult` | 0.33 | Scales the light term |
| `fSneakLightExteriorMult` | 0.5 | Scales the light level outdoors, in place of `fSneakLightMult` |
| `fDetectionSneakLightMod` | 15 | Added to the scaled light level |
| `iLightLevelInteriorMod` | 25 | Taken off an interior light level |
| `iLightLevelMax` | 300 | Cap on the light level |
| `fSneakLightMoveMult` | 0.01 | Visual term bonus for a moving target |
| `fSneakLightRunMult` | 0.2 | Visual term bonus for a running target |
| `fSneakAlertMod` | 0 | Noticer skill weight of an observer in combat |
| `fSneakSleepBonus` | 0 | Scales the sound a sleeping observer hears |
| `fSneakCombatMod` | -0.4 | Noticer skill weight of an observer fighting someone else |
| `fSneakSleepMod` | 0 | Noticer skill weight of a sleeping observer |
| `fPlayerDetectionSneakBase` | 10 | Base of the player's sneaker skill |
| `fPlayerDetectionSneakMult` | 0.4 | Skill weight of the player's sneaker skill |
| `fSneakFlyingDistanceMult` | 3 | Range multiplier of a flying observer |
| `fSneakAmbushTargetMod` | 2.5 | Noticer skill weight of an ambush observer for its target |
| `fSneakAmbushNonTargetMod` | 0 | The same weight for any other target |

The values above are the effective values on the local install. `Skyrim.esm` does not set
`fSneakLightMoveMult`, `fSneakLightRunMult`, `fSneakCombatMod`, `fSneakAmbushTargetMod`,
`iSoundLevelNormal`, `iSoundLevelLoud`, or `iSoundLevelVeryLoud`; the executable's defaults of
0.01, 0.2, -0.4, 2.5, 50, 100 and 200 apply. A plugin that sets one wins. `Skyrim.esm` sets
`fSneakAmbushNonTargetMod` to 0; the executable's default is -0.25.

UESP names three more as game settings: `fSneakDistanceAttenuationExponent`,
`fSneakEquippedWeightBase`, and `fSneakEquippedWeightMult`. The executable defines them with
defaults 2, 12 and 0.5. `Skyrim.esm` has no records with those editor IDs, so those defaults
apply.

`Skyrim.esm` holds a game setting for the silent sound level only. The other three levels use
the executable's defaults ([detection events](detection-events.md#sound-levels)).

## Executable defaults

| Meaning | Value |
| --- | --- |
| Attenuation exponent | 2 |
| Equipped-weight noise base | 12 |
| Equipped-weight noise coefficient | 0.5 |
| View cone | 190 degrees total, 95 degrees each side |
| Line-of-sight range shrink start angle | 60 degrees |
| Line-of-sight range multiplier directly behind, indoors | 0.75 |
| Line-of-sight range multiplier directly behind, outdoors | 0.5 |
| Combat non-target range multiplier | 0.75 |
| Night Eye light multiplier | 3 |
| Light move multiplier | 0.01 |
| Light run multiplier | 0.2 |
| Noticer weight when fighting another | -0.4 |
| Ambush target weight | 2.5 |
| Ambush non-target weight | -0.25 default; `Skyrim.esm` sets 0 |
| Interior light offset | 50 default; `Skyrim.esm` sets `iLightLevelInteriorMod` to 25 |
| Exterior light offset | 0 |
| Size multipliers, small to very large | 0.5, 1, 1.5, 2 |
| Large-actor size multiplier | 1 |
| Light refresh, player | 0.5 s |
| Light refresh, other actor | 2 s |
| Detection update, normal | 1 to 2 s |
| Detection update, complex | 2.5 to 5 s |
| Detection state expiry | 30 s |
