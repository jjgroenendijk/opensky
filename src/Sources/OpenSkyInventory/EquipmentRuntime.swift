// Equip and unequip: one journalled write on the owner's inventory component.
// Equipping unequips every conflict (`EquipmentOccupancy.conflicts(with:)`), so
// no two items claim a slot or hand. Writes go through
// `InventoryRuntime.setEquipped`. Equipping an item not held, or one with no
// slots, is a typed failure, and so is one that would take off an item a script
// locked on. See docs/skyrim/items/inventory-state.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState

/// Equips and unequips items on top of an `InventoryRuntime`.
public struct EquipmentRuntime: EquipmentAccess, Sendable {
    public let inventory: InventoryRuntime
    public let catalog: EquipmentCatalog

    // MARK: - Reading

    /// `holder`'s equipped set, from its runtime component when it has one and
    /// from its plugin baseline when it does not.
    public func equipped(on holder: InventoryHolder) -> [FormID] {
        inventory.inventory(of: holder).equipped
    }

    public func isEquipped(_ item: FormID, on holder: InventoryHolder) -> Bool {
        inventory.inventory(of: holder).isEquipped(item)
    }

    /// What `item` occupies, for a caller that wants to explain a conflict
    /// before causing one.
    public func occupancy(of item: FormID) -> EquipmentOccupancy {
        catalog.occupancy(of: item)
    }

    // MARK: - Mutating

    /// Equips `item` on `holder`, unequipping its conflicts. The whole new set is
    /// computed first, so a refusal writes nothing and success is one journal entry.
    /// - Returns: what changed, including the displaced items.
    /// - Throws: `EquipmentError.notHeld`, `EquipmentError.notEquippable`,
    ///   `EquipmentError.cannotRemove`.
    @discardableResult
    public func equip(_ item: FormID, on holder: InventoryHolder) throws -> EquipmentChange {
        try equip(item, on: holder, hand: .rightHand)
    }

    /// Equips `item` and, with `preventRemoval`, locks it on, as `EquipItem` does with
    /// `abPreventRemoval`.
    @discardableResult
    public func equip(
        _ item: FormID, on holder: InventoryHolder, preventRemoval: Bool
    ) throws -> EquipmentChange {
        let change = try equip(item, on: holder)
        if preventRemoval {
            setLocks(removalLocks(on: holder) + [item], on: holder)
        }
        return change
    }

    /// The worn items a script locked on.
    public func removalLocks(on holder: InventoryHolder) -> [FormID] {
        let state = inventory.inventory(of: holder)
        return (inventory.store.component(ReferenceRemovalLocks.self, for: holder.key)?.items ?? [])
            .filter(state.isEquipped)
    }

    private func setLocks(_ items: [FormID], on holder: InventoryHolder) {
        if items.isEmpty {
            inventory.store.reset(.removalLocks, for: holder.key)
        } else {
            inventory.store.set(
                ReferenceRemovalLocks(items: items), for: holder.key, in: holder.cell
            )
        }
    }

    /// Equips `item` into `hand`. Only a one-handed weapon goes to the left hand; any
    /// other item ignores the hand.
    @discardableResult
    public func equip(
        _ item: FormID, on holder: InventoryHolder, hand: HandSlots
    ) throws -> EquipmentChange {
        let state = inventory.inventory(of: holder)
        guard state.count(of: item) > 0 else {
            throw EquipmentError.notHeld(item: item, owner: holder.key)
        }
        let incoming = catalog.occupancy(of: item)
        guard !incoming.isEmpty else {
            throw EquipmentError.notEquippable(item: item)
        }
        let toLeft = hand == .leftHand && incoming.hands == .rightHand
            && catalog.item(item)?.isWeapon == true
        let result = HandEquip.equip(item, toLeft: toLeft, in: state, occupancy: catalog.occupancy)
        if let locked = result.displaced.first(where: removalLocks(on: holder).contains) {
            throw EquipmentError.cannotRemove(item: locked)
        }
        let changed = inventory.setEquipped(
            result.equipped, leftHand: result.leftHand, on: holder
        )
        return EquipmentChange(unequipped: result.displaced, changed: changed)
    }

    /// Takes worn weapons and shields out of `hands`. A pair of one weapon loses only
    /// the copy in an emptied hand.
    /// - Returns: the items no longer worn at all.
    @discardableResult
    public func emptyHands(_ hands: HandSlots, on holder: InventoryHolder) -> [FormID] {
        let state = inventory.inventory(of: holder)
        let result = HandEquip.emptying(hands, in: state, occupancy: catalog.occupancy)
        inventory.setEquipped(result.equipped, leftHand: result.leftHand, on: holder)
        return result.displaced
    }

    /// Every hand a worn item holds.
    public func heldHands(on holder: InventoryHolder) -> HandSlots {
        let state = inventory.inventory(of: holder)
        return state.equipped.reduce(into: HandSlots()) {
            $0.formUnion(HandEquip.held(
                $1, occupancy: catalog.occupancy(of: $1), leftHand: state.leftHand
            ))
        }
    }

    /// The weapon in `holder`'s left hand, or nil.
    public func leftHand(on holder: InventoryHolder) -> LeftHandHold? {
        inventory.inventory(of: holder).leftHand
    }

    /// Unequips `item` on `holder`; unequipping what is not worn is not an error. A bound
    /// weapon that is put away also leaves the inventory, one of it. An item a script
    /// locked on stays, unless `forced`, as a script's `UnequipItem` is; that clears it.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    public func unequip(_ item: FormID, on holder: InventoryHolder) -> Bool {
        unequip(item, on: holder, forced: false)
    }

    /// A forced unequip, as a script's, also takes off a locked item and clears its lock.
    public func unequip(_ item: FormID, on holder: InventoryHolder, forced: Bool) -> Bool {
        let locks = removalLocks(on: holder)
        if locks.contains(item) {
            guard forced else { return false }
            setLocks(locks.filter { $0 != item }, on: holder)
        }
        let changed = inventory.unequip(item, on: holder)
        if changed, isBound(item) {
            _ = attempt { try inventory.remove(item, count: 1, from: holder) }
        }
        return changed
    }

    /// Unequips everything `holder` wears except its bound weapons, which the game's bulk
    /// unequip leaves alone.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    public func unequipAll(on holder: InventoryHolder) -> Bool {
        unequipAll(on: holder, keeping: [])
    }

    /// The same, but the items of `kept` stay on.
    @discardableResult
    func unequipAll(on holder: InventoryHolder, keeping kept: [FormID]) -> Bool {
        let worn = inventory.inventory(of: holder).equipped
        // The hands forget first, so nothing comes back (docs/skyrim/items/hands.md).
        if var memory = inventory.store.component(HandMemoryState.self, for: holder.key) {
            memory.remembered = HeldForms()
            inventory.store.set(memory, for: holder.key, in: holder.cell)
        }
        return inventory.setEquipped(
            worn.filter { isBound($0) || kept.contains($0) }, on: holder
        )
    }

    /// The `WEAP` flags-2 bound weapon bit.
    func isBound(_ item: FormID) -> Bool {
        catalog.item(item)?.weaponFlags.contains(.boundWeapon) == true
    }

    public init(inventory: InventoryRuntime, catalog: EquipmentCatalog) {
        self.inventory = inventory
        self.catalog = catalog
    }
}
