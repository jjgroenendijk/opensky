// `OnOpen`, `OnClose`, `OnLockStateChanged`, and `OnContainerChanged` for a picked-up
// reference, from the world-state journal. See
// docs/skyrim/scripting/papyrus-world.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.ReferenceEvents {
    /// Queues the events for the activation, lock, and deletion writes since the last
    /// call. The first call only sets the cursor. Returns the count.
    @discardableResult
    public func queueReferenceStateEvents() -> Int {
        queueClosedLoadDoors() + queueJournalEvents()
    }

    /// `OnClose` of a load door comes at the end of its animation
    /// (docs/skyrim/world/doors.md#the-open-state-of-a-load-door).
    private func queueClosedLoadDoors() -> Int {
        let waiting = bridge.runState.closingLoadDoors
        guard !waiting.isEmpty, let world = bridge.world else { return 0 }
        bridge.runState.closingLoadDoors = waiting.filter { isClosing($0.door) }
        return waiting.filter { !isClosing($0.door) }.reduce(0) { queued, entry in
            queued + queueOpenChange(
                PapyrusEngineEvents.onClose, on: entry.door, by: entry.activator, in: world
            )
        }
    }

    private func isClosing(_ door: ReferenceKey) -> Bool {
        bridge.ports.objectAnimation?.openStateCode(of: door)
            == PapyrusNativeFunctions.ReferenceStateNatives.openStateClosing
    }

    private func queueJournalEvents() -> Int {
        let next = bridge.worldState.nextJournalSequence
        defer { bridge.runState.referenceJournalCursor = next }
        guard
            let cursor = bridge.runState.referenceJournalCursor, cursor < next,
            let world = bridge.world else { return 0 }
        let written = bridge.worldState.journalEntries(since: cursor)
        if written.contains(where: { $0.kind == .enableState }) {
            world.lifecycle.updateShownAfterEnableChange()
        }
        let entries = written
            .filter { [.activation, .lock, .deletion, .inventory].contains($0.kind) }
        var queued = 0
        for (index, entry) in entries.enumerated()
            where !world.instanceKeys(on: entry.key).isEmpty
        {
            switch entry.kind {
            case .activation:
                queued += queueOpenStateEvent(entry, in: world)
            case .lock:
                queued += queueLockStateEvent(entry, in: world)
            case .deletion where index > 0:
                queued += queuePickUpEvent(entry, after: entries[index - 1], in: world)
            default:
                break
            }
        }
        return queued
    }

    /// Starts the next read at the journal's end, so a load is not read as changes.
    public func skipReferenceStateJournal() {
        bridge.runState.referenceJournalCursor = bridge.worldState.nextJournalSequence
        bridge.runState.closingLoadDoors = []
    }

    private func queueOpenStateEvent(
        _ entry: WorldStateJournalEntry, in world: PapyrusWorldRuntime
    ) -> Int {
        let old = entry.oldValue?.value(as: ReferenceActivationState.self) ?? .untouched
        let new = entry.newValue?.value(as: ReferenceActivationState.self) ?? .untouched
        guard old.isOpen != new.isOpen else { return 0 }
        let name = new.isOpen ? PapyrusEngineEvents.onOpen : PapyrusEngineEvents.onClose
        if
            !new.isOpen, bridge.gameNatives.activationKind?(entry.key) == .loadDoor,
            isClosing(entry.key)
        {
            bridge.runState.closingLoadDoors.append((entry.key, new.lastActivator))
            return 0
        }
        return queueOpenChange(name, on: entry.key, by: new.lastActivator, in: world)
    }

    private func queueOpenChange(
        _ name: String, on door: ReferenceKey, by activator: ReferenceKey?,
        in world: PapyrusWorldRuntime
    ) -> Int {
        let actor = activator.map { PapyrusValue.object(world.objectHandle(for: $0)) }
        return queueReferenceEvent(name, on: door, [actor ?? .none], in: world)
    }

    private func queueLockStateEvent(
        _ entry: WorldStateJournalEntry, in world: PapyrusWorldRuntime
    ) -> Int {
        let baseline = bridge.placedReference(for: entry.key)?.lock
        let isLocked = { (value: WorldStateComponentValue?) in
            ReferenceLockState.resolve(
                baseline: baseline, delta: value?.value(as: ReferenceLockState.self)
            )?.isLocked ?? false
        }
        guard isLocked(entry.oldValue) != isLocked(entry.newValue) else { return 0 }
        return queueReferenceEvent(
            PapyrusEngineEvents.onLockStateChanged,
            on: entry.key,
            [],
            in: world
        )
    }

    /// A take adds the item to the taker and then deletes the reference, so a deletion
    /// right after a write that added this reference's base names the new container.
    private func queuePickUpEvent(
        _ entry: WorldStateJournalEntry, after previous: WorldStateJournalEntry,
        in world: PapyrusWorldRuntime
    ) -> Int {
        guard
            entry.newValue?.value(as: ReferenceDeletionState.self)?.isDeleted == true,
            previous.kind == .inventory, previous.key != entry.key,
            let base = bridge.baseObject(of: entry.key),
            itemCount(base, in: previous.newValue) > itemCount(base, in: previous.oldValue),
            // A scripted item keeps its key, and the item events told it already.
            !bridge.runState.heldItems.contains(entry.key)
        else { return 0 }
        let taker = PapyrusValue.object(world.objectHandle(for: previous.key))
        return queueReferenceEvent(
            PapyrusEngineEvents.onContainerChanged, on: entry.key, [taker, .none], in: world
        )
    }

    private func itemCount(_ item: FormID, in value: WorldStateComponentValue?) -> Int64 {
        let stacks = value.flatMap(ReferenceInventoryState.init(erased:))?.stacks ?? []
        return stacks.filter { $0.item == item }.reduce(0) { $0 + Int64($1.count) }
    }

    func queueReferenceEvent(
        _ name: String, on key: ReferenceKey, _ arguments: [PapyrusValue],
        in world: PapyrusWorldRuntime
    ) -> Int {
        var queued = 0
        for instance in world.instanceKeys(on: key) where world.scriptEvents.handlesEvent(
            name,
            key: instance
        ) {
            world.enqueue(PapyrusScriptEvent(
                target: instance,
                functionName: name,
                arguments: arguments
            ))
            queued += 1
        }
        return queued
    }
}
