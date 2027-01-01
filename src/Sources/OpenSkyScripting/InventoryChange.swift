// What the journal says about one write of an inventory, and about the item copies around it.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyWorldState

/// One holder's inventory before and after one write.
struct InventoryChange {
    let sequence: UInt64
    let holder: ReferenceKey
    let old: ReferenceInventoryState
    let new: ReferenceInventoryState
    /// `SetOutfit` wrote it.
    let dresses: Bool

    var unequipped: [FormID] {
        Set(old.equipped).subtracting(new.equipped).sorted { $0.rawValue < $1.rawValue }
    }

    var newlyEquipped: [FormID] {
        Set(new.equipped).subtracting(old.equipped).sorted { $0.rawValue < $1.rawValue }
    }

    /// Count change per item, honest and stolen copies together. Zero changes drop out.
    var countDeltas: [FormID: Int32] {
        var deltas: [FormID: Int32] = [:]
        for stack in new.stacks {
            deltas[stack.item, default: 0] &+= stack.count
        }
        for stack in old.stacks {
            deltas[stack.item, default: 0] &-= stack.count
        }
        return deltas.filter { $0.value != 0 }
    }

    /// For each change, the index of the neighbour that moved the same count of an item the
    /// other way. Each side has one partner at most.
    static func partners(in changes: [InventoryChange]) -> [[FormID: Int]] {
        var partners = changes.map { _ in [FormID: Int]() }
        let deltas = changes.map(\.countDeltas)
        for index in changes.indices.dropLast()
            where changes[index].holder != changes[index + 1].holder
        {
            for (item, delta) in deltas[index]
                where partners[index][item] == nil && deltas[index + 1][item] == -delta
            {
                partners[index][item] = index + 1
                partners[index + 1][item] = index
            }
        }
        return partners
    }
}

/// The copy moves and the journal entries of one read.
struct ItemScriptBatch {
    var moves: [ItemScriptMove]
    /// Oldest first.
    let entries: [WorldStateJournalEntry]
}

extension ItemScriptBatch {
    /// The copies of `holder` as the last write before `sequence` left them.
    func copies(
        of holder: ReferenceKey, before sequence: UInt64, _ bridge: PapyrusWorldStateBridge
    ) -> ItemCopyState {
        let writes = entries.filter { $0.kind == .itemCopies && $0.key == holder }
        let value = writes.last { $0.sequence < sequence }.map(\.newValue)
            ?? writes.first.map(\.oldValue)
        guard let value else {
            return bridge.worldState.component(ItemCopyState.self, for: holder) ?? ItemCopyState()
        }
        return value?.value(as: ItemCopyState.self) ?? ItemCopyState()
    }

    /// The separate copies of `item` that came with `change`, in the order they came. The units
    /// of one stack and equal copies come as one.
    func arrivals(
        of item: FormID, in change: InventoryChange, _ bridge: PapyrusWorldStateBridge
    ) -> [(copy: ItemCopy, count: Int32)] {
        // The copies are written after the counts, and before the holder's next change.
        let end = entries.first {
            $0.kind == .inventory && $0.key == change.holder && $0.sequence > change.sequence
        }?.sequence ?? .max
        var old = copies(of: change.holder, before: change.sequence, bridge)
            .copies[item.rawValue]?.map(\.unchosen) ?? []
        var arrived: [(copy: ItemCopy, count: Int32)] = []
        for copy in copies(of: change.holder, before: end, bridge).copies[item.rawValue] ?? [] {
            let copy = copy.unchosen
            if let index = old.firstIndex(of: copy) {
                old.remove(at: index)
            } else if let index = arrived.firstIndex(where: { $0.copy.isSameStack(as: copy) }) {
                arrived[index].count += 1
            } else {
                arrived.append((copy, 1))
            }
        }
        return arrived
    }

    /// The reference in the world that `item` became in a drop, which writes the reference
    /// right after the inventory.
    func dropped(
        _ item: FormID, after sequence: UInt64, _ bridge: PapyrusWorldStateBridge
    ) -> ReferenceKey? {
        for entry in entries where entry.sequence > sequence {
            switch entry.kind {
            case .inventory: return nil
            case .spawn:
                return entry.newValue?.value(as: ReferenceSpawnState.self)?.base == item
                    ? entry.key : nil
            case ReferenceDeletionState.componentKind where entry.isReset:
                return bridge.baseObject(of: entry.key) == item ? entry.key : nil
            default: continue
            }
        }
        return nil
    }
}

nonisolated extension ItemCopy {
    fileprivate func isSameStack(as other: ItemCopy) -> Bool {
        script == nil ? self == other : script == other.script
    }
}
