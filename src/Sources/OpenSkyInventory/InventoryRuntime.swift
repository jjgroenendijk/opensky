// Inventory accounting: the mutation API above `WorldStateStore`, plus carry
// weight and gold from item definitions. Every write goes through
// `WorldStateStore.set(_:for:in:)`. The arithmetic runs on the value type first,
// so a failed transfer or remove writes nothing.
// See docs/skyrim/items/inventory-state.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyWorldState

/// Reads and mutates inventories on top of a `WorldStateStore`.
public struct InventoryRuntime: InventoryAccess, Sendable {
    /// `ItemDefinitionStore.vanillaGoldFormID`, kept here for callers that read it
    /// from the runtime.
    nonisolated public static let vanillaGoldFormID = ItemDefinitionStore.vanillaGoldFormID

    public let store: WorldStateStore
    public let baselines: InventoryBaselineResolver
    /// Which form counts as money. A settable property rather than a hardcoded
    /// constant, because a total-conversion load order need not use
    /// `Skyrim.esm`'s gold and the engine has no business assuming it does.
    public let goldFormID: FormID
    /// A placed owner's plugin inventory by its roll. The per-frame weapon reads ask
    /// for it several times per actor, and deriving it expands leveled lists.
    private let placedBaselines = BaselineMemo<PlacedBaselineKey, ReferenceInventoryState>()
    /// The owned copies in a holder's plugin inventory, by the same roll.
    private let plannedCopies = BaselineMemo<PlacedBaselineKey, ItemCopyState>()
    /// The copy a menu row acts on, shared by every copy of this runtime value.
    let actingCopy = ActingCopy()
    /// Which owned copies read as stolen, shared by every copy of this runtime value.
    public let ownership = OwnershipJudge()
    public let scriptedItems = ScriptedItems()
    /// The embedded weapons each `NPC_` base lost this session.
    public let embeddedWeaponPrunes = EmbeddedWeaponPrunes()
    /// Whether an actor's record places it dead.
    public var startsDead: @MainActor (ReferenceKey) -> Bool = { _ in false }

    public init(
        store: WorldStateStore,
        baselines: InventoryBaselineResolver,
        goldFormID: FormID = InventoryRuntime.vanillaGoldFormID
    ) {
        self.store = store
        self.baselines = baselines
        self.goldFormID = goldFormID
    }

    // MARK: - Reading

    /// `holder`'s effective inventory: its runtime component when it has one,
    /// its re-derived plugin baseline when it does not.
    public func inventory(of holder: InventoryHolder) -> ReferenceInventoryState {
        store.component(ReferenceInventoryState.self, for: holder.key) ?? baseline(of: holder)
    }

    /// The roll `holder`'s leveled lists take: its own when placed, else its base's.
    public func roll(of holder: InventoryHolder) -> LeveledRoll {
        baselines.roll(of: holder, frozen: store.frozenLeveledRoll(of: holder.key))
            ?? baselines.leveling.roll(forActor: InventoryBaselineResolver.playerBase)
    }

    /// Whether `holder` has been touched at runtime, as opposed to still
    /// reading straight from plugin data.
    public func hasRuntimeInventory(_ holder: InventoryHolder) -> Bool {
        store.component(ReferenceInventoryState.self, for: holder.key) != nil
    }

    /// How many of `item` `holder` holds, honest and stolen copies together.
    public func count(of item: FormID, in holder: InventoryHolder) -> Int32 {
        inventory(of: holder).count(of: item)
    }

    /// How many stolen copies of `item` `holder` holds.
    func stolenCount(of item: FormID, in holder: InventoryHolder) -> Int32 {
        inventory(of: holder).stolenCount(of: item)
    }

    /// Total weight `holder` carries. An unknown item adds nothing. Summed in
    /// `Double` to avoid rounding error on large stacks.
    public func carriedWeight(of holder: InventoryHolder) -> Float {
        let inventory = inventory(of: holder)
        let items = baselines.items
        let isSurvivalMode = items.isSurvivalMode()
        let total = inventory.stacks.reduce(0.0) { running, stack in
            let weight = max(0, items.weight(of: stack.item, inSurvivalMode: isSurvivalMode))
            return running + Double(weight) * Double(stack.count)
        }
        return Float(total)
    }

    /// Total gold value of everything `holder` carries, before barter adjustment.
    func carriedValue(of holder: InventoryHolder) -> Int64 {
        inventory(of: holder).stacks.reduce(0) { running, stack in
            let value = baselines.items.gameValue(of: stack.item)
            return running + Int64(value) * Int64(stack.count)
        }
    }

    /// How much money `holder` has, which is just the size of its gold stack.
    public func goldCount(of holder: InventoryHolder) -> Int32 {
        count(of: goldFormID, in: holder)
    }

    // MARK: - Mutating

    /// Gives `holder` `count` more of `item`. The first write stores the whole
    /// baseline, so three lockpicks plus one stores four. `copies` are the copies
    /// among them that differ from the record; the rest arrive plain.
    /// - Returns: the inventory as stored afterwards.
    /// - Throws: `InventoryError.nonPositiveCount`, `InventoryError.countOverflow`.
    @discardableResult
    public func add(
        _ item: FormID,
        count: Int32,
        to holder: InventoryHolder,
        stolen: Bool = false,
        copies: [ItemCopy] = []
    ) throws -> ReferenceInventoryState {
        guard count > 0 else { throw InventoryError.nonPositiveCount(count) }
        let before = inventory(of: holder)
        let foreign = stolen ? count : min(count, foreignCount(copies, of: item))
        let updated = try before.adding(
            item, split: StolenSplit(clean: count - foreign, stolen: foreign), owner: holder.key
        )
        store.set(updated, for: holder.key, in: holder.cell)
        recopy(item, in: holder, before: before.count(of: item), arriving: copies)
        return updated
    }

    /// `add` for an item that was not stolen, as `InventoryAccess` asks it.
    @discardableResult
    public func add(
        _ item: FormID,
        count: Int32,
        to holder: InventoryHolder
    ) throws -> ReferenceInventoryState {
        try add(item, count: count, to: holder, stolen: false)
    }

    /// Removes `consumed` and adds `produced` on one holder in one write, so a
    /// craft or a harvest is all or nothing. `usingUp` spends plain copies first
    /// (docs/skyrim/items/alchemy.md#the-order-of-a-brew).
    /// - Throws: the inventory arithmetic errors; nothing is written then.
    @discardableResult
    public func apply(
        removing consumed: [InventoryStack],
        adding produced: [InventoryStack],
        on holder: InventoryHolder,
        usingUp: Bool = false
    ) throws -> ReferenceInventoryState {
        let before = judgedInventory(of: holder)
        var updated = before
        let used = consumed.map { stack in
            usingUp
                ? plainCopiesFirst(stack.count, of: stack.item, in: holder)
                : leavingCopies(stack.count, of: stack.item, in: holder)
        }
        for (stack, copies) in zip(consumed, used) {
            updated = try updated.removing(
                stack.item, count: stack.count, owner: holder.key,
                split: split(of: copies, stack.item, in: holder, state: before)
            )
        }
        for stack in produced {
            updated = try updated.adding(
                stack.item, count: stack.count, owner: holder.key, stolen: stack.stolen
            )
        }
        store.set(updated, for: holder.key, in: holder.cell)
        for (stack, copies) in zip(consumed, used) {
            recopy(
                stack.item, in: holder, before: before.count(of: stack.item), leaving: copies
            )
        }
        return updated
    }

    /// Takes `count` of `item` away from `holder`. Removing more than held is
    /// `InventoryError.insufficientCount` and writes nothing; it is not clamped.
    /// - Returns: the inventory as stored afterwards.
    /// - Throws: `InventoryError.nonPositiveCount`, `InventoryError.insufficientCount`.
    @discardableResult
    public func remove(_ item: FormID, count: Int32, from holder: InventoryHolder) throws
        -> ReferenceInventoryState
    {
        let before = inventoryBeforeMove(count, of: item, in: holder)
        let copies = leavingCopies(count, of: item, in: holder)
        let updated = try before.removing(
            item, count: count, owner: holder.key,
            split: split(of: copies, item, in: holder, state: before)
        )
        store.set(updated, for: holder.key, in: holder.cell)
        recopy(item, in: holder, before: before.count(of: item), leaving: copies)
        return updated
    }

    /// Moves `count` of `item` from one owner to another, all or nothing, with two
    /// journal entries. `owners` says what happens to the owner of each copy.
    /// - Throws: `InventoryError.sameHolder`, plus everything `add` and `remove` throw.
    public func transfer(
        _ item: FormID,
        count: Int32,
        from source: InventoryHolder,
        to destination: InventoryHolder,
        owners: ItemMoveOwners = .kept
    ) throws {
        guard source.key != destination.key else {
            throw InventoryError.sameHolder(source.key)
        }
        let sourceInventory = inventoryBeforeMove(count, of: item, in: source)
        let copies = leavingCopies(count, of: item, in: source)
        let split = split(of: copies, item, in: source, state: sourceInventory)
        let arriving = arriving((copies, split), of: item, to: destination, owners: owners)
        let taken = try sourceInventory.removing(
            item, count: count, owner: source.key, split: split
        )
        let destinationInventory = inventory(of: destination)
        let given = try destinationInventory.adding(
            item, split: arriving.split, owner: destination.key
        )
        store.set(taken, for: source.key, in: source.cell)
        store.set(given, for: destination.key, in: destination.cell)
        recopy(item, in: source, before: sourceInventory.count(of: item), leaving: copies)
        recopy(
            item, in: destination, before: destinationInventory.count(of: item),
            arriving: arriving.copies
        )
    }

    // MARK: - Equipped set

    /// Marks `item` equipped on `holder`. Storage only; `EquipmentRuntime` handles
    /// slot conflicts.
    /// - Returns: true when the stored state changed.
    @discardableResult
    func equip(_ item: FormID, on holder: InventoryHolder) -> Bool {
        store.set(inventory(of: holder).equipping(item), for: holder.key, in: holder.cell)
    }

    /// Marks `item` no longer equipped on `holder`.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    public func unequip(_ item: FormID, on holder: InventoryHolder) -> Bool {
        store.set(inventory(of: holder).unequipping(item), for: holder.key, in: holder.cell)
    }

    /// Replaces `holder`'s whole equipped set.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    public func setEquipped(_ items: [FormID], on holder: InventoryHolder) -> Bool {
        store.set(inventory(of: holder).settingEquipped(items), for: holder.key, in: holder.cell)
    }

    // MARK: - Reset

    /// Drops `holder`'s runtime inventory, so it re-derives from plugin data
    /// again. The component-level counterpart of `WorldStateStore.reset(_:)`.
    ///
    /// - Returns: true when a runtime inventory was actually removed.
    @discardableResult
    func reset(_ holder: InventoryHolder) -> Bool {
        store.reset(.inventory, for: holder.key)
    }
}

extension InventoryRuntime {
    /// Records the outfit a script set, so the next `SetOutfit` knows what to take off.
    public func setOutfit(_ outfit: FormID, sleeping: Bool = false, of holder: InventoryHolder) {
        var state = inventory(of: holder)
        if sleeping {
            state.sleepOutfit = outfit
        } else {
            state.outfit = outfit
        }
        store.set(state, for: holder.key, in: holder.cell)
    }
}

extension InventoryRuntime {
    /// Replaces `holder`'s equipped set and left hand together.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    public func setEquipped(
        _ items: [FormID], leftHand: LeftHandHold?, on holder: InventoryHolder
    ) -> Bool {
        store.set(
            inventory(of: holder).settingEquipped(items, leftHand: leftHand),
            for: holder.key, in: holder.cell
        )
    }
}

extension InventoryRuntime {
    /// `holder`'s plugin inventory, rolled as its cell froze it.
    public func baseline(of holder: InventoryHolder) -> ReferenceInventoryState {
        let frozen = store.frozenLeveledRoll(of: holder.key)
        guard let roll = baselines.roll(of: holder, frozen: frozen) else {
            return pruned(baselines.baseline(of: holder, frozen: frozen), of: holder)
        }
        let key = PlacedBaselineKey(holder: holder.key, owner: holder.owner, roll: roll)
        return pruned(placedBaselines.value(for: key) {
            baselines.baseline(
                of: holder, frozen: frozen, startsDead: startsDead(holder.key)
            )
        }, of: holder)
    }

    /// The copies in `baseline(of:)` that differ from their record.
    func baselineCopies(of holder: InventoryHolder) -> ItemCopyState {
        let key = PlacedBaselineKey(
            holder: holder.key, owner: holder.owner, roll: roll(of: holder)
        )
        return plannedCopies.value(for: key) {
            baselines.baselineCopies(
                of: holder, frozen: store.frozenLeveledRoll(of: holder.key)
            )
        }
    }

    /// `baseline` without the embedded weapons its base lost this session.
    private func pruned(
        _ baseline: ReferenceInventoryState, of holder: InventoryHolder
    ) -> ReferenceInventoryState {
        guard
            case let .actor(base) = holder.owner,
            let removed = embeddedWeaponPrunes.removed[base]
        else { return baseline }
        var result = baseline
        for entry in removed {
            let count = min(Int32(entry.count), result.count(of: entry.item))
            guard count > 0 else { continue }
            result = attempt {
                try result.removing(entry.item, count: count, owner: holder.key)
            }?.unequipping(entry.item) ?? result
        }
        return result
    }

    /// The check a reference of `base` makes when its 3D loads with no behaviour graph:
    /// each embedded weapon in the base's `CNTO` whose node the 3D lacks is gone for the
    /// session, from every reference of the base. Once per base.
    public func pruneEmbeddedWeapons(of base: FormID, hasNode: (String) -> Bool) {
        guard !embeddedWeaponPrunes.checked.contains(base) else { return }
        let entries = attempt { try baselines.actors.resolveCarriedItems(base: base).value } ?? []
        let removed = EmbeddedWeaponPrune.removed(
            from: entries,
            embeddedNode: { baselines.items.weapon($0)?.embeddedNode },
            hasNode: hasNode
        )
        embeddedWeaponPrunes.record(removed, for: base)
    }
}

/// One placed owner and the roll its leveled lists took. The roll holds the levels and
/// the script-edit revision, so a change of either derives the baseline again.
nonisolated private struct PlacedBaselineKey: Hashable {
    let holder: ReferenceKey
    let owner: InventoryOwner
    let roll: LeveledRoll
}
