// Damaging water: an actor wet to 1 % of its height or more loses the water type's damage
// each second. See docs/engine/walk-mode.md.

/// The health damaging water takes from one actor in one frame.
nonisolated public enum DamagingWater {
    /// The share of its height an actor must stand in the water.
    public static let wetShare: Float = 0.01

    /// The loss before the difficulty scale, or 0 when the actor is dry enough, walks on
    /// water, or the water does no damage.
    public static func loss(
        wetness: (depth: Float, height: Float), damagePerSecond: Float, seconds: Float,
        walksOnWater: Bool
    ) -> Float {
        guard
            !walksOnWater, wetness.height > 0, wetness.depth >= wetness.height * wetShare,
            damagePerSecond.isFinite, damagePerSecond > 0, seconds.isFinite, seconds > 0
        else { return 0 }
        return damagePerSecond * seconds
    }
}
