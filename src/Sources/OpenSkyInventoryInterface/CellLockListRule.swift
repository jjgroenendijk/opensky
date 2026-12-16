// What a cell's lock list does to its locks: docs/engine/locks.md#cell-lock-lists.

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
