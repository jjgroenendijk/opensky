// The answers to a yield, and what a yield asked for.

public import OpenSkyCombat
public import OpenSkyFormatsESM

@MainActor
public final class FakeCombatPeace: CombatPeaceWorld {
    public var mayYield = true
    /// Whether a faction of the guards seeks the arrest.
    public var isSought = false
    public var refusing: Set<ReferenceKey> = []
    /// Actors that would be hostile to anybody but the player.
    public var bitter: Set<ReferenceKey> = []
    public private(set) var surrenders: [[ReferenceKey]] = []
    public private(set) var resumed = 0
    public private(set) var forgiven: [[ReferenceKey]] = []
    public private(set) var calmed = 0
    public private(set) var lines: [ReferenceKey] = []

    public init() {}

    public func surrender(to guards: [ReferenceKey]) -> Bool {
        guard isSought, !guards.isEmpty else { return false }
        surrenders.append(guards)
        return true
    }

    public func resumeResistance() {
        resumed += 1
    }

    public func refusesPeace(_ key: ReferenceKey) -> Bool {
        refusing.contains(key)
    }

    public func isBitter(
        _ key: ReferenceKey, toward _: ReferenceKey, foughtByOther _: Bool
    ) -> Bool {
        bitter.contains(key)
    }

    public func forgiveCrimes(against members: [ReferenceKey]) {
        forgiven.append(members)
    }

    public func calmBystanders() {
        calmed += 1
    }

    public func sayPeace(_ key: ReferenceKey) {
        lines.append(key)
    }
}
