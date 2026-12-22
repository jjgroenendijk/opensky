// How long a Guard procedure waits between two warnings (docs/skyrim/ai/aggro-radius.md).

public import OpenSkyGameData

nonisolated public struct GuardWarningSettings: Equatable, Sendable {
    /// `fWarningTimer`: real seconds between two warnings.
    public var warningSeconds: Float = 5

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fWarningTimer", into: &settings, \.warningSeconds)
        return settings
    }
}
