// Whether an actor's path may cross a door or an obstacle reference, from its state, its
// owner, and its lock (docs/skyrim/ai/navigation.md#search).

public import OpenSkyFormatsESM

/// What the path check reads from one door or obstacle reference.
nonisolated public struct ActorDoorFacts: Sendable {
    public var isPresent = true
    public var isDoor = true
    /// REFR flag 0x100.
    public var isInaccessible = false
    /// DOOR FNAM 0x20.
    public var isClosedInCombat = false
    public var isLocked = false
    /// The lock's level; 255 needs a key.
    public var lockLevel: UInt8 = 0
    public var key: FormID?

    public init() {}
}

nonisolated public enum ActorDoorRule: Sendable {
    /// The level of a lock that only its key opens.
    static let keyLevel: UInt8 = 255

    /// A fighter that searches for a lost target refuses any reference that is not a door, and
    /// a door closed in combat. Then a missing or disabled reference and an inaccessible door
    /// are refused. An owner passes whatever the lock; anyone passes no lock or an unlocked
    /// one, and a locked one with its key. A guard that answers an alarm (`forcesLocks`)
    /// passes every lock that does not need a key.
    public static func mayPass(
        _ facts: ActorDoorFacts, isSearching: Bool = false, forcesLocks: Bool = false,
        owns: () -> Bool, carries: (FormID) -> Bool
    ) -> Bool {
        if isSearching, !facts.isDoor || facts.isClosedInCombat {
            return false
        }
        guard facts.isPresent, !(facts.isDoor && facts.isInaccessible) else { return false }
        guard facts.isLocked else { return true }
        return owns() || facts.key.map(carries) ?? false
            || forcesLocks && facts.lockLevel < keyLevel
    }
}
