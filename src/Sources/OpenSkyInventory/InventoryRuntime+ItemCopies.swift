// Per-copy reads and moves. Copy state lives in its own component; every inventory
// move in `InventoryRuntime` carries the copies it moves. See docs/skyrim/items/item-copies.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState

extension InventoryRuntime {
    public func itemCopies(of holder: InventoryHolder) -> ItemCopyState {
        store.component(ItemCopyState.self, for: holder.key) ?? baselineCopies(of: holder)
    }

    /// The quality of the best held copy of `item`, which is the copy an equip wears.
    public func temperLevel(of item: FormID, in holder: InventoryHolder) -> Int32 {
        itemCopies(of: holder).bestLevel(of: item, held: count(of: item, in: holder))
    }

    /// What `holder` wears, each item with its `temperLevel(of:in:)`. Reads the inventory and
    /// the copies once, because a holder that never changed works both out on each read.
    public func wornItems(of holder: InventoryHolder) -> [(item: FormID, temperLevel: Int32)] {
        let inventory = inventory(of: holder)
        guard !inventory.equipped.isEmpty else { return [] }
        let copies = itemCopies(of: holder)
        return inventory.equipped.map {
            (item: $0, temperLevel: copies.bestLevel(of: $0, held: inventory.count(of: $0)))
        }
    }

    /// Each held copy of `item`, best first.
    public func copies(of item: FormID, in holder: InventoryHolder) -> [ItemCopy] {
        itemCopies(of: holder).copies(of: item, held: count(of: item, in: holder))
    }

    /// Changes the first held copy of `item` that `matches`. False when none matches.
    @discardableResult
    public func editCopy(
        of item: FormID,
        in holder: InventoryHolder,
        where matches: (ItemCopy) -> Bool,
        _ edit: (inout ItemCopy) -> Void
    ) -> Bool {
        let held = count(of: item, in: holder)
        guard let updated = itemCopies(of: holder).editing(item, held: held, where: matches, edit)
        else { return false }
        writeCopies(updated, for: holder)
        return true
    }

    /// The `count` copies of `item` a move out of `holder` takes. Read before the move,
    /// because the move changes the held count.
    func leavingCopies(_ count: Int32, of item: FormID, in holder: InventoryHolder) -> [ItemCopy] {
        itemCopies(of: holder).taking(
            count, of: item, held: self.count(of: item, in: holder),
            order: takeOrder(of: item, in: holder)
        ).taken
    }

    private func takeOrder(of item: FormID, in holder: InventoryHolder) -> ItemTakeOrder {
        ItemTakeOrder(
            row: actingCopy.preferred(for: item), isMenuMove: actingCopy.isMenuMove,
            worn: holder == .player ? wornCount(of: item, on: holder) : 0
        )
    }

    /// The inventory a move of `count` of `item` starts from. A menu takes a worn copy off
    /// first when it needs that one. A pair in both hands loses only the hand that gives.
    func inventoryBeforeMove(
        _ count: Int32, of item: FormID, in holder: InventoryHolder
    ) -> ReferenceInventoryState {
        let state = judgedInventory(of: holder)
        guard
            actingCopy.isMenuMove, state.leftHand?.item != item || state.leftHand?.paired != true,
            itemCopies(of: holder).takesWorn(
                count, of: item, held: state.count(of: item),
                order: takeOrder(of: item, in: holder)
            )
        else { return state }
        return state.unequipping(item)
    }

    /// Runs `body` as an action on one menu row's `copy` of `item`: that copy is marked
    /// chosen, so an equip wears it, and a move takes it first.
    public func acting<Result>(
        on copy: ItemCopy?, of item: FormID, in holder: InventoryHolder,
        _ body: () throws -> Result
    ) rethrows -> Result {
        guard let copy else { return try body() }
        choose(copy, of: item, in: holder)
        let saved = actingCopy.current
        actingCopy.current = (item, copy.unchosen)
        defer { actingCopy.current = saved }
        return try body()
    }

    /// `acting(on:of:in:)` for a give, take, trade, or drop, which share one order
    /// (docs/skyrim/items/inventory-state.md#the-copy-a-menu-takes).
    public func movingRow<Result>(
        _ copy: ItemCopy?, of item: FormID, in holder: InventoryHolder,
        _ body: () throws -> Result
    ) rethrows -> Result {
        actingCopy.isMenuMove = true
        defer { actingCopy.isMenuMove = false }
        return try acting(on: copy, of: item, in: holder, body)
    }

    /// Runs `body` with `copy` as the first copy of `item` a move takes.
    func moving<Result>(
        _ copy: ItemCopy, of item: FormID, _ body: () throws -> Result
    ) rethrows -> Result {
        let saved = actingCopy.current
        actingCopy.current = (item, copy)
        defer { actingCopy.current = saved }
        return try body()
    }

    /// The item and the copy that `holder` got from `reference`.
    func stack(from reference: ReferenceKey, in holder: ReferenceKey) -> (FormID, ItemCopy)? {
        guard let copies = store.component(ItemCopyState.self, for: holder)?.copies else {
            return nil
        }
        for (item, copies) in copies {
            if let copy = copies.first(where: { $0.reference?.key == reference }) {
                return (FormID(item), copy)
            }
        }
        return nil
    }

    /// Whoever holds what was `reference`, resident or not.
    public func holder(of reference: ReferenceKey) -> InventoryHolder? {
        store.sortedDirtyKeys().first { stack(from: reference, in: $0) != nil }.map {
            $0 == .player ? .player : InventoryHolder(
                key: $0, owner: .generated, cell: store.delta(for: $0)?.cell
            )
        }
    }

    /// Marks the first held copy equal to `copy` chosen and clears the mark on the rest.
    private func choose(_ copy: ItemCopy, of item: FormID, in holder: InventoryHolder) {
        writeCopies(
            itemCopies(of: holder).choosing(item, held: count(of: item, in: holder)) {
                $0.first { $0.kind == copy.kind }
            },
            for: holder
        )
    }

    /// Marks the copy a script's `EquipItem` puts on: a plain one, else the newest separate
    /// one (docs/skyrim/items/inventory-state.md#script-item-natives).
    func chooseForScript(_ item: FormID, in holder: InventoryHolder) {
        let state = itemCopies(of: holder)
        guard state.copies[item.rawValue] != nil else { return }
        let updated = state.choosing(item, held: count(of: item, in: holder)) { units in
            units.first(where: \.isPlain) ?? units.last
        }
        writeCopies(updated, for: holder)
    }

    /// Rewrites `holder`'s copy list after `item` changed from `before` held copies:
    /// the `leaving` copies left, then `arriving` copies came in.
    func recopy(
        _ item: FormID,
        in holder: InventoryHolder,
        before: Int32,
        leaving: [ItemCopy] = [],
        arriving: [ItemCopy] = []
    ) {
        let state = itemCopies(of: holder)
        guard state.copies[item.rawValue] != nil || arriving.contains(where: { !$0.isPlain })
        else { return }
        let updated = state.removing(leaving, of: item, held: before)
            .giving(arriving, of: item, held: max(0, before - Int32(leaving.count)))
        writeCopies(updated, for: holder)
    }

    func writeCopies(_ state: ItemCopyState, for holder: InventoryHolder) {
        // An empty state is kept when plugin data gives owned copies, which would come back.
        if state.isEmpty, baselineCopies(of: holder).isEmpty {
            store.reset(ItemCopyState.componentKind, for: holder.key)
        } else {
            store.set(state, for: holder.key, in: holder.cell)
        }
    }
}

/// The copy a menu row acts on while its action runs.
final class ActingCopy {
    var current: (item: FormID, copy: ItemCopy)?
    /// A menu moves the row, which has its own order.
    var isMenuMove = false

    func preferred(for item: FormID) -> ItemCopy? {
        current?.item == item ? current?.copy : nil
    }
}
