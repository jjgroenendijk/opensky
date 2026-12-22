// How long a guard, or an actor with an aggro radius, waits between two warnings
// (docs/skyrim/ai/aggro-radius.md).

public import OpenSkyGameData

nonisolated public struct AggroWarningSettings: Equatable, Sendable {
    /// `fWarningTimer`: real seconds between two warnings.
    public var warningSeconds: Float = AggroRadiusRule.warnInterval

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fWarningTimer", into: &settings, \.warningSeconds)
        return settings
    }
}
