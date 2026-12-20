// The head parts an actor shows after a race change (docs/skyrim/formats/race-data.md, flags
// `0x4000000` and `0x8000000`).

public import OpenSkyFormatsESM

nonisolated public enum RaceChangeHeadParts: Sendable {
    /// Nil keeps the actor's own parts: the race has neither flag. With either flag the list
    /// starts from the race's default parts for the sex; the overlay flag `0x4000000` then
    /// adds the actor's own parts on top.
    public static func parts(own: [FormID], race: Race, isFemale: Bool) -> [FormID]? {
        let flags = race.flags
        guard !flags.isDisjoint(with: [.rebuildsHeadWithDefaults, .rebuildsHeadFromRace]) else {
            return nil
        }
        let defaults = isFemale ? race.femaleHeadParts : race.maleHeadParts
        guard flags.contains(.rebuildsHeadWithDefaults) else { return defaults }
        return defaults + own.filter { !defaults.contains($0) }
    }
}
