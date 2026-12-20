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
    public var key: FormID?

    public init() {}
}

nonisolated public enum ActorDoorRule: Sendable {
    /// A combat request refuses any reference that is not a door, and a door closed in combat.
    /// Then a missing or disabled reference and an inaccessible door are refused. An owner
    /// passes whatever the lock; anyone passes no lock or an unlocked one, and a locked one
    /// with its key.
    public static func mayPass(
        _ facts: ActorDoorFacts, inCombat: Bool, owns: () -> Bool, carries: (FormID) -> Bool
    ) -> Bool {
        if inCombat, !facts.isDoor || facts.isClosedInCombat {
            return false
        }
        guard facts.isPresent, !(facts.isDoor && facts.isInaccessible) else { return false }
        guard facts.isLocked else { return true }
        return owns() || facts.key.map(carries) ?? false
    }
}
