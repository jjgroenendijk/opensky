// How long the player can stay under water, and the health a dive costs after that.
// The settings are on the CK wiki "Category:Settings" page. See docs/skyrim/world/walk-mode.md.

public import OpenSkyGameData
import OpenSkyPhysics

/// The breath game settings. `Skyrim.esm` holds no `fActorSwimBreathBase`, so its CK
/// wiki default applies.
nonisolated public struct BreathSettings: Equatable, Sendable {
    /// `fActorSwimBreathBase`: the base seconds under water before drowning starts.
    public var baseSeconds: Float = 10
    /// `fActorSwimBreathMult`: each point adds 50 seconds of breath.
    public var multiplier: Float = 0.2
    /// `fActorSwimBreathDamage`: the fraction of the base health lost each second.
    public var damageFraction: Float = 0.08

    public static let vanilla = Self()

    /// Seconds of breath before drowning starts: 10 + 50 x 0.2 = 20 with vanilla values.
    public var breathSeconds: Float {
        baseSeconds + 50 * multiplier
    }

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fActorSwimBreathBase", into: &settings, \.baseSeconds)
        store.read("fActorSwimBreathMult", into: &settings, \.multiplier)
        store.read("fActorSwimBreathDamage", into: &settings, \.damageFraction)
        return settings
    }
}

/// The breath the player has left. It refills at once in any frame the player is not under
/// water. See docs/skyrim/world/walk-mode.md#drowning.
nonisolated public struct PlayerBreath: Equatable, Sendable {
    public let settings: BreathSettings
    public private(set) var remainingSeconds: Float
    public private(set) var isSubmerged = false

    public init(settings: BreathSettings = .vanilla) {
        self.settings = settings
        remainingSeconds = settings.breathSeconds
    }

    /// The head is under water: the submersion is at least `SwimRule.headUnderSubmersion`.
    public static func isSubmerged(feetZ: Float, bodyHeight: Float, waterSurface: Float?) -> Bool {
        guard let waterSurface else { return false }
        return SwimRule.submersion(surface: waterSurface, feetHeight: feetZ, bodyHeight: bodyHeight)
            >= SwimRule.headUnderSubmersion
    }

    /// Whether the breath has run out, so the player drowns.
    public var isDrowning: Bool {
        isSubmerged && remainingSeconds <= 0
    }

    /// Spends `seconds` of breath under water and returns the health lost this step, from
    /// the whole-number base health. Water breathing and god mode keep the full breath.
    public mutating func advance(
        seconds: Float, submerged: Bool, keepsBreath: Bool, baseHealth: Float
    ) -> Float {
        isSubmerged = submerged
        guard submerged, !keepsBreath, seconds.isFinite, seconds > 0 else {
            remainingSeconds = settings.breathSeconds
            return 0
        }
        let drowning = max(0, seconds - remainingSeconds)
        remainingSeconds = max(0, remainingSeconds - seconds)
        return drowning * settings.damageFraction * max(0, baseHealth.rounded(.down))
    }
}
