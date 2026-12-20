// The embedded weapons an `NPC_` base loses for the session when a reference of it loads
// 3D without a behaviour graph (docs/skyrim/formats/item-records.md, weapons).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public enum EmbeddedWeaponPrune {
    /// The `CNTO` entries the check removes. `embeddedNode` answers an embedded weapon's
    /// `NNAM` node and nil for any other item; `hasNode` searches the loaded 3D without
    /// case. After a removal the next entry slides into the slot and is not checked, as
    /// in the game.
    public static func removed(
        from entries: [ContainerEntry],
        embeddedNode: (FormID) -> String?,
        hasNode: (String) -> Bool
    ) -> [ContainerEntry] {
        var removed: [ContainerEntry] = []
        var index = entries.startIndex
        while index < entries.endIndex {
            let entry = entries[index]
            if let node = embeddedNode(entry.item), !hasNode(node) {
                removed.append(entry)
                index += 2
            } else {
                index += 1
            }
        }
        return removed
    }
}

/// The bases already checked this session and the copies each lost, shared by every copy
/// of the inventory runtime.
public final class EmbeddedWeaponPrunes {
    public private(set) var checked: Set<FormID> = []
    public private(set) var removed: [FormID: [ContainerEntry]] = [:]

    public init() {}

    /// Records the check of `base`. A base is checked once; later calls do nothing.
    /// - Returns: false when `base` was checked before.
    @discardableResult
    public func record(_ entries: [ContainerEntry], for base: FormID) -> Bool {
        guard checked.insert(base).inserted else { return false }
        if !entries.isEmpty {
            removed[base] = entries
        }
        return true
    }
}
