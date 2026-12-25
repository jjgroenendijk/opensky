// Cell attach and detach for `PapyrusWorldRuntime`. It takes plain data, not a
// `CellStreamer`, so tests use synthetic fixtures. `instantiate`, `bind` and
// `retire` are internal because quest scripts (PapyrusWorldQuests.swift) reuse them.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyScriptingInterface
public import OpenSkyWorldState

/// One script slated for instantiation during an attach, in deterministic
/// `sortedEntries()` × VMAD-script order.
nonisolated public struct PapyrusAttachItem: Sendable {
    public let key: PapyrusInstanceKey
    public let script: AttachedScript
    public let isPersistent: Bool
}

extension PapyrusWorldRuntime.Lifecycle {
    /// Creates instances for every reference with VMAD script data and enqueues
    /// `OnInit` (if never fired), `OnCellAttach`, `OnLoad`, then `OnCellLoad`. On a rebuild
    /// (`firstIntegration == false`) only references new to the cell hear anything: `OnInit`
    /// if never fired, then `OnLoad`.
    public func attach(
        cell: CellSceneLocation,
        references: RuntimeReferenceIndex,
        formIDResolver: FormIDResolver,
        firstIntegration: Bool
    ) {
        world.attachCount += 1
        let scripts = references.sortedEntries().flatMap(attachedScripts(of:))
            .filter { !$0.isRemoved }
        let names = scripts.map(\.name) + targetScripts(of: scripts, resolver: formIDResolver)
        if world.deferredScriptWork.contains(where: { $0.cell == cell }) || scriptsLoading(names) {
            deferUntilScriptsLoad(cell: cell) { [weak world] in
                world?.attach(
                    cell: cell, references: references, formIDResolver: formIDResolver,
                    firstIntegration: firstIntegration
                )
            }
            return
        }
        world.retainFormIDResolver(formIDResolver)
        let isFirst = world.cellsToReattach.remove(cell) != nil || firstIntegration
        let plan = collectAttachPlan(references: references)
        let known = world.attachedByCell[cell] ?? []
        var attached = known
        var created: Set<PapyrusInstanceKey> = []
        for item in plan {
            attached.insert(item.key)
            world.retiringKeys.remove(item.key)
            if item.isPersistent {
                world.persistentKeys.insert(item.key)
            }
            if world.instancesByKey[item.key] == nil, instantiate(item) {
                created.insert(item.key)
            }
        }
        world.attachedByCell[cell] = attached
        bind(plan: plan, created: created, formIDResolver: formIDResolver)
        enqueueAttachEvents(
            plan: isFirst ? plan : plan.filter { !known.contains($0.key) },
            firstIntegration: isFirst
        )
        if isFirst {
            enqueueCellLoad(references: references)
            world.cellLoadedReferences[cell] = Set(references.sortedEntries().map(\.key))
        }
    }

    /// `OnCellLoad` goes to every script on the cell's references, alias scripts
    /// included, once the cell is in the scene (<https://ck.uesp.net/wiki/OnCellLoad>).
    private func enqueueCellLoad(references: RuntimeReferenceIndex) {
        for entry in references.sortedEntries() {
            for key in world.instanceKeys(on: entry.key) {
                world.enqueue(PapyrusScriptEvent(
                    target: key, functionName: PapyrusEngineEvents.onCellLoad, arguments: []
                ))
            }
        }
    }

    /// Queues `OnCellDetach` then `OnUnload`. The instances stay with their variables,
    /// timers, and waits; only one whose reference is destroyed retires, once its events and
    /// waits are done (docs/skyrim/scripting/script-lifetime.md#cell-load-and-unload).
    public func detach(
        cell: CellSceneLocation, isDestroyed: (ReferenceKey) -> Bool = { _ in false }
    ) {
        world.deferredScriptWork.removeAll { $0.cell == cell }
        world.cellsToReattach.remove(cell)
        if let unloaded = world.cellLoadedReferences.removeValue(forKey: cell) {
            world.scriptEvents.dropAnimationEvents(of: unloaded)
        }
        guard let keys = world.attachedByCell.removeValue(forKey: cell) else {
            return
        }
        for key in keys.sorted() {
            let handles = enqueueDetachEvents(key)
            guard
                !world.persistentKeys.contains(key), isDestroyed(key.reference)
            else { continue }
            if handles || world.suspensionTracker.suspendedInstances.contains(key) {
                world.retiringKeys.insert(key)
            } else {
                retire(key)
            }
        }
    }

    /// True when the instance defines either event.
    private func enqueueDetachEvents(_ key: PapyrusInstanceKey) -> Bool {
        var handles = false
        for name in [PapyrusEngineEvents.onCellDetach, PapyrusEngineEvents.onUnload]
            where world.scriptEvents.definesFunction(name, key: key)
        {
            world.enqueue(PapyrusScriptEvent(target: key, functionName: name, arguments: []))
            handles = true
        }
        return handles
    }

    /// Retires each detached instance whose queued events have all run.
    func retireDrainedInstances() {
        guard !world.retiringKeys.isEmpty else { return }
        let waiting = Set(world.eventQueue.map(\.target)).union(world.busyInstances)
            .union(world.suspensionTracker.suspendedInstances)
        for key in world.retiringKeys.sorted() where !waiting.contains(key) {
            world.retiringKeys.remove(key)
            retire(key)
        }
    }

    private func collectAttachPlan(
        references: RuntimeReferenceIndex
    ) -> [PapyrusAttachItem] {
        var plan: [PapyrusAttachItem] = []
        var seen: Set<PapyrusInstanceKey> = []
        for entry in references.sortedEntries() {
            for script in attachedScripts(of: entry) {
                guard !script.isRemoved else {
                    world.skips.note(.removedScript)
                    continue
                }
                guard world.resolveScript(named: script.name) else {
                    world.skips.note(.missingScript)
                    continue
                }
                let key = PapyrusInstanceKey(
                    reference: entry.key, scriptName: script.name
                )
                guard seen.insert(key).inserted else {
                    continue
                }
                plan.append(PapyrusAttachItem(
                    key: key, script: script, isPersistent: entry.isPersistent
                ))
            }
        }
        return plan
    }

    private func attachedScripts(
        of entry: RuntimeReferenceEntry
    ) -> [AttachedScript] {
        entry.scripts
    }

    /// A persistent reference keeps its scripts while its cell is unloaded, so they
    /// attach on first use and stay. A later cell attach keeps them and fires no
    /// second `OnInit`. Returns the instances created.
    @discardableResult
    func attachUnloaded(
        _ entry: RuntimeReferenceEntry,
        formIDResolver: FormIDResolver
    ) -> Int {
        let names = attachedScripts(of: entry).filter { !$0.isRemoved }.map(\.name)
        guard !names.isEmpty, !scriptsLoading(names) else { return 0 }
        let plan = collectAttachPlan(references: RuntimeReferenceIndex(entries: [entry]))
        var created: Set<PapyrusInstanceKey> = []
        for item in plan {
            world.persistentKeys.insert(item.key)
            if world.instancesByKey[item.key] == nil, instantiate(item) {
                created.insert(item.key)
            }
        }
        bind(plan: plan, created: created, formIDResolver: formIDResolver)
        for item in plan where created.contains(item.key) {
            world.enqueueOnInitIfNeeded(item.key)
        }
        return created.count
    }

    public func instantiate(_ item: PapyrusAttachItem) -> Bool {
        do {
            let kept = world.handlesToReuse.removeValue(forKey: item.key)
            let handle = try world.runtime.makeInstance(
                scriptName: item.script.name, handle: kept
            )
            if kept != nil { world.opaqueKeysByHandle.removeValue(forKey: handle) }
            world.storeInstance(handle, for: item.key)
            return true
        } catch {
            world.skips.note(.instanceCreationFailed)
            return false
        }
    }

    /// Second attach pass: bind VMAD properties once every instance in the
    /// cell exists, so intra-cell object properties resolve to live handles.
    public func bind(
        plan: [PapyrusAttachItem],
        created: Set<PapyrusInstanceKey>,
        formIDResolver: FormIDResolver
    ) {
        guard !created.isEmpty else {
            return
        }
        for item in plan where created.contains(item.key) {
            bind(item, formIDResolver: formIDResolver)
        }
    }

    private func bind(
        _ item: PapyrusAttachItem,
        formIDResolver: FormIDResolver
    ) {
        ScriptBinding(owner: self).bind(item, formIDResolver: formIDResolver)
    }

    private func enqueueAttachEvents(
        plan: [PapyrusAttachItem],
        firstIntegration: Bool
    ) {
        for item in plan {
            world.enqueueOnInitIfNeeded(item.key)
            if firstIntegration {
                world.enqueue(PapyrusScriptEvent(
                    target: item.key,
                    functionName: PapyrusEngineEvents.onCellAttach,
                    arguments: []
                ))
            }
            world.enqueue(PapyrusScriptEvent(
                target: item.key,
                functionName: PapyrusEngineEvents.onLoad,
                arguments: []
            ))
        }
    }

    /// Another script may still hold the handle, for example a property naming a quest
    /// that stopped, so the handle stays a name for its reference.
    public func retire(_ key: PapyrusInstanceKey) {
        ScriptBinding(owner: self).retire(key)
    }
}

extension PapyrusWorldRuntime.Lifecycle {
    /// Binds the property values of attached scripts and retires scripts.
    struct ScriptBinding {
        let owner: PapyrusWorldRuntime.Lifecycle

        func bind(
            _ item: PapyrusAttachItem,
            formIDResolver: FormIDResolver
        ) {
            let world = owner.world
            guard
                let handle = world.instancesByKey[item.key],
                let instance = world.runtime.instance(for: handle),
                let chain = attempt({ try world.runtime.scriptChain(from: item.script.name) })
            else {
                world.skips.note(.bindingFailed)
                return
            }
            do {
                let binding = try item.script.binding(
                    in: world.runtime,
                    formIDResolver: formIDResolver,
                    aliases: world.aliasResolution,
                    aliasHandle: {
                        world.activationRuns.aliasInstanceHandle(for: $0) ?? world
                            .objectHandle(for: $0)
                    },
                    aliasSlot: { quest, aliasID in
                        let slot = PapyrusAliasSlot(quest: quest, aliasID: aliasID)
                        return world.questRuns.aliasSlotHandle(slot)
                    },
                    objectHandle: { world.objectHandle(for: $0) }
                )
                world.bindingSkips.merge(binding.skipped)
                for (name, value) in binding.initialValues.sorted(by: { $0.key < $1.key })
                    where !instance.applyInitialValue(
                        value, named: name, scriptChain: chain
                    )
                {
                    world.skips.note(.bindingFailed)
                }
                for setting in binding.propertySettings {
                    let outcome = world.runtime.setProperty(
                        setting.propertyName, on: handle, to: setting.value
                    )
                    if world.scriptEvents.settle(outcome, target: item.key) {
                        world.skips.note(.bindingFailed)
                    }
                }
            } catch {
                world.skips.note(.bindingFailed)
            }
        }

        /// `keeping` is what a reset leaves in place: its caller makes the instance again
        /// under the same handle.
        func retire(_ key: PapyrusInstanceKey, keeping kept: PapyrusResetWork = []) {
            let world = owner.world
            guard let handle = world.removeInstance(for: key) else {
                return
            }
            world.opaqueKeysByHandle[handle] = key.reference
            world.runtime.instances.removeValue(forKey: handle)
            if !kept.contains(.events) {
                dropEvents(of: key)
            }
            world.endRegistrations(of: key)
            world.pendingOnInit.remove(key)
            world.retiringKeys.remove(key)
            world.handledEvents[key] = nil
            // A later run of the effect makes a new instance, which gets its own `OnInit`.
            if world.effectScripts.forget(instance: key) {
                world.firedOnInit.remove(key)
            }
            if !kept.contains(.calls) {
                world.scheduler.cancel(world.suspensionTracker.forget(instance: key))
            }
        }

        private func dropEvents(of key: PapyrusInstanceKey) {
            let world = owner.world
            if let cursor = world.drainCursor {
                world.drainCursor = cursor - world.eventQueue.prefix(cursor)
                    .count { $0.target == key }
            }
            world.eventQueue.removeAll { $0.target == key }
        }
    }
}
