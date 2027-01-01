// Item and equip events from the world-state journal: every inventory write since the
// last frame, diffed old against new. The two writes of one transfer sit next to each
// other, so each side names the other as its container. See docs/skyrim/scripting/papyrus-world.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.InventoryEvents {
    /// Queues `OnItemAdded`, `OnItemRemoved`, `OnObjectEquipped`, and `OnObjectUnequipped`
    /// for the inventory writes, and the equip events of spells, since the last call. The
    /// first call only sets the cursor.
    @discardableResult
    public func queueInventoryEvents() -> Int {
        guard let cursor = bridge.runState.inventoryJournalCursor else {
            bridge.itemScripts.startAll()
            skipInventoryJournal()
            return 0
        }
        let next = bridge.worldState.nextJournalSequence
        defer {
            bridge.runState.inventoryJournalCursor = next
            forgetNotedEntries()
        }
        guard cursor < next, let world = bridge.world else { return 0 }
        let entries = bridge.worldState.journalEntries(since: cursor)
        var batch = bridge.itemScripts.begin(entries)
        let changes = entries.filter { $0.kind == .inventory }.compactMap(inventoryChange)
        var spells = entries.compactMap { entry in
            SpellEquipChange(entry).map { (sequence: entry.sequence, holder: entry.key, $0) }
        }[...]
        var queued = 0
        let partners = InventoryChange.partners(in: changes)
        for (index, change) in changes.enumerated() {
            while let spell = spells.first, spell.sequence < change.sequence {
                queued += queueSpellEvents(spell.2, on: spell.holder, in: world)
                spells.removeFirst()
            }
            let next = changes[(index + 1)...].first { $0.holder == change.holder }?.sequence
            queued += queueUnequipEvents(change, in: world, batch)
            queued += queueItemEvents(
                change, partners: partners[index].mapValues { changes[$0] }, batch: &batch
            )
            queued += queueEquipEvents(change, until: next ?? .max, in: world, batch)
        }
        queued += bridge.itemScripts.finish(batch)
        return spells.reduce(queued) { $0 + queueSpellEvents($1.2, on: $1.holder, in: world) }
    }

    private func queueSpellEvents(
        _ change: SpellEquipChange, on holder: ReferenceKey, in world: PapyrusWorldRuntime
    ) -> Int {
        let events = change.unequipped.map { (PapyrusEngineEvents.onObjectUnequipped, $0) }
            + change.equipped.map { (PapyrusEngineEvents.onObjectEquipped, $0) }
        return events.reduce(0) { queued, event in
            queued + queueInventoryEvent(
                event.0, on: (holder, nil), in: world,
                [.object(world.objectHandle(for: event.1)), .none]
            )
        }
    }

    public func queueItemRead(base: ReferenceKey) {
        bridge.localFormID(of: base).map(bridge.itemScripts.queueRead)
    }

    /// `OnSell(ObjectReference akSeller)` comes with the events of the move, before them.
    public func queueItemSold(base: ReferenceKey, by seller: ReferenceKey) {
        bridge.runState.soldItems.append(ItemSale(item: base, seller: seller))
    }

    public func queueItemEaten(_ item: FormID, by actor: ReferenceKey) {
        guard let world = bridge.world else { return }
        _ = queueEquipEvent(PapyrusEngineEvents.onObjectEquipped, actor, item, in: world)
        bridge.itemScripts.queueUsedUp(item, by: actor)
    }

    /// Runs an `AddItem` that makes new items, so their scripts hear of their container.
    func makingItems<Result>(_ body: () -> Result) -> Result {
        let start = bridge.worldState.nextJournalSequence
        defer {
            bridge.runState.madeItemEntries.append(start ..< bridge.worldState.nextJournalSequence)
        }
        return body()
    }

    /// Runs a `SetOutfit`, whose new pieces arrive with no `OnItemAdded`.
    func dressing<Result>(_ body: () -> Result) -> Result {
        let start = bridge.worldState.nextJournalSequence
        defer {
            bridge.runState.outfitEntries.append(start ..< bridge.worldState.nextJournalSequence)
        }
        return body()
    }

    private func forgetNotedEntries() {
        bridge.runState.madeItemEntries = []
        bridge.runState.outfitEntries = []
        bridge.runState.soldItems = []
    }

    /// Starts the next read at the journal's end, so a load is not read as item moves.
    public func skipInventoryJournal() {
        bridge.runState.inventoryJournalCursor = bridge.worldState.nextJournalSequence
        forgetNotedEntries()
    }

    private func inventoryChange(_ entry: WorldStateJournalEntry) -> InventoryChange? {
        let baseline = { [inventory = bridge.ports.inventory] in
            inventory?.baselineInventory(of: entry.key)
        }
        guard
            let old = entry.oldValue.flatMap(ReferenceInventoryState.init(erased:)) ?? baseline(),
            let new = entry.newValue.flatMap(ReferenceInventoryState.init(erased:)) ?? baseline()
        else { return nil }
        let holds = { (range: Range<UInt64>) in range.contains(entry.sequence) }
        return InventoryChange(
            sequence: entry.sequence, holder: entry.key, old: old, new: new,
            dresses: bridge.runState.outfitEntries.contains(where: holds)
        )
    }

    /// `partners` holds the other side of each item's transfer. The side that wrote first
    /// sends the events of both (docs/skyrim/scripting/script-lifetime.md#a-move-of-several-units).
    private func queueItemEvents(
        _ change: InventoryChange, partners: [FormID: InventoryChange],
        batch: inout ItemScriptBatch
    ) -> Int {
        var queued = 0
        for (item, delta) in change.countDeltas.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            if let partner = partners[item] {
                guard change.sequence < partner.sequence else { continue }
                let (giver, receiver) = delta < 0 ? (change, partner) : (partner, change)
                queued += queueTransfer(of: item, from: giver, to: receiver, in: &batch)
                continue
            }
            if delta > 0, change.dresses {
                continue
            }
            let reference = delta > 0
                ? persistentReference(of: batch.arrivals(of: item, in: change, bridge).first?.copy)
                : batch.dropped(item, after: change.sequence, bridge)
            queued += bridge.itemScripts.queueMoves(of: item, on: change.holder, in: &batch)
            queued += queueItemEvent(
                ItemNotice(item: item, count: abs(delta), reference: reference),
                isAdded: delta > 0, on: change.holder, other: nil
            )
        }
        return queued
    }

    /// The plain units in one set of events, and then a set for each separate copy.
    private func queueTransfer(
        of item: FormID, from giver: InventoryChange, to receiver: InventoryChange,
        in batch: inout ItemScriptBatch
    ) -> Int {
        let count = receiver.countDeltas[item] ?? 0
        let known = batch.copies(of: giver.holder, before: giver.sequence, bridge)
            .scripts(of: item, held: giver.old.count(of: item))
        // A number the receiver gave a plain unit after the move does not split the move.
        let copies = batch.arrivals(of: item, in: receiver, bridge)
            .filter { $0.copy.script.map(known.contains) ?? true }
        let plain = count - copies.reduce(0) { $0 + $1.count }
        var queued = 0
        var notices = copies.map {
            ItemNotice(item: item, count: $0.count, reference: persistentReference(of: $0.copy))
        }
        var scripts = copies.map(\.copy.script)
        if plain > 0 {
            notices.insert(ItemNotice(item: item, count: plain, reference: nil), at: 0)
            scripts.insert(nil, at: 0)
        }
        for (notice, script) in zip(notices, scripts) {
            if let script {
                queued += bridge.itemScripts.queueMove(of: script, in: &batch)
            }
            queued += queueItemEvent(
                notice, isAdded: false, on: giver.holder, other: receiver.holder
            )
            queued += queueItemEvent(
                notice, isAdded: true, on: receiver.holder, other: giver.holder
            )
        }
        return queued
    }

    private func persistentReference(of copy: ItemCopy?) -> ReferenceKey? {
        copy?.reference.map(\.key).flatMap { key in
            bridge.ports.references?.pluginPlacement(of: key)?.entry.isPersistent == true
                ? key : nil
        }
    }

    private func queueItemEvent(
        _ notice: ItemNotice, isAdded: Bool, on holder: ReferenceKey, other: ReferenceKey?
    ) -> Int {
        guard let world = bridge.world else { return 0 }
        let name = isAdded ? PapyrusEngineEvents.onItemAdded : PapyrusEngineEvents.onItemRemoved
        return queueInventoryEvent(name, on: (holder, notice.item), in: world, [
            formValue(notice.item, in: world), .integer(notice.count),
            notice.reference.map { .object(world.objectHandle(for: $0)) } ?? .none,
            other.map { .object(world.objectHandle(for: $0)) } ?? .none
        ])
    }

    /// What came off, first the actor's event and then the item's, item by item.
    private func queueUnequipEvents(
        _ change: InventoryChange, in world: PapyrusWorldRuntime, _ batch: ItemScriptBatch
    ) -> Int {
        change.unequipped.reduce(0) { queued, item in
            queued + queueEquipEvent(
                PapyrusEngineEvents.onObjectUnequipped, change.holder, item, in: world
            ) + bridge.itemScripts.queueWornEvent(
                PapyrusEngineEvents.onUnequipped, of: item, on: change.holder,
                copy: batch.copies(of: change.holder, before: change.sequence, bridge)
                    .bestCopy(of: item, held: change.old.count(of: item))
            )
        }
    }

    /// The copies are written after the inventory, so the worn one is known just before the
    /// holder's next change, `end`.
    private func queueEquipEvents(
        _ change: InventoryChange, until end: UInt64, in world: PapyrusWorldRuntime,
        _ batch: ItemScriptBatch
    ) -> Int {
        change.newlyEquipped.reduce(0) { queued, item in
            queued + queueEquipEvent(
                PapyrusEngineEvents.onObjectEquipped, change.holder, item, in: world
            ) + bridge.itemScripts.queueWornEvent(
                PapyrusEngineEvents.onEquipped, of: item, on: change.holder,
                copy: batch.copies(of: change.holder, before: end, bridge)
                    .bestCopy(of: item, held: change.new.count(of: item))
            )
        }
    }

    private func queueEquipEvent(
        _ name: String, _ holder: ReferenceKey, _ item: FormID, in world: PapyrusWorldRuntime
    ) -> Int {
        queueInventoryEvent(name, on: (holder, nil), in: world, [formValue(item, in: world), .none])
    }

    /// Queues on each instance on `holder` that handles `name`. An item event also needs
    /// the item to pass the instance's filters.
    private func queueInventoryEvent(
        _ name: String, on target: (holder: ReferenceKey, item: FormID?),
        in world: PapyrusWorldRuntime,
        _ arguments: [PapyrusValue]
    ) -> Int {
        let (holder, item) = target
        let itemKey = item.flatMap(itemKey)
        var queued = 0
        for key in world.instanceKeys(on: holder) where world.scriptEvents.definesFunction(
            name,
            key: key
        ) {
            if item != nil, !passesInventoryFilters(itemKey, instance: key) {
                continue
            }
            world.enqueue(PapyrusScriptEvent(target: key, functionName: name, arguments: arguments))
            queued += 1
        }
        return queued
    }

    private func itemKey(_ item: FormID) -> ReferenceKey? {
        bridge.formIDResolver.flatMap { ReferenceKey.resolve(item, using: $0) }
    }

    private func formValue(_ item: FormID, in world: PapyrusWorldRuntime) -> PapyrusValue {
        itemKey(item).map { .object(world.objectHandle(for: $0)) } ?? .none
    }
}

/// What one `OnItemAdded` or `OnItemRemoved` tells.
private struct ItemNotice {
    let item: FormID
    let count: Int32
    let reference: ReferenceKey?
}
