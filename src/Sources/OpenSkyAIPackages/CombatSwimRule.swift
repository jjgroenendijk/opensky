// Whether an actor's path may take it into water, from its race's swim flags and its fight
// (docs/skyrim/formats/race-data.md, flags `0x40` and `0x800`).

public import OpenSkyFormatsESM

nonisolated public enum CombatSwimRule: Sendable {
    /// Nil out of a fight, where OpenSky lets every actor swim. In a fight a race with
    /// `0x40` swims; with `0x800` too, only while it flees.
    public static func entersWater(race: Race.Flags, isFighting: Bool, isFleeing: Bool) -> Bool? {
        guard isFighting else { return nil }
        guard race.contains(.swims) else { return false }
        return !race.contains(.swimsOnlyWhenFleeing) || isFleeing
    }
}
