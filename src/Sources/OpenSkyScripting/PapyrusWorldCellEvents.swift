// The events of a cell attach and detach. Each goes to the scripts of the reference, then to
// those of each alias that holds it, then to those of its running magic effects
// (docs/skyrim/scripting/script-lifetime.md#cell-load-and-unload).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState

/// The references of the attached cells, with or without scripts.
struct PapyrusAttachedReferences {
    var references: [CellSceneLocation: Set<ReferenceKey>] = [:]
    var actors: [CellSceneLocation: Set<ReferenceKey>] = [:]
    /// The references with scripts whose 3D is in the world: a disabled one has none.
    var shown: Set<ReferenceKey> = []
}

extension PapyrusWorldRuntime.Lifecycle {
    /// Queues `OnCellAttach` for every reference of a cell that attaches, then `OnLoad` for
    /// those that are enabled.
    func enqueueAttachEvents(
        in cell: CellSceneLocation, of references: RuntimeReferenceIndex, firstIntegration: Bool
    ) {
        let sorted = references.sortedEntries()
        let entries = sorted.map(\.key)
        world.attached.references[cell, default: []].formUnion(entries)
        world.attached.actors[cell, default: []].formUnion(
            sorted.filter { $0.placedActor != nil }.map(\.key)
        )
        if firstIntegration {
            for reference in entries {
                enqueue(PapyrusEngineEvents.onCellAttach, to: world.listeners(on: reference))
            }
        }
        updateShown(Set(entries))
    }

    /// `OnCellLoad` comes once the cell is in the scene.
    func enqueueCellLoad(references: RuntimeReferenceIndex) {
        for entry in references.sortedEntries() {
            enqueue(PapyrusEngineEvents.onCellLoad, to: world.listeners(on: entry.key))
        }
    }

    /// Queues `OnCellDetach`, then `OnUnload` for a reference with 3D. Returns the instances
    /// that define an event they get.
    func enqueueDetachEvents(leaving cell: CellSceneLocation) -> Set<PapyrusInstanceKey> {
        let references = world.attached.references.removeValue(forKey: cell) ?? []
        var handling: Set<PapyrusInstanceKey> = []
        for reference in references.sorted() {
            let keys = world.listeners(on: reference)
            let wasShown = world.attached.shown.remove(reference) != nil
            let events = wasShown && hearsModel(keys)
                ? [PapyrusEngineEvents.onCellDetach, PapyrusEngineEvents.onUnload]
                : [PapyrusEngineEvents.onCellDetach]
            for name in events {
                let defining = keys.filter { world.scriptEvents.definesFunction(name, key: $0) }
                enqueue(name, to: defining)
                handling.formUnion(defining)
            }
        }
        return handling
    }

    /// Queues `OnLoad` for the scripts whose reference got its 3D since the last call, and
    /// `OnUnload` for those whose reference lost it.
    func updateShown(_ references: Set<ReferenceKey>) {
        for reference in references.sorted() {
            let keys = world.listeners(on: reference)
            guard hearsModel(keys) else { continue }
            let isShown = world.isEnabled(reference)
            guard isShown != world.attached.shown.contains(reference) else { continue }
            setShown(isShown, reference)
            enqueue(
                isShown ? PapyrusEngineEvents.onLoad : PapyrusEngineEvents.onUnload, to: keys
            )
        }
    }

    /// The first scripts of an alias on a reference without any: its 3D may be there already,
    /// and then no late `OnLoad` comes.
    func noteShown(underNew keys: Set<PapyrusInstanceKey>) {
        for reference in Set(keys.map(\.reference)) {
            let others = world.instanceKeys(on: reference).filter { !keys.contains($0) }
            guard !hearsModel(others), isAttached(reference) else { continue }
            setShown(world.isEnabled(reference), reference)
        }
    }

    private func isAttached(_ reference: ReferenceKey) -> Bool {
        world.attached.references.values.contains { $0.contains(reference) }
    }

    private func setShown(_ isShown: Bool, _ reference: ReferenceKey) {
        if isShown {
            world.attached.shown.insert(reference)
        } else {
            world.attached.shown.remove(reference)
        }
    }

    /// The scripts of a magic effect alone do not make the game send `OnLoad` or `OnUnload`.
    private func hearsModel(_ keys: [PapyrusInstanceKey]) -> Bool {
        keys.contains { $0.effectRun == nil }
    }

    private func enqueue(_ name: String, to keys: [PapyrusInstanceKey]) {
        for key in keys {
            world.enqueue(PapyrusScriptEvent(target: key, functionName: name, arguments: []))
        }
    }
}

extension PapyrusWorldRuntime {
    /// The scripts that hear an event of `reference`, in the order they hear it.
    func listeners(on reference: ReferenceKey) -> [PapyrusInstanceKey] {
        let keys = instanceKeys(on: reference)
        guard keys.count > 1 else { return keys }
        let aliases = keys.filter { aliasSlotsByInstance[$0] != nil }
        let effects = keys.filter { $0.effectRun != nil }
        guard !aliases.isEmpty || !effects.isEmpty else { return keys }
        return keys.filter { aliasSlotsByInstance[$0] == nil && $0.effectRun == nil }
            + aliases + effects
    }
}
