// The reporting half of `DetectionSettings`. One ordered table, so
// `openskycli gmst detection` and the readout show the same rows in the same order.

import Foundation
public import OpenSkyPhysics

nonisolated extension DetectionSettings {
    /// Every setting paired with the name it is addressed by: first the settings
    /// `Skyrim.esm` sets, then those it leaves at the engine default, then OpenSky's own.
    public var report: [(editorID: String, setting: MovementSetting)] {
        [
            ("fSneakBaseValue", sneakBaseValue),
            ("fSneakMaxDistance", maxDistance),
            ("fSneakExteriorDistanceMult", exteriorDistanceMult),
            ("fSneakSoundsMult", soundsMult),
            ("fSneakSoundLosMult", soundLosMult),
            ("fSneakRunningMult", runningMult),
            ("fSneakActionMult", actionMult),
            ("fSneakSkillMult", skillMult),
            ("fSneakPerceptionSkillMin", perceptionSkillMin),
            ("fSneakPerceptionSkillMax", perceptionSkillMax),
            ("iSoundLevelSilent", silentActionSound),
            ("fSkillUsageSneakPerSecond", skillUsePerSecond),
            ("fSneakLightMult", lightMult),
            ("fSneakLightExteriorMult", lightExteriorMult),
            ("fDetectionSneakLightMod", lightMod),
            ("iLightLevelInteriorMod", lightLevelInteriorMod),
            ("iLightLevelMax", lightLevelMax),
            ("fSneakAlertMod", alertMod),
            ("fSneakSleepBonus", sleepBonus),
            ("fSneakSleepMod", sleepMod),
            ("fPlayerDetectionSneakBase", playerSneakBase),
            ("fPlayerDetectionSneakMult", playerSneakMult),
            ("fSneakFlyingDistanceMult", flyingDistanceMult),
            ("fSneakAmbushNonTargetMod", ambushNonTargetMod),
            ("fSneakLightMoveMult", lightMoveMult),
            ("fSneakLightRunMult", lightRunMult),
            ("fSneakCombatMod", combatMod),
            ("fSneakAmbushTargetMod", ambushTargetMod),
            ("iSoundLevelNormal", normalActionSound),
            ("iSoundLevelLoud", loudActionSound),
            ("iSoundLevelVeryLoud", veryLoudActionSound),
            ("distanceAttenuationExponent", distanceAttenuationExponent),
            ("equippedWeightBase", equippedWeightBase),
            ("equippedWeightMult", equippedWeightMult),
            ("sneakMovementMult", sneakMovementMult),
            ("sprintMovementMult", sprintMovementMult),
            ("viewConeHalfAngleDegrees", viewConeHalfAngleDegrees),
            ("fullLightLuminance", fullLightLuminance),
            ("fullDetectionValue", fullDetectionValue),
            ("gainPerSecond", gainPerSecond),
            ("decayPerSecond", decayPerSecond),
            ("suspiciousLevel", suspiciousLevel),
            ("detectedLevel", detectedLevel),
            ("skillUseRange", skillUseRange)
        ]
    }
}
