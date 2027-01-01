// Erases a deleted reference that was made in play, once nothing holds it:
// docs/skyrim/scripting/papyrus-activation.md#delete.

import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

/// A deleted reference that waits to be erased.
struct DeletedReferenceWait {
    enum Holder: Equatable {
        case script(PapyrusInstanceKey)
        case quest(ReferenceKey)
        /// A form with a link that a native made, such as the ash pile of an actor.
        case form(ReferenceKey)
        /// An event, a waiting call, a registration, a magic effect, or the player's last horse.
        case running
    }

    /// What held it at the last look. The next look starts there, so a reference that a
    /// property keeps for ever costs one check in a frame.
    var holder: Holder?
    /// An actor nothing held at the last look. It goes one step later.
    var isFree = false
}

extension PapyrusWorldStateBridge {
    var deletedReferences: DeletedReferences {
        DeletedReferences(bridge: self)
    }

    struct DeletedReferences {
        let bridge: PapyrusWorldStateBridge

        /// A plugin's reference is never erased.
        func note(_ key: ReferenceKey) {
            guard case .generated = key else { return }
            bridge.runState.deletedReferences[key] = DeletedReferenceWait()
        }

        /// Finds the deleted references of a loaded save.
        func collect() {
            bridge.runState.deletedReferences = [:]
            bridge.worldState.sortedDirtyKeys().filter(isDeleted).forEach(note)
        }

        /// Runs after the frame's changes are events, so the scripts of the reference
        /// still hear of its end.
        func eraseFreeReferences() {
            let waiting = bridge.runState.deletedReferences
            guard !waiting.isEmpty, let world = bridge.world else { return }
            for (key, wait) in waiting.sorted(by: { $0.key < $1.key }) {
                if !isDeleted(key) {
                    bridge.runState.deletedReferences[key] = nil
                } else if let holder = holder(of: key, last: wait.holder, in: world) {
                    bridge.runState.deletedReferences[key] = DeletedReferenceWait(holder: holder)
                } else if bridge.isNonPlayerActor(key), !wait.isFree {
                    bridge.runState.deletedReferences[key] = DeletedReferenceWait(isFree: true)
                } else {
                    erase(key, from: world)
                }
            }
        }

        private func isDeleted(_ key: ReferenceKey) -> Bool {
            bridge.worldState.component(ReferenceDeletionState.self, for: key)?.isDeleted == true
        }

        private func erase(_ key: ReferenceKey, from world: PapyrusWorldRuntime) {
            let scripts = world.instanceKeys(on: key)
            world.lifecycle.prepareReset(of: [key])
            for cell in world.attachedByCell.keys {
                world.attachedByCell[cell]?.subtract(scripts)
            }
            for cell in world.attached.references.keys {
                world.attached.references[cell]?.remove(key)
            }
            bridge.runState.deletedReferences[key] = nil
            bridge.worldState.reset(key)
            emptyListEntries(of: key)
        }

        /// A list keeps its length: the entry of an erased reference reads as `None`.
        private func emptyListEntries(of key: ReferenceKey) {
            for list in bridge.worldState.sortedDirtyKeys() {
                let added = bridge.scriptedState(of: list).addedForms
                guard added.contains(key) else { continue }
                bridge.updateScriptedState(of: list) {
                    $0.setAddedForms(added.map { $0 == key ? nil : $0 })
                }
            }
        }
    }
}

/// Who holds a reference. Its own scripts do not count.
extension PapyrusWorldStateBridge.DeletedReferences {
    private typealias Holder = DeletedReferenceWait.Holder

    private func holder(
        of key: ReferenceKey, last: DeletedReferenceWait.Holder?, in world: PapyrusWorldRuntime
    ) -> DeletedReferenceWait.Holder? {
        if let last, holds(last, key, in: world) {
            return last
        }
        if holds(.running, key, in: world) {
            return .running
        }
        for instance in world.instancesByKey.keys
            where holds(.script(instance), key, in: world)
        {
            return .script(instance)
        }
        for form in bridge.worldState.sortedDirtyKeys() {
            for holder in [Holder.quest(form), .form(form)] where holds(holder, key, in: world) {
                return holder
            }
        }
        return nil
    }

    private func holds(
        _ holder: DeletedReferenceWait.Holder, _ key: ReferenceKey, in world: PapyrusWorldRuntime
    ) -> Bool {
        switch holder {
        case let .script(instance):
            guard instance.reference != key, let handle = world.instancesByKey[instance] else {
                return false
            }
            return world.runtime.instance(for: handle)?.hasVariable { holds($0, key) } == true
        case let .quest(quest):
            let aliases = bridge.worldState.component(QuestAliasState.self, for: quest)
            return aliases?.fills.contains { $0.reference == key } == true
        case let .form(form):
            // Whether these hold it in the game is not known, so the reference stays.
            return form != key && bridge.scriptedState(of: form).forms.values.contains(key)
        case .running:
            return isInRunningScript(key, of: world) || isRegistered(key, in: world)
                || bridge.natives.magic.isCommandedActor?(key) == true
                || bridge.natives.player.playersLastMount?() == key
        }
    }

    private func holds(_ value: PapyrusValue, _ key: ReferenceKey) -> Bool {
        switch value {
        case let .object(handle): bridge.referenceKey(for: handle) == key
        case let .array(array): array.elements.contains { holds($0, key) }
        default: false
        }
    }

    private func isInRunningScript(_ key: ReferenceKey, of world: PapyrusWorldRuntime) -> Bool {
        let isInEvent = world.eventQueue.contains { event in
            event.target.reference == key || event.arguments.contains { holds($0, key) }
        }
        return isInEvent || world.scheduler.pendingWaits.contains { call, _ in
            call.continuation.interpreter.frames.contains { frame in
                frame.instanceHandle.map { holds(.object($0), key) } == true
                    || frame.slots.contains { holds($0, key) }
            }
        }
    }

    private func isRegistered(_ key: ReferenceKey, in world: PapyrusWorldRuntime) -> Bool {
        world.updateTimers.hasTimer(of: key) || world.lineOfSight.names(key)
            || world.sleepListeners.contains { $0.reference == key }
            || world.trackedStatListeners.contains { $0.reference == key }
            || world.animationEventListeners.contains { sender, names in
                names.values.contains { listeners in
                    listeners.contains { sender == key || $0.reference == key }
                }
            }
    }
}
