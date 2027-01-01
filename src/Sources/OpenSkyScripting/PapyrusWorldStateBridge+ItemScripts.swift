// Follows the script instances of inventory items through the journal of item copies, and
// sends `OnSell` and `OnContainerChanged` to them. See
// docs/skyrim/scripting/script-lifetime.md#a-scripted-item.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// A sale since the last read of the journal.
struct ItemSale: Equatable {
    let item: ReferenceKey
    let seller: ReferenceKey
}

extension PapyrusWorldStateBridge {
    var itemScripts: ItemScripts {
        ItemScripts(bridge: self)
    }

    struct ItemScripts {
        let bridge: PapyrusWorldStateBridge
    }
}

extension PapyrusWorldStateBridge.ItemScripts {
    /// Starts the scripts of every item an inventory holds now, at the start of play and
    /// after a load.
    func startAll() {
        bridge.ports.inventory?.addScriptsToItems(of: .player)
        bridge.runState.heldItems = []
        for holder in bridge.worldState.sortedDirtyKeys() {
            let state = bridge.worldState.component(ItemCopyState.self, for: holder)
            for (key, held) in ItemScriptMove.scripted(state?.erased)
                .sorted(by: { $0.key < $1.key })
                where !isItem(held.item, inWorldAs: holder)
            {
                bridge.runState.heldItems.insert(key)
                guard let item = item(key, held.item, source: held.source) else { continue }
                bridge.world?.itemScripts.start(item)
            }
        }
    }

    /// Makes the instances of new copies, before any event of the batch.
    func begin(_ entries: [WorldStateJournalEntry]) -> ItemScriptBatch {
        var moves = ItemScriptMove.moves(in: entries)
        for index in moves.indices {
            let move = moves[index]
            if let old = move.old, isItem(move.item, inWorldAs: old) {
                moves[index].old = nil
            }
            guard let holder = move.new, !isItem(move.item, inWorldAs: holder) else { continue }
            bridge.runState.heldItems.insert(move.key)
            takeFromWorld(move)
            if let item = item(of: move) {
                bridge.world?.itemScripts.start(item)
            }
        }
        return ItemScriptBatch(moves: moves, entries: entries)
    }

    /// Sends the events of the copies of `item` that `holder` gave or got, once per copy.
    func queueMoves(
        of item: FormID, on holder: ReferenceKey, in batch: inout ItemScriptBatch
    ) -> Int {
        var queued = 0
        batch.moves.removeAll { move in
            guard move.item == item, move.old == holder || move.new == holder else { return false }
            queued += queueEvents(of: move)
            return true
        }
        return queued
    }

    /// Sends the events of the copy that `script` names.
    func queueMove(of script: ReferenceKey, in batch: inout ItemScriptBatch) -> Int {
        guard let index = batch.moves.firstIndex(where: { $0.key == script }) else { return 0 }
        return queueEvents(of: batch.moves.remove(at: index))
    }

    /// Sends what no inventory write asked for.
    func finish(_ batch: ItemScriptBatch) -> Int {
        bridge.runState.soldItems = []
        return batch.moves.reduce(0) { $0 + queueEvents(of: $1) }
    }

    /// Queues `name` on `worn`, the copy of `item` that `holder` puts on or takes off. A plain
    /// copy has no scripts, so nobody hears it.
    func queueWornEvent(
        _ name: String, of item: FormID, on holder: ReferenceKey, copy worn: ItemCopy?
    ) -> Int {
        guard let worn else { return 0 }
        return queue(name, [handle(holder)], on: worn, of: item)
    }

    /// `OnRead` on the copy the player reads, which is the best one.
    func queueRead(_ item: FormID) {
        let state = bridge.worldState.component(ItemCopyState.self, for: .player)
        let inventory = bridge.worldState.component(ReferenceInventoryState.self, for: .player)
        guard
            let copy = state?.bestCopy(of: item, held: inventory?.count(of: item) ?? 0)
        else { return }
        _ = queue(PapyrusEngineEvents.onRead, [], on: copy, of: item)
    }

    /// `OnEquipped` on the copy of `item` that `actor` just used up.
    func queueUsedUp(_ item: FormID, by actor: ReferenceKey) {
        guard
            let cursor = bridge.runState.inventoryJournalCursor,
            let write = bridge.worldState.journalEntries(since: cursor)
                .last(where: { $0.kind == .itemCopies && $0.key == actor })
        else { return }
        let left = ItemScriptMove.scripted(write.newValue)
        for (key, held) in ItemScriptMove.scripted(write.oldValue)
            .sorted(by: { $0.key < $1.key }) where held.item == item && left[key] == nil
        {
            guard let used = self.item(key, item, source: held.source) else { continue }
            bridge.world?.itemScripts.queue(
                PapyrusEngineEvents.onEquipped, [handle(actor)], on: used
            )
        }
    }

    /// Who holds the item whose scripts go by `script`.
    func holder(of script: ReferenceKey) -> ReferenceKey? {
        guard bridge.runState.heldItems.contains(script) else { return nil }
        return bridge.worldState.sortedDirtyKeys().first { holder in
            let state = bridge.worldState.component(ItemCopyState.self, for: holder)
            return ItemScriptMove.scripted(state?.erased)[script] != nil
        }
    }

    /// Whether `receiver` is an item in an inventory with no reference behind it. Only an
    /// item from a persistent reference still has one.
    func hasNoObject(_ receiver: PapyrusObjectHandle) -> Bool {
        guard
            !bridge.runState.heldItems.isEmpty,
            let key = bridge.world?.keysByHandle[receiver]?.reference, case .generated = key
        else { return false }
        return bridge.runState.heldItems.contains(key)
    }
}

extension PapyrusWorldStateBridge.ItemScripts {
    private func queueEvents(of move: ItemScriptMove) -> Int {
        guard let world = bridge.world, let item = item(of: move) else { return 0 }
        let changed = PapyrusEngineEvents.onContainerChanged
        if let holder = move.new, !isItem(move.item, inWorldAs: holder) {
            guard let old = move.old else {
                // A first number for units a holder has already sends no event.
                guard move.source != nil || isMade(move) else { return 0 }
                return world.itemScripts.queue(changed, [handle(holder), .none], on: item)
            }
            return queueSale(of: item, move.item, from: old)
                + world.itemScripts.queue(changed, [handle(holder), handle(old)], on: item)
        }
        guard let old = move.old else { return 0 }
        bridge.runState.heldItems.remove(move.key)
        if let reference = move.new {
            world.itemScripts.move(item, to: reference)
            forgetScript(of: move.item, on: reference)
            let dropped = PapyrusScriptedItem(
                key: reference, scripts: item.scripts, resolver: item.resolver
            )
            return world.itemScripts.queue(changed, [.none, handle(old)], on: dropped)
        }
        guard isInWorld(move.key) else {
            world.itemScripts.end(item)
            return 0
        }
        return world.itemScripts.queue(changed, [.none, handle(old)], on: item)
    }

    private func queueSale(
        of item: PapyrusScriptedItem, _ base: FormID, from seller: ReferenceKey
    ) -> Int {
        guard
            let base = bridge.referenceKey(forFormID: base),
            bridge.runState.soldItems.contains(ItemSale(item: base, seller: seller))
        else { return 0 }
        return bridge.world?.itemScripts.queue(
            PapyrusEngineEvents.onSell, [handle(seller)], on: item
        ) ?? 0
    }

    private func queue(
        _ name: String, _ arguments: [PapyrusValue], on copy: ItemCopy, of item: FormID
    ) -> Int {
        guard
            let key = copy.script, let item = self.item(key, item, source: copy.reference?.key)
        else { return 0 }
        return bridge.world?.itemScripts.queue(name, arguments, on: item) ?? 0
    }

    /// The instances of a picked-up reference go to the item.
    private func takeFromWorld(_ move: ItemScriptMove) {
        guard move.old == nil, let source = move.source, let world = bridge.world else { return }
        world.itemScripts.leaveWorld(source)
        guard source != move.key, let item = item(source, move.item, source: source) else {
            return
        }
        world.itemScripts.move(item, to: move.key)
    }

    private func forgetScript(of item: FormID, on reference: ReferenceKey) {
        guard
            let state = bridge.worldState.component(ItemCopyState.self, for: reference)
        else { return }
        bridge.worldState.set(
            state.removingScripts(of: item), for: reference,
            in: bridge.cellLocation(of: reference)
        )
    }

    private func item(of move: ItemScriptMove) -> PapyrusScriptedItem? {
        item(move.key, move.item, source: move.source)
    }

    /// A placed reference can have scripts of its own beside those of its base.
    private func item(
        _ key: ReferenceKey, _ item: FormID, source: ReferenceKey?
    ) -> PapyrusScriptedItem? {
        guard
            let resolver = bridge.formIDResolver,
            let base = ReferenceKey.resolve(item, using: resolver)
        else { return nil }
        let placed = source.flatMap { bridge.ports.references?.pluginPlacement(of: $0) }?.entry
        let scripts = placed.map(\.scripts) ?? bridge.natives.session.itemScripts?(base) ?? []
        return PapyrusScriptedItem(
            key: key, scripts: scripts.filter { !$0.isRemoved }, resolver: resolver
        )
    }

    private func isMade(_ move: ItemScriptMove) -> Bool {
        guard let arrival = move.arrival else { return false }
        return bridge.runState.madeItemEntries.contains { $0.contains(arrival) }
    }

    /// Whether `reference` is a loose `item` and not a holder.
    private func isItem(_ item: FormID, inWorldAs reference: ReferenceKey) -> Bool {
        let spawned = bridge.worldState.component(ReferenceSpawnState.self, for: reference)
        return (spawned?.base ?? bridge.baseObject(of: reference)) == item
    }

    private func isInWorld(_ reference: ReferenceKey) -> Bool {
        if case .generated = reference {
            return bridge.worldState.component(ReferenceSpawnState.self, for: reference) != nil
        }
        return bridge.worldState.component(ReferenceDeletionState.self, for: reference)?
            .isDeleted != true
    }

    private func handle(_ key: ReferenceKey) -> PapyrusValue {
        bridge.world.map { .object($0.objectHandle(for: key)) } ?? .none
    }
}
