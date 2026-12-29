// What the player asks of the world by putting the weapons away in a fight.
// See docs/skyrim/combat/groups.md#yielding.

public import OpenSkyFormatsESM

@MainActor
public protocol CombatPeaceWorld {
    /// False in jail, and for a player that escaped from it.
    var mayYield: Bool { get }
    /// The player gives up to `guards` when a faction of one of them seeks the arrest.
    /// - Returns: false when nobody seeks it.
    func surrender(to guards: [ReferenceKey]) -> Bool
    /// The player draws again. A faction it surrendered to seeks the arrest once more.
    func resumeResistance()
    /// Whether `key` would be hostile to the player with Aggression 0, and with the player's
    /// newest crimes set aside.
    func refusesPeace(_ key: ReferenceKey) -> Bool
    /// The same between two actors, neither of which is the player.
    func isBitter(_ key: ReferenceKey, toward other: ReferenceKey, foughtByOther: Bool) -> Bool
    /// Deletes the player's newest crimes against `members`, which made peace.
    func forgiveCrimes(against members: [ReferenceKey])
    /// Actors that run from the player or watch the fight stop that.
    func calmBystanders()
    func sayPeace(_ key: ReferenceKey)
}

/// A world in which every group makes peace and no guard seeks an arrest.
public struct NoCombatPeace: CombatPeaceWorld {
    public init() {}

    public var mayYield: Bool {
        true
    }

    public func surrender(to _: [ReferenceKey]) -> Bool {
        false
    }

    public func resumeResistance() {}

    public func refusesPeace(_: ReferenceKey) -> Bool {
        false
    }

    public func isBitter(
        _: ReferenceKey, toward _: ReferenceKey, foughtByOther _: Bool
    ) -> Bool {
        false
    }

    public func forgiveCrimes(against _: [ReferenceKey]) {}

    public func calmBystanders() {}

    public func sayPeace(_: ReferenceKey) {}
}

extension CombatLoopWorld {
    public var combatPeace: any CombatPeaceWorld {
        NoCombatPeace()
    }
}
