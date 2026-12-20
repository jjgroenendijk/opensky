// The game settings a launched hazard reads. See docs/skyrim/formats/hazards.md.

public import OpenSkyGameData

nonisolated public struct HazardLaunchSettings: Equatable, Sendable {
    /// `fHazardSpacingMult`: two copies of one creator stay sqrt(this) x radius apart.
    public var spacingMultiplier: Float = 0.8
    /// `fHazardMinimumSpawnInterval`, seconds, for a concentration spell's impacts.
    public var minimumSpawnInterval: Float = 0.1

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = Self()
        store.read("fHazardSpacingMult", into: &settings, \.spacingMultiplier)
        store.read("fHazardMinimumSpawnInterval", into: &settings, \.minimumSpawnInterval)
        return settings
    }
}
