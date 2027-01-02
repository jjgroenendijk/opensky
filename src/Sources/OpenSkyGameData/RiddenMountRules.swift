// What a ridden mount's race flags 2 decide: who drives it (`0x8`) and whether it may
// start combat (`0x10`). See docs/skyrim/formats/race-data.md.

public import OpenSkyFormatsESM

nonisolated public enum RiddenMountRules {
    /// The rider drives the mount, which skips its own AI: a horse, or a race with `0x8`.
    /// Any other ridden mount, such as a dragon, runs its own AI.
    public static func riderDrives(
        hasHorseKeyword: Bool,
        raceFlags: RaceProperties.Flags2
    ) -> Bool {
        hasHorseKeyword || raceFlags.contains(.riddenMountSkipsAI)
    }
}

/// The facts the start-combat gate reads about a ridden mount and its rider.
nonisolated public struct RiddenMountCombatGate: Equatable, Sendable {
    public var hasHorseKeyword: Bool
    /// Nil for a mount without a race.
    public var raceFlags: RaceProperties.Flags2?
    public var riderIsPlayer: Bool
    public var npcRider: ReferenceKey?
    /// The player is getting off.
    public var riderGettingOff = false
    /// The player rides to a fast-travel marker.
    public var onFastTravelFlight = false

    public init(
        hasHorseKeyword: Bool, raceFlags: RaceProperties.Flags2?, riderIsPlayer: Bool
    ) {
        self.hasHorseKeyword = hasHorseKeyword
        self.raceFlags = raceFlags
        self.riderIsPlayer = riderIsPlayer
    }

    /// A horse never starts combat while ridden; any other mount needs its race's `0x10`.
    /// The gate never looks at the target.
    public var mayStartCombat: Bool {
        guard !hasHorseKeyword, let raceFlags else { return false }
        if riderIsPlayer, riderGettingOff || onFastTravelFlight {
            return false
        }
        return raceFlags.contains(.riddenMountMayFight)
    }
}

/// Answers the gate's facts for an actor while something rides it, else nil.
public typealias RiddenMountGateRead = (ReferenceKey) -> RiddenMountCombatGate?
