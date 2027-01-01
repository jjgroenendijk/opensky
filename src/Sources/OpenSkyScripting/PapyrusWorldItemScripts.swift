// The script instances of an item in an inventory. They go by the key its copy names, and
// they move with the copy. See docs/skyrim/scripting/script-lifetime.md#a-scripted-item.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

/// One scripted item: the key its instances go by, and the scripts it has.
struct PapyrusScriptedItem {
    let key: ReferenceKey
    let scripts: [AttachedScript]
    let resolver: FormIDResolver
}

extension PapyrusWorldRuntime {
    var itemScripts: ItemScripts {
        ItemScripts(world: self)
    }

    /// Makes, moves, and ends the instances of inventory items.
    struct ItemScripts {
        let world: PapyrusWorldRuntime
    }
}

extension PapyrusWorldRuntime.ItemScripts {
    /// Makes the instances `item` has none of, and queues their `OnInit`.
    func start(_ item: PapyrusScriptedItem) {
        whenLoaded(item) { makeInstances(of: item) }
    }

    /// Queues `name` on each script of `item`, the alias scripts on its reference included.
    /// Returns the count queued now.
    @discardableResult
    func queue(
        _ name: String, _ arguments: [PapyrusValue], on item: PapyrusScriptedItem
    ) -> Int {
        var queued = 0
        whenLoaded(item) {
            makeInstances(of: item)
            for key in world.instanceKeys(on: item.key)
                where world.scriptEvents.handlesEvent(name, key: key)
            {
                world.enqueue(PapyrusScriptEvent(
                    target: key, functionName: name, arguments: arguments
                ))
                queued += 1
            }
        }
        return queued
    }

    /// Ends the instances of a destroyed item, after the events they still have.
    func end(_ item: PapyrusScriptedItem) {
        whenLoaded(item) {
            world.retiringKeys.formUnion(ownKeys(on: item.key))
        }
    }

    /// The item is in an inventory now, so no cell loads or unloads it.
    func leaveWorld(_ reference: ReferenceKey) {
        let keys = ownKeys(on: reference)
        for cell in world.attachedByCell.keys {
            world.attachedByCell[cell]?.subtract(keys)
        }
        for cell in world.attached.references.keys {
            world.attached.references[cell]?.remove(reference)
        }
        world.retiringKeys.subtract(keys)
        world.attached.shown.remove(reference)
    }

    /// Gives the instances of `item` the key `new`, with all they registered for.
    func move(_ item: PapyrusScriptedItem, to new: ReferenceKey) {
        whenLoaded(item) {
            for key in ownKeys(on: item.key) {
                rekey(key, to: PapyrusInstanceKey(reference: new, scriptName: key.scriptName))
            }
        }
    }

    /// Runs `body` now, or in its turn once the scripts of `item` have loaded.
    private func whenLoaded(_ item: PapyrusScriptedItem, _ body: @escaping () -> Void) {
        guard world.lifecycle.scriptsLoading(item.scripts.map(\.name)) else { return body() }
        world.lifecycle.deferUntilScriptsLoad { [self] in whenLoaded(item, body) }
    }

    /// The instances on `reference` but those of quest aliases and magic effects.
    private func ownKeys(on reference: ReferenceKey) -> [PapyrusInstanceKey] {
        let aliasKeys = world.activationRuns.aliasInstanceKeys
        return world.instanceKeys(on: reference).filter {
            !aliasKeys.contains($0) && !world.effectScripts.contains(instance: $0)
        }
    }

    private func makeInstances(of item: PapyrusScriptedItem) {
        for script in item.scripts {
            let key = PapyrusInstanceKey(reference: item.key, scriptName: script.name)
            guard world.instancesByKey[key] == nil else { continue }
            guard world.resolveScript(named: script.name) else {
                world.skips.note(.missingScript)
                continue
            }
            let plan = PapyrusAttachItem(key: key, script: script, isPersistent: false)
            guard world.lifecycle.instantiate(plan) else { continue }
            world.lifecycle.bind(plan: [plan], created: [key], formIDResolver: item.resolver)
            world.enqueueOnInitIfNeeded(key)
        }
    }

    private func rekey(_ old: PapyrusInstanceKey, to new: PapyrusInstanceKey) {
        // The reference in the world can have an instance already. The item's own one wins.
        PapyrusWorldRuntime.Lifecycle.ScriptBinding(owner: world.lifecycle)
            .retire(new, keeping: .events)
        guard let handle = world.removeInstance(for: old) else { return }
        world.storeInstance(handle, for: new)
        for set in [
            \PapyrusWorldRuntime.firedOnInit, \.pendingOnInit, \.persistentKeys,
            \.retiringKeys, \.sleepListeners, \.trackedStatListeners
        ] {
            let isMember = world[keyPath: set].remove(old) != nil
            if isMember {
                world[keyPath: set].insert(new)
            } else {
                world[keyPath: set].remove(new)
            }
        }
        world.handledEvents[old] = nil
        for index in world.eventQueue.indices where world.eventQueue[index].target == old {
            world.eventQueue[index].target = new
        }
        world.updateTimers.move(old, to: new)
        world.suspensionTracker.move(old, to: new)
        world.lineOfSight.move(old, to: new)
        for (sender, names) in world.animationEventListeners {
            for (name, listeners) in names where listeners.contains(old) {
                world.animationEventListeners[sender]?[name]?.remove(old)
                world.animationEventListeners[sender]?[name]?.insert(new)
            }
        }
    }
}
