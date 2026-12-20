---
type: Game Behaviour
title: Detection constants
description: Every game setting in the detection formula, read from the load order.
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

`Skyrim.esm` does not set `fSneakLightMoveMult`, `fSneakLightRunMult`, `fSneakCombatMod`,
`fSneakAmbushTargetMod`, `iSoundLevelNormal`, `iSoundLevelLoud`, or `iSoundLevelVeryLoud`, so the
game's own default applies. A plugin that sets one wins. The default comes from the CK wiki.

UESP names three more as game settings: `fSneakDistanceAttenuationExponent`,
`fSneakEquippedWeightBase`, and `fSneakEquippedWeightMult`. The install has no settings with
those editor IDs.

`Skyrim.esm` holds a game setting for the silent sound level only. The other three levels use
the game's own defaults ([detection events](detection-events.md#sound-levels)).
