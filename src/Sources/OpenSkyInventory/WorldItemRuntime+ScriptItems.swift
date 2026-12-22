// What `AddItem` and `RemoveItem` do with a placed reference, a form list, and a leveled
// item. See docs/skyrim/items/inventory-state.md#script-item-natives.

import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension WorldItemRuntime {
    /// Moves `reference` with its whole stack into `holder`, out of the world or out of the
    /// inventory a pick-up put it in.
    /// - Returns: what went in, nothing when it is there already; nil when `reference` is no
    ///   item or is gone.
    func addReference(
        _ reference: ReferenceKey, to holder: InventoryHolder
    ) throws -> [InventoryStack]? {
        if let source = inventory.holder(of: reference) {
            guard source.key != holder.key else { return [] }
            return try moveReference(reference, from: source, to: holder)
        }
        guard
            store.component(ReferenceDeletionState.self, for: reference)?.isDeleted != true,
            let placed = placedItem(reference), isCarryable(placed.item)
        else { return nil }
        var owner = crime?.ownOwner(of: reference)
        if owner?.isPlayer == true, holder == player {
            owner = nil
        }
        var copies = arrivingCopies(of: placed.item, count: placed.count, from: reference)
        for index in copies.indices {
            copies[index].owner = owner
            copies[index].charge = copies[index].charge ?? placed.charge
        }
        let stolen = isStolen(placed.item, owner: owner, for: holder)
        try inventory.add(
            placed.item, count: placed.count, to: holder, stolen: stolen, copies: copies
        )
        removeFromWorld(reference, cell: references?.cellLocation(of: reference) ?? placed.cell)
        return [InventoryStack(item: placed.item, count: placed.count, stolen: stolen)]
    }

    /// Takes the stack that came from `reference` out of `source`, into `destination` when
    /// there is one. Nothing when `source` holds no such stack.
    func moveReference(
        _ reference: ReferenceKey, from source: InventoryHolder, to destination: InventoryHolder?
    ) throws -> [InventoryStack] {
        guard let (item, copy) = inventory.stack(from: reference, in: source.key) else { return [] }
        let count = min(copy.reference?.count ?? 1, inventory.count(of: item, in: source))
        guard count > 0 else { return [] }
        try inventory.moving(copy, of: item) {
            if let destination {
                // Gold loses its owner on the way to the player.
                let owner = item == inventory.goldFormID ? nil : copy.owner
                try inventory.transfer(
                    item, count: count, from: source, to: destination,
                    markingStolen: isStolen(item, owner: owner, for: destination)
                )
            } else {
                try inventory.remove(item, count: count, from: source)
            }
        }
        return [InventoryStack(item: item, count: count)]
    }

    /// Whether an inventory can hold `item`: some item record has it.
    func isCarryable(_ item: FormID) -> Bool {
        inventory.baselines.items.definition(item) != nil
    }

    /// Adds `count` of the leveled item `list`, rolled at the level of where `holder` stands.
    /// Each call draws anew.
    func addLeveledItem(
        _ list: FormID, count: Int32, to holder: InventoryHolder
    ) throws -> [InventoryStack] {
        let roll = inventory.roll(of: holder)
        let owned = inventory.baselines.ownedStacks(
            list, count: count, request: roll.request,
            seed: roll.seed ^ (store.nextJournalSequence &* 0x9E37_79B9_7F4A_7C15)
        ).filter { isCarryable($0.stack.item) }
        let stacks = ReferenceInventoryState(stacks: owned.map(\.stack)).stacks
        guard !stacks.isEmpty else { return [] }
        let before = inventory.inventory(of: holder)
        try inventory.apply(removing: [], adding: stacks, on: holder)
        for (item, copies) in ItemCopyState(owned: owned).copies {
            let item = FormID(item)
            inventory.recopy(item, in: holder, before: before.count(of: item), arriving: copies)
        }
        return stacks
    }

    /// Up to `count` items that the entry `list` of the container `holder` made, by item.
    func leveledStacks(
        of list: FormID, count: Int32, in holder: InventoryHolder
    ) -> [InventoryStack] {
        let frozen = store.frozenLeveledLevel(of: holder.key)
        var left = count
        return inventory.baselines.leveledStacks(of: holder, from: list, frozenLevel: frozen)
            .compactMap { stack in
                let taken = min(left, stack.count, inventory.count(of: stack.item, in: holder))
                guard taken > 0 else { return nil }
                left -= taken
                return InventoryStack(item: stack.item, count: taken)
            }
    }

    private func isStolen(
        _ item: FormID, owner: ItemOwner?, for holder: InventoryHolder
    ) -> Bool {
        guard let owner, holder == player else { return false }
        return crime?.copyVerdict(ownedBy: owner, item: item, by: .player).isTheft ?? false
    }

    /// The item a reference in the world stands for, loaded or not.
    private func placedItem(_ reference: ReferenceKey) -> PlacedItem? {
        if let spawn = store.component(ReferenceSpawnState.self, for: reference) {
            return PlacedItem(item: spawn.base, count: spawn.count, cell: spawn.location)
        }
        let resident = references?.referenceEntry(key: reference)
        let plugin = resident == nil ? references?.pluginPlacement(of: reference) : nil
        guard let placed = (resident ?? plugin?.entry)?.placedReference else { return nil }
        return PlacedItem(
            item: placed.base, count: max(1, placed.itemCount ?? 1),
            charge: placed.details.charge, cell: plugin?.home
        )
    }
}

/// One item in the world, as `AddItem` reads it.
private struct PlacedItem {
    let item: FormID
    let count: Int32
    var charge: Float?
    let cell: CellSceneLocation?
}
