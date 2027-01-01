// The owner marks on item copies: which held copies read as stolen, and what a move does
// with the marks. See docs/skyrim/items/item-copies.md#owners.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState

/// What a move between two inventories does with the owners of the copies.
nonisolated public enum ItemMoveOwners: Equatable, Sendable {
    /// Each copy keeps its owner.
    case kept
    /// Every copy loses its owner, as a sale to a fence does.
    case cleared
    /// A theft: a copy without an owner gets this one, but gold and ammunition do not. With
    /// no owner to name, the stack itself is marked stolen.
    case stolen(from: ItemOwner?)
    /// `RemoveAllItems`: a copy without an owner gets this one, but gold does not. A copy
    /// that only its outfit marks becomes plain.
    case emptied(owner: ItemOwner?)
}

/// Says whether a copy with this owner and gold value reads as stolen in the player's inventory.
/// The
/// session's crime rules answer it, and without them nothing does. A class, because every
/// copy of one `InventoryRuntime` shares it.
public final class OwnershipJudge {
    public var isForeign: (ItemOwner, Int32) -> Bool = { _, _ in false }
}

extension InventoryRuntime {
    /// `holder`'s inventory with each stack's stolen part judged now, from the owners on
    /// the copies. A stolen part that no owner explains stays.
    public func judgedInventory(of holder: InventoryHolder) -> ReferenceInventoryState {
        var state = inventory(of: holder)
        for (item, copies) in itemCopies(of: holder).copies
            where copies.contains(where: { $0.owner != nil })
        {
            let item = FormID(item)
            let held = self.copies(of: item, in: holder)
            let owned = Int32(held.count { $0.owner != nil })
            let unnamed = max(0, state.stolenCount(of: item) - owned)
            state = state.clearingStolen(item, count: .max)
                .markingStolen(item, count: foreignCount(held, of: item) + unnamed)
        }
        return state
    }

    /// Gives `holder` what plugin data rolled, with the owner and quality of each entry.
    /// `byAddItem` gives a scripted stack its instances at once.
    /// - Returns: what went in, one stack per item.
    func add(
        _ rolled: [OwnedStack], to holder: InventoryHolder, byAddItem: Bool = false
    ) throws -> [InventoryStack] {
        let stacks = ReferenceInventoryState(stacks: rolled.map(\.stack)).stacks
        let copies = ItemCopyState(owned: rolled)
        for stack in stacks {
            let own = copies.copies(of: stack.item, held: stack.count)
            try add(
                stack.item, count: stack.count, to: holder,
                copies: byAddItem ? scripted(own, of: stack.item, count: stack.count) : own
            )
        }
        return stacks
    }

    public func isStolen(_ item: FormID, copy: ItemCopy) -> Bool {
        copy.owner.map { ownership.isForeign($0, value(of: item, copy: copy)) } ?? false
    }

    func foreignCount(_ copies: [ItemCopy], of item: FormID) -> Int32 {
        Int32(copies.count { isStolen(item, copy: $0) })
    }

    /// How `leaving` copies divide, honest ones without an owner first. `state` is the
    /// judged inventory they leave.
    func split(
        of leaving: [ItemCopy], _ item: FormID, in holder: InventoryHolder,
        state: ReferenceInventoryState
    ) -> StolenSplit {
        let foreignHeld = foreignCount(copies(of: item, in: holder), of: item)
        let foreign = foreignCount(leaving, of: item)
        let unnamedHeld = max(0, state.stolenCount(of: item) - foreignHeld)
        let honestHeld = state.count(of: item) - foreignHeld - unnamedHeld
        let count = Int32(leaving.count)
        let unnamed = min(unnamedHeld, max(0, count - foreign - honestHeld))
        return StolenSplit(clean: count - foreign - unnamed, stolen: foreign + unnamed)
    }

    /// The copies a recipe or a brew uses up: plain ones first, then ones with extra data,
    /// and a worn copy only when no other is left.
    func plainCopiesFirst(
        _ count: Int32, of item: FormID, in holder: InventoryHolder
    ) -> [ItemCopy] {
        itemCopies(of: holder).taking(
            count, of: item, held: self.count(of: item, in: holder),
            order: ItemTakeOrder(worn: wornCount(of: item, on: holder))
        ).taken
    }

    func wornCount(of item: FormID, on holder: InventoryHolder) -> Int {
        let state = inventory(of: holder)
        guard state.equipped.contains(item) else { return 0 }
        return state.leftHand?.item == item && state.leftHand?.paired == true ? 2 : 1
    }

    /// The copies a seizure takes: stolen ones before honest ones.
    func stolenCopiesFirst(
        _ count: Int32, of item: FormID, in holder: InventoryHolder
    ) -> [ItemCopy] {
        let held = Array(copies(of: item, in: holder).reversed())
        let foreign = held.filter { isStolen(item, copy: $0) }
        let rest = held.filter { !isStolen(item, copy: $0) }
        return (foreign + rest).prefix(Int(max(0, count))).map(\.unchosen)
    }

    /// `leaving` as they reach `destination`, and how they divide there.
    func arriving(
        _ leaving: (copies: [ItemCopy], split: StolenSplit), of item: FormID,
        to destination: InventoryHolder, owners: ItemMoveOwners
    ) -> (copies: [ItemCopy], split: StolenSplit) {
        let isAmmunition = baselines.items.definition(item)?.family == .ammunition
        let takesNoMark = isAmmunition || item == goldFormID
        // The part no owner explains.
        var unnamed = leaving.split.stolen - foreignCount(leaving.copies, of: item)
        if owners == .cleared || (isAmmunition && destination == .player) {
            unnamed = 0
        }
        let copies = leaving.copies.map { copy -> ItemCopy in
            var copy = copy
            switch owners {
            case .kept: break
            case .cleared: copy.owner = nil
            case let .stolen(owner):
                copy.owner = copy.owner ?? (takesNoMark ? nil : owner)
            case let .emptied(owner):
                if copy.kind.isPlain, copy.reference == nil {
                    copy.outfit = nil
                }
                copy.owner = copy.owner ?? (item == goldFormID ? nil : owner)
            }
            if destination == .player, isAmmunition || copy.owner?.isPlayer == true {
                copy.owner = nil
            }
            return copy
        }
        let count = Int32(copies.count)
        let foreign = foreignCount(copies, of: item)
        if owners == .stolen(from: nil), !takesNoMark {
            unnamed = count
        }
        let stolen = foreign + min(unnamed, count - foreign)
        return (copies, StolenSplit(clean: count - stolen, stolen: stolen))
    }
}
