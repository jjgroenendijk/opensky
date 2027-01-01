// The item natives a script calls: `AddItem`, `RemoveItem`, `RemoveAllItems`,
// `GetItemCount`, `EquipItem`, `UnequipItem`, `SetOutfit`, and the equipment reads. Each one names
// its holder by
// reference, so the player, a placed actor, and a container all work.
// Rules: docs/skyrim/items/inventory-state.md, "Script item natives".

import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.ScriptItems {
    /// `ObjectReference.AddItem`. False without a holder or for a bad count.
    public func scriptAddItem(_ item: FormID, count: Int32, to key: ReferenceKey) -> Bool {
        guard
            let runtime = coordinator.runtime, let holder = scriptHolder(key),
            count > 0 else { return false }
        do {
            try runtime.inventory.add(
                item, count: count, to: holder,
                copies: runtime.inventory.scripted([], of: item, count: count)
            )
        } catch {
            return false
        }
        scriptNote("Script added \(count) \(coordinator.name(of: item)) to \(holderName(holder)).")
        return true
    }

    /// Dresses the NPC `key` after `AddItem` gave it something.
    public func scriptDressAfterAdd(on key: ReferenceKey) -> InventoryResult<Bool> {
        guard let holder = scriptHolder(key), coordinator.gearRoutine.itemAdded(to: holder)
        else { return InventoryResult(false) }
        return InventoryResult(true, commands: [.equipmentChanged(holder)])
    }

    /// `ObjectReference.RemoveItem`: takes up to `count`, never more than held,
    /// and moves the items to `other` when one is named.
    public func scriptRemoveItem(
        _ item: FormID, count: Int32, from key: ReferenceKey, to other: ReferenceKey?
    ) -> InventoryResult<Bool> {
        guard
            let runtime = coordinator.runtime,
            let holder = scriptHolder(key) else { return InventoryResult(false) }
        let taken = min(count, runtime.inventory.count(of: item, in: holder))
        guard taken > 0 else { return InventoryResult(true) }
        let worn = runtime.inventory.inventory(of: holder).equipped
        let destination = other.flatMap(scriptHolder)
        guard move(item, count: taken, from: holder, to: destination) else {
            return InventoryResult(false)
        }
        let dressed = coordinator.gearRoutine.itemsMoved(
            [item], from: holder, to: destination, wornBefore: worn, removedByScript: true
        )
        return InventoryResult(true, commands: equipmentChanges(holder, dressed))
    }

    /// `ObjectReference.DropObject`: up to `count` land in front of the holder as one
    /// stack. An unloaded holder drops at its stored place.
    /// An item without a model leaves the holder too: its reference has no body.
    /// - Returns: the dropped reference, or nil when nothing was dropped.
    public func scriptDropObject(
        _ item: FormID, count: Int32, from key: ReferenceKey
    ) -> InventoryResult<ReferenceKey?> {
        guard
            let runtime = coordinator.runtime, let holder = droppingHolder(key),
            runtime.inventory.baselines.items.definition(item) != nil,
            let placement = key == .player
            ? coordinator.world.dropPlacement(of: item)
            : coordinator.world.holderDropPlacement(of: key)
        else {
            return InventoryResult(nil)
        }
        let dropped = min(count, runtime.inventory.count(of: item, in: holder))
        let worn = runtime.inventory.inventory(of: holder).equipped
        guard dropped > 0, let spawned = attempt({
            try runtime.drop(item, count: dropped, from: holder, at: placement)
        })
        else { return InventoryResult(nil) }
        if key == .player {
            coordinator.storyEvents?.reportStoryEvent(.dropItem(item, reference: spawned))
        }
        coordinator.gearRoutine.itemsMoved(
            [item], from: holder, to: nil, wornBefore: worn, removedByScript: true
        )
        scriptNote(
            "Script dropped \(dropped) \(coordinator.name(of: item)) from \(holderName(holder))."
        )
        return InventoryResult(spawned, commands: [.equipmentChanged(holder)])
    }

    /// `ObjectReference.RemoveAllItems`: empties the holder, worn outfit pieces too, into
    /// `other` when one is named. With `keepOwnership`, an item without an owner gets the
    /// holder as its owner. Nobody dresses again.
    public func scriptRemoveAllItems(
        from key: ReferenceKey, to other: ReferenceKey?, keepOwnership: Bool = false
    ) -> InventoryResult<Bool> {
        guard
            let runtime = coordinator.runtime,
            let holder = scriptHolder(key) else { return InventoryResult(false) }
        let destination = other.flatMap(scriptHolder)
        let owners = ItemMoveOwners.emptied(
            owner: keepOwnership ? runtime.ownerOfContents(of: holder) : nil
        )
        var hasMoved = false
        for stack in leavingStacks(of: holder, for: other, in: runtime.inventory)
            where move(
                stack.item, count: stack.count, from: holder, to: destination, owners: owners
            )
        {
            hasMoved = true
        }
        scriptNote("Script emptied \(holderName(holder)).")
        return InventoryResult(hasMoved, commands: [.equipmentChanged(holder)])
    }

    /// What `RemoveAllItems` takes. The player's quest items, an item that is not playable, a
    /// bound weapon, and a worn item that a script locked on stay.
    private func leavingStacks(
        of holder: InventoryHolder, for target: ReferenceKey?, in inventory: InventoryRuntime
    ) -> [InventoryStack] {
        let questItems = holder.key == .player
            ? coordinator.world.questItemBases(exceptOfQuestsHolding: target) : []
        let locked = coordinator.equipment?.removalLocks(on: holder) ?? []
        let items = Set(inventory.inventory(of: holder).stacks.map(\.item))
        return items.sorted { $0.rawValue < $1.rawValue }.compactMap { item in
            guard
                !questItems.contains(item),
                inventory.baselines.items.definition(item)?.isPlayable != false,
                coordinator.equipment?.isBound(item) != true
            else { return nil }
            let count = inventory.count(of: item, in: holder) - (locked.contains(item) ? 1 : 0)
            return count > 0 ? InventoryStack(item: item, count: count) : nil
        }
    }

    /// Whether a running quest holds `item` in a Quest Object alias.
    public func isQuestItem(_ item: FormID) -> Bool {
        questItems.contains(item)
    }

    /// A receiver that fills a Quest Object alias of the same quest may have the item.
    public func keepsQuestItem(_ item: FormID, from receiver: ReferenceKey) -> Bool {
        coordinator.world.questItemBases(exceptOfQuestsHolding: receiver).contains(item)
    }

    /// `EquipItem` with "prevent removal" locks an item on, and so does a bound weapon's effect.
    public func isLockedOn(_ item: FormID) -> Bool {
        guard let equipment = coordinator.equipment else { return false }
        return equipment.removalLocks(on: .player).contains(item)
            || equipment.isBound(item) && equipment.equipped(on: .player).contains(item)
    }

    public var questItems: Set<FormID> {
        coordinator.world.questItemBases(exceptOfQuestsHolding: nil)
    }

    /// The items the inventory menu leaves out: the quest items in a real jail.
    public var hiddenItems: Set<FormID> {
        coordinator.world.hidesQuestItems ? questItems : []
    }

    /// `ObjectReference.GetItemCount`. Nil without a holder.
    public func scriptItemCount(_ item: FormID, in key: ReferenceKey) -> Int32? {
        guard let runtime = coordinator.runtime, let holder = scriptHolder(key) else { return nil }
        return runtime.inventory.count(of: item, in: holder)
    }

    /// `Actor.EquipItem`. An actor that does not hold the item is given one first.
    public func scriptEquipItem(
        _ item: FormID, on key: ReferenceKey, preventRemoval: Bool
    ) -> InventoryResult<Bool> {
        guard
            let equipment = coordinator.equipment,
            let holder = scriptHolder(key) else { return InventoryResult(false) }
        if equipment.inventory.count(of: item, in: holder) == 0 {
            guard attempt({ try equipment.inventory.add(item, count: 1, to: holder) }) != nil else {
                return InventoryResult(false)
            }
        }
        if !equipment.equipped(on: holder).contains(item) {
            equipment.inventory.chooseForScript(item, in: holder)
        }
        guard
            !coordinator.world.refusesWornEnchantment(of: item, on: holder),
            attempt({ try equipment.equip(item, on: holder, preventRemoval: preventRemoval) })
            != nil
        else { return InventoryResult(false) }
        scriptNote("Script equipped \(coordinator.name(of: item)) on \(holderName(holder)).")
        return InventoryResult(true, commands: [.equipmentChanged(holder)])
    }

    /// `Form.GetGoldValue`: the item's `DATA` value. Nil for a form that is no item.
    public func scriptGoldValue(of item: FormID) -> Int32? {
        coordinator.runtime?.inventory.baselines.items.definition(item)?.value
    }

    /// `Apparatus.GetQuality`: the `QUAL` value, 0 novice to 4 master. Nil for a form
    /// that is no apparatus, or one without `QUAL`.
    public func scriptApparatusQuality(of item: FormID) -> Int32? {
        let changed = coordinator.runtime?.store
            .component(ApparatusQualityState.self, for: .player)
        if let set = changed?[item] {
            return set
        }
        let apparatus = coordinator.runtime?.inventory.baselines.items.apparatus[item.rawValue]
        return switch apparatus?.quality {
        case .novice?: 0
        case .apprentice?: 1
        case .journeyman?: 2
        case .expert?: 3
        case .master?: 4
        case let .unknown(value)?: value
        case nil: nil
        }
    }

    /// `Apparatus.SetQuality`. False for a form that is no apparatus.
    public func scriptSetApparatusQuality(_ quality: Int32, of item: FormID) -> Bool {
        guard
            let runtime = coordinator.runtime,
            runtime.inventory.baselines.items.apparatus[item.rawValue] != nil
        else { return false }
        var state = runtime.store.component(ApparatusQualityState.self, for: .player)
            ?? ApparatusQualityState()
        state[item] = quality
        runtime.store.set(state, for: .player)
        return true
    }

    /// `Actor.IsEquipped`. Nil without a holder.
    public func scriptIsEquipped(_ item: FormID, on key: ReferenceKey) -> Bool? {
        guard
            let equipment = coordinator.equipment,
            let holder = scriptHolder(key) else { return nil }
        return equipment.isEquipped(item, on: holder)
    }

    /// `Actor.GetEquippedWeapon(abLeftHand)`. A two-handed weapon is in the right hand.
    /// The outer nil means no holder; the inner nil means an empty hand.
    public func scriptEquippedWeapon(on key: ReferenceKey, leftHand: Bool) -> FormID?? {
        guard
            let equipment = coordinator.equipment,
            let holder = scriptHolder(key) else { return nil }
        let catalog = equipment.catalog
        let hands = WornWeapons.resolve(
            in: equipment.equipped(on: holder), leftHand: equipment.leftHand(on: holder)
        ) { catalog.item($0).flatMap { $0.isWeapon ? $0.occupancy.hands : nil } }
        return .some(leftHand ? hands.left : hands.right)
    }

    /// `Actor.GetEquippedShield`: the worn armour in biped slot 39.
    public func scriptEquippedShield(on key: ReferenceKey) -> FormID?? {
        guard
            let equipment = coordinator.equipment,
            let holder = scriptHolder(key) else { return nil }
        return .some(equipment.equipped(on: holder).first {
            equipment.occupancy(of: $0).slots.contains(.shield)
        })
    }

    /// `Actor.UnequipAll`. The items stay in the inventory.
    public func scriptUnequipAll(on key: ReferenceKey) -> InventoryResult<Bool> {
        guard
            let equipment = coordinator.equipment,
            let holder = scriptHolder(key) else { return InventoryResult(false) }
        let changed = equipment.unequipAll(on: holder)
        return InventoryResult(true, commands: changed ? [.equipmentChanged(holder)] : [])
    }

    /// `Actor.UnequipItem`. Unequipping what is not worn changes nothing.
    public func scriptUnequipItem(_ item: FormID, on key: ReferenceKey) -> InventoryResult<Bool> {
        guard
            let equipment = coordinator.equipment,
            let holder = scriptHolder(key) else { return InventoryResult(false) }
        let changed = equipment.unequip(item, on: holder, forced: true)
        return InventoryResult(true, commands: changed ? [.equipmentChanged(holder)] : [])
    }

    /// `Actor.UnequipItemSlot(aiSlot)`: takes off every worn item that covers biped slot
    /// `aiSlot`, 30 to 61. The items stay in the inventory.
    public func scriptUnequipSlot(_ slot: Int32, on key: ReferenceKey) -> InventoryResult<Bool> {
        guard
            (30 ... 61).contains(slot), let equipment = coordinator.equipment,
            let holder = scriptHolder(key)
        else {
            return InventoryResult(false)
        }
        let mask = BodySlots(rawValue: 1 << UInt32(slot - 30))
        let worn = equipment.equipped(on: holder).filter {
            !equipment.occupancy(of: $0).slots.isDisjoint(with: mask)
        }
        for item in worn {
            _ = equipment.unequip(item, on: holder)
        }
        return InventoryResult(true, commands: worn.isEmpty ? [] : [.equipmentChanged(holder)])
    }

    /// `Actor.SetOutfit`: the old outfit's copies are destroyed, and the new outfit is given
    /// and put on. The same outfit as now changes nothing.
    public func scriptSetOutfit(_ outfit: FormID, on key: ReferenceKey) -> InventoryResult<Bool> {
        changeOutfit(.worn, to: outfit, on: key)
    }

    /// `Actor.SetOutfit` with `abSleepOutfit`: the same steps with the sleep outfit. The next
    /// run of the gear routine puts the default outfit back on.
    public func scriptSetSleepOutfit(
        _ outfit: FormID, on key: ReferenceKey
    ) -> InventoryResult<Bool> {
        changeOutfit(.sleep, to: outfit, on: key)
    }

    /// False for a holder or an outfit that is not found.
    private func changeOutfit(
        _ slot: OutfitSlot, to outfit: FormID, on key: ReferenceKey
    ) -> InventoryResult<Bool> {
        guard
            let inventory = coordinator.equipment?.inventory, let holder = scriptHolder(key),
            inventory.baselines.outfitStacks(outfit, roll: inventory.roll(of: holder)) != nil
        else { return InventoryResult(false) }
        guard coordinator.gearRoutine.changeOutfit(slot, to: outfit, of: holder) else {
            return InventoryResult(true)
        }
        inventory.addScriptsToItems(of: holder)
        scriptNote("Script set the outfit of \(holderName(holder)).")
        return InventoryResult(true, commands: [.equipmentChanged(holder)])
    }

    /// The plugin inventory of a resident holder, for a diff against its first write.
    public func scriptBaselineInventory(of key: ReferenceKey) -> ReferenceInventoryState? {
        guard let runtime = coordinator.runtime, let holder = scriptHolder(key) else { return nil }
        return runtime.inventory.baseline(of: holder)
    }

    /// The step that gives numbers. False when `key` holds no items or is not resident.
    public func scriptAddScripts(toItemsOf key: ReferenceKey) -> Bool {
        guard
            let runtime = coordinator.runtime, let holder = scriptHolder(key)
        else { return false }
        if
            case let .container(base) = holder.owner,
            runtime.inventory.baselines.items.container(base) == nil
        {
            return false
        }
        runtime.inventory.addScriptsToItems(of: holder)
        return true
    }

    /// The player, a resident actor, or any other resident reference as a container.
    func scriptHolder(_ key: ReferenceKey) -> InventoryHolder? {
        guard key != .player else { return .player }
        guard
            let references = coordinator.runtime?.references,
            let entry = references.referenceEntry(key: key)
        else {
            return nil
        }
        return Self.holder(of: entry, in: references.cellLocation(of: entry.key))
    }

    /// `scriptHolder`, or the same for a placed reference whose cell is not loaded.
    private func droppingHolder(_ key: ReferenceKey) -> InventoryHolder? {
        if let resident = scriptHolder(key) {
            return resident
        }
        return coordinator.runtime?.references?.pluginPlacement(of: key).flatMap {
            Self.holder(of: $0.entry, in: $0.home)
        }
    }

    private static func holder(
        of entry: RuntimeReferenceEntry, in cell: CellSceneLocation?
    ) -> InventoryHolder? {
        if let actor = entry.placedActor {
            return InventoryHolder(key: entry.key, owner: .actor(base: actor.base), cell: cell)
        }
        return entry.placedReference.map {
            InventoryHolder(key: entry.key, owner: .container(base: $0.base), cell: cell)
        }
    }

    private func move(
        _ item: FormID, count: Int32, from source: InventoryHolder,
        to destination: InventoryHolder?, owners: ItemMoveOwners = .kept
    ) -> Bool {
        guard let runtime = coordinator.runtime else { return false }
        do {
            if let destination, destination.key != source.key {
                try runtime.inventory.transfer(
                    item, count: count, from: source, to: destination, owners: owners
                )
            } else {
                try runtime.inventory.remove(item, count: count, from: source)
            }
            return true
        } catch {
            return false
        }
    }

    /// The holder whose items moved, and the actor that dressed again when it is another.
    func equipmentChanges(
        _ holder: InventoryHolder, _ dressed: InventoryHolder?
    ) -> [InventoryCommand] {
        ([holder] + [dressed].compactMap(\.self).filter { $0.key != holder.key })
            .map(InventoryCommand.equipmentChanged)
    }

    private func holderName(_ holder: InventoryHolder) -> String {
        holder.key == .player ? "the player" : InventoryCore.actorName(holder)
    }

    private func scriptNote(_ text: String) {
        _ = coordinator.note(.script(text))
    }
}
