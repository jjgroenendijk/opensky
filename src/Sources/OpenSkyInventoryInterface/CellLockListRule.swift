// What a cell's lock list does to its locks: docs/skyrim/world/locks.md#cell-lock-lists.

public import OpenSkyFormatsESM

nonisolated public enum CellLockListRule {
    /// A lock that loads in a cell with a lock list is locked; its level and key stay. Nil
    /// when it is locked already.
    public static func locking(_ state: ReferenceLockState) -> ReferenceLockState? {
        state.isLocked ? nil : ReferenceLockState(
            isLocked: true,
            level: state.level,
            key: state.key
        )
    }

    /// A listed actor that leaves locks the doors again, unless another listed actor stays.
    public static func relocks(
        leaving base: FormID,
        listed: Set<FormID>,
        staying: [FormID]
    ) -> Bool {
        listed.contains(base) && !staying.contains(where: listed.contains)
    }

    /// The list turns active once every listed actor in the cell walks a path that leaves
    /// it; it stays active until they are gone.
    public static func activates(listedLeaving: [Bool]) -> Bool {
        !listedLeaving.isEmpty && !listedLeaving.contains(false)
    }

    /// Whether a listed actor of an active list pursues `intruder`.
    public static func pursues(_ intruder: CellLockListIntruder) -> Bool {
        guard intruder.isEnabled, !intruder.isDown, !intruder.isOwner else { return false }
        return intruder.isFrenzied || !intruder.isAllyOrFriend
    }

    /// The door's owner is the actor's base, or a faction it holds at the door's rank or above.
    /// `factionRank` gives the actor's rank in a faction, nil when it is not a member.
    public static func owns(
        owner: FormID?, rank: Int32?, base: FormID, factionRank: (FormID) -> Int32?
    ) -> Bool {
        guard let owner, !owner.isNull else { return false }
        if owner == base {
            return true
        }
        guard let held = factionRank(owner) else { return false }
        return held >= (rank ?? 0)
    }
}

/// What a lock list reads of a possible intruder.
nonisolated public struct CellLockListIntruder: Equatable, Sendable {
    public var isEnabled = true
    /// Dead, dying, unconscious, knocked down, or bleeding out.
    public var isDown = false
    public var isOwner = false
    /// The listed actor's reaction to it is ally or friend, by relationship or faction.
    public var isAllyOrFriend = false
    public var isFrenzied = false

    public init() {}
}
