// When a fighter counts its surroundings as dark enough for a torch or a light spell
// (docs/skyrim/combat/equipment.md#scores).

import simd

nonisolated public enum DetectionDarkness {
    /// What a running Night Eye takes off the light.
    static let nightEyeOffset: Float = 3
    static let nightLimit: Float = 1.2
    static let dayLimit: Float = 0.6
    static let indoorLimit: Float = 40
    static let brightestIndoors: Float = 100
    static let nightHours = (from: Float(20), to: Float(6))

    /// `ambient` is the weather's Ambient colour now, each channel 0 to 1.
    public static func isDarkOutdoors(
        ambient: SIMD3<Float>, hour: Float, hasNightEye: Bool
    ) -> Bool {
        let isNight = hour > nightHours.from || hour < nightHours.to
        let light = ambient.sum() - (hasNightEye ? nightEyeOffset : 0)
        return light < (isNight ? nightLimit : dayLimit)
    }

    /// `level` is the detection light level of the actor's middle.
    public static func isDarkIndoors(level: Float, hasNightEye: Bool) -> Bool {
        min(level, brightestIndoors) - (hasNightEye ? nightEyeOffset : 0) < indoorLimit
    }
}
