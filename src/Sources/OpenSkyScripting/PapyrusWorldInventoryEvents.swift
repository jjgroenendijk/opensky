// Item and equip events from the world-state journal: every inventory write since the
// last frame, diffed old against new. The two writes of one transfer sit next to each
// other, so each side names the other as its container. See docs/skyrim/scripting/papyrus-world.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.InventoryEvents {
    /// Queues `OnItemAdded`, `OnItemRemoved`, `OnObjectEquipped`, and `OnObjectUnequipped`
    /// for the inventory writes, and the equip events of spells, since the last call. The
    /// first call only sets the cursor.
    @discardableResult
    public func queueInventoryEvents() -> Int {
        let next = bridge.worldState.nextJournalSequence
        defer {
            bridge.runState.inventoryJournalCursor = next
            forgetNotedEntries()
        }
        guard
            let cursor = bridge.runState.inventoryJournalCursor, cursor < next,
            let world = bridge.world else { return 0 }
        let entries = bridge.worldState.journalEntries(since: cursor)
        let changes = entries.filter { $0.kind == .inventory }.compactMap(inventoryChange)
        var spells = entries.compactMap { entry in
            SpellEquipChange(entry).map { (sequence: entry.sequence, holder: entry.key, $0) }
        }[...]
        var queued = 0
        for (index, change) in changes.enumerated() {
            let before = index > 0 ? changes[index - 1] : nil
            let after = index + 1 < changes.count ? changes[index + 1] : nil
            while let spell = spells.first, spell.sequence < change.sequence {
                queued += queueSpellEvents(spell.2, on: spell.holder, in: world)
                spells.removeFirst()
            }
            queued += queueUnequipEvents(change, in: world)
            queued += queueItemEvents(change, before: before, after: after, in: world)
            queued += queueEquipEvents(change, in: world)
        }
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
        queueItemScriptEvent(PapyrusEngineEvents.onRead, base: base, arguments: [])
    }

    /// `OnSell(ObjectReference akSeller)`, which comes before the events of the move.
    public func queueItemSold(base: ReferenceKey, by seller: ReferenceKey) {
        guard let world = bridge.world else { return }
        queueItemScriptEvent(
            PapyrusEngineEvents.onSell, base: base,
            arguments: [.object(world.objectHandle(for: seller))]
        )
    }

    public func queueItemEaten(_ item: FormID, by actor: ReferenceKey) {
        guard let world = bridge.world else { return }
        _ = queueEquipEvent(PapyrusEngineEvents.onObjectEquipped, actor, item, in: world)
        _ = queueOwnEquipEvent(PapyrusEngineEvents.onEquipped, actor, item, in: world)
    }

    /// Queues `name` on the scripts of the item `base` itself. Returns the count.
    @discardableResult
    public func queueItemScriptEvent(
        _ name: String, base: ReferenceKey, arguments: [PapyrusValue]
    ) -> Int {
        guard
            let world = bridge.world, let formIDResolver = bridge.formIDResolver,
            let scripts = bridge.natives.session.itemScripts?(base), !scripts.isEmpty
        else { return 0 }
        return world.scriptEvents.queueItemEvent(
            (name, arguments), base: base, scripts: scripts,
            formIDResolver: formIDResolver
        )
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
            makesItems: bridge.runState.madeItemEntries.contains(where: holds),
            dresses: bridge.runState.outfitEntries.contains(where: holds)
        )
    }

    /// For one move: `OnContainerChanged` on the item, then `OnItemRemoved` on the old
    /// container, then `OnItemAdded` on the new one, which is the next change. An item that
    /// `AddItem` made hears of its first container, with no old one.
    private func queueItemEvents(
        _ change: InventoryChange, before: InventoryChange?, after: InventoryChange?,
        in world: PapyrusWorldRuntime
    ) -> Int {
        var queued = 0
        for (item, delta) in change.countDeltas.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let added = delta > 0
            // The other side of a transfer moved the same count the other way.
            let other = [before, after].compactMap(\.self).first {
                $0.holder != change.holder && $0.countDeltas[item] == -delta
            }
            if added, other == nil, change.dresses {
                continue
            }
            if let base = itemKey(item), let holders = movedBetween(change, other, added: added) {
                queued += queueItemScriptEvent(
                    PapyrusEngineEvents.onContainerChanged, base: base, arguments: [
                        .object(world.objectHandle(for: holders.new)),
                        holders.old.map { .object(world.objectHandle(for: $0)) } ?? .none
                    ]
                )
            }
            let name = added ? PapyrusEngineEvents.onItemAdded : PapyrusEngineEvents.onItemRemoved
            queued += queueInventoryEvent(name, on: (change.holder, item), in: world, [
                formValue(item, in: world), .integer(abs(delta)), .none,
                other.map { .object(world.objectHandle(for: $0.holder)) } ?? .none
            ])
        }
        return queued
    }

    /// The containers of an `OnContainerChanged`. Nil when the item gets none, such as a
    /// destroyed one, or when the other side of the move sends it.
    private func movedBetween(
        _ change: InventoryChange, _ other: InventoryChange?, added: Bool
    ) -> (new: ReferenceKey, old: ReferenceKey?)? {
        if added {
            return other == nil && change.makesItems ? (change.holder, nil) : nil
        }
        return other.map { ($0.holder, change.holder) }
    }

    /// What came off, first the actor's event and then the item's, item by item.
    private func queueUnequipEvents(
        _ change: InventoryChange, in world: PapyrusWorldRuntime
    ) -> Int {
        change.unequipped.reduce(0) { queued, item in
            queued + queueEquipEvent(
                PapyrusEngineEvents.onObjectUnequipped, change.holder, item, in: world
            ) + queueOwnEquipEvent(
                PapyrusEngineEvents.onUnequipped, change.holder, item, in: world
            )
        }
    }

    private func queueEquipEvents(_ change: InventoryChange, in world: PapyrusWorldRuntime) -> Int {
        change.newlyEquipped.reduce(0) { queued, item in
            queued + queueEquipEvent(
                PapyrusEngineEvents.onObjectEquipped, change.holder, item, in: world
            ) + queueOwnEquipEvent(PapyrusEngineEvents.onEquipped, change.holder, item, in: world)
        }
    }

    private func queueEquipEvent(
        _ name: String, _ holder: ReferenceKey, _ item: FormID, in world: PapyrusWorldRuntime
    ) -> Int {
        queueInventoryEvent(name, on: (holder, nil), in: world, [formValue(item, in: world), .none])
    }

    /// `OnEquipped(Actor akActor)` or `OnUnequipped(Actor akActor)` on the item's own scripts.
    private func queueOwnEquipEvent(
        _ name: String, _ holder: ReferenceKey, _ item: FormID, in world: PapyrusWorldRuntime
    ) -> Int {
        itemKey(item).map {
            queueItemScriptEvent(
                name, base: $0, arguments: [.object(world.objectHandle(for: holder))]
            )
        } ?? 0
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

/// One holder's inventory before and after one write.
private struct InventoryChange {
    let sequence: UInt64
    let holder: ReferenceKey
    let old: ReferenceInventoryState
    let new: ReferenceInventoryState
    /// `AddItem` made what arrived.
    let makesItems: Bool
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
}
