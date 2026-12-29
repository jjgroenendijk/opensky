// Game settings for how magic meets the world: the absorb visual, the ward build-up, and
// where a cone projectile stops. See docs/skyrim/magic/archetypes.md and
// docs/skyrim/magic/spell-delivery.md.

import Foundation
public import OpenSkyGameData

nonisolated public struct MagicWorldSettings: Equatable, Sendable {
    /// `fMagicAbsorbVisualTimer`: seconds an instant Absorb hit keeps its visual.
    public var absorbVisualSeconds: Float = 2.5
    /// `fMagicWardPowerMaxBase` and `fMagicWardPowerMaxMult`: how fast a ward builds up
    /// (`wardBuildRate`).
    public var wardPowerMaxBase: Float = 1.3
    public var wardPowerMaxMult: Float = 0
    /// `fConeProjectileEnvironmentDistance`: how far ahead a cone looks for a wall, units.
    public var coneEnvironmentDistance: Float = 192
    /// `fConeProjectileEnvironmentTimer`: seconds between two of those looks.
    public var coneEnvironmentTimer: Float = 0.125
    /// `fVATSPlayerMagicTimeSlowdownMult`: the player's speed during Slow Time, before entry
    /// point 70.
    public var playerMagicTimeShare: Float = 0.6

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fMagicAbsorbVisualTimer", into: &settings, \.absorbVisualSeconds)
        store.read("fMagicWardPowerMaxBase", into: &settings, \.wardPowerMaxBase)
        store.read("fMagicWardPowerMaxMult", into: &settings, \.wardPowerMaxMult)
        store.read("fConeProjectileEnvironmentDistance", into: &settings, \.coneEnvironmentDistance)
        store.read("fConeProjectileEnvironmentTimer", into: &settings, \.coneEnvironmentTimer)
        store.read("fVATSPlayerMagicTimeSlowdownMult", into: &settings, \.playerMagicTimeShare)
        return settings
    }

    /// Ward Power a ward gains per second: (mult × the caster's skill + base) × magnitude.
    /// With the `Skyrim.esm` values a magnitude 40 ward gains 52 per second.
    public func wardBuildRate(magnitude: Float, skill: Float) -> Float {
        let share = wardPowerMaxBase + wardPowerMaxMult * (skill.isFinite ? max(0, skill) : 0)
        guard magnitude.isFinite, share.isFinite else { return 0 }
        return max(0, magnitude * share)
    }
}
