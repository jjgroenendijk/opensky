// `RegisterForAnimationEvent` and `OnAnimationEvent`: a script listens for one
// named event that one reference's animation sends, such as `ExitCartEnd`
// (<https://ck.uesp.net/wiki/RegisterForAnimationEvent_-_Form>).

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.ScriptEvents {
    /// False when `handle` names no script instance.
    @discardableResult
    func registerAnimationEvent(
        handle: PapyrusObjectHandle, sender: ReferenceKey, name: String
    ) -> Bool {
        guard let key = world.keysByHandle[handle] else { return false }
        addAnimationListener(key, sender: sender, name: name)
        return true
    }

    func addAnimationListener(_ key: PapyrusInstanceKey, sender: ReferenceKey, name: String) {
        let folded = name.lowercased()
        world.animationEventListeners[sender, default: [:]][folded, default: []].insert(key)
        if world.animationEventSpellings[folded] == nil {
            world.animationEventSpellings[folded] = name
        }
    }

    func unregisterAnimationEvent(
        handle: PapyrusObjectHandle, sender: ReferenceKey, name: String
    ) {
        guard let key = world.keysByHandle[handle] else { return }
        world.animationEventListeners[sender]?[name.lowercased()]?.remove(key)
    }

    /// Queues `OnAnimationEvent(akSource, asEventName)` on every live listener, in key
    /// order. Returns how many events were queued.
    @discardableResult
    public func queueAnimationEvent(sender: ReferenceKey, name: String) -> Int {
        let listeners = world.animationEventListeners[sender]?[name.lowercased()] ?? []
        let live = listeners.filter { world.instancesByKey[$0] != nil }.sorted()
        for key in live {
            world.enqueue(PapyrusScriptEvent(
                target: key,
                functionName: PapyrusEngineEvents.onAnimationEvent,
                arguments: [.object(world.objectHandle(for: sender)), .string(name)],
                activationDepth: 0
            ))
        }
        return live.count
    }

    /// The graphs of `senders` unloaded: drops their registrations and queues
    /// `OnAnimationEventUnregistered(akSource, asEventName)` on each live listener
    /// (<https://ck.uesp.net/wiki/OnAnimationEventUnregistered_-_Form>). Returns the count.
    @discardableResult
    func dropAnimationEvents(of senders: some Sequence<ReferenceKey>) -> Int {
        var queued = 0
        for sender in senders.sorted() {
            guard let byName = world.animationEventListeners.removeValue(forKey: sender) else {
                continue
            }
            for (folded, listeners) in byName.sorted(by: { $0.key < $1.key }) {
                let name = world.animationEventSpellings[folded] ?? folded
                for key in listeners.sorted() where world.instancesByKey[key] != nil {
                    world.enqueue(PapyrusScriptEvent(
                        target: key,
                        functionName: PapyrusEngineEvents.onAnimationEventUnregistered,
                        arguments: [.object(world.objectHandle(for: sender)), .string(name)],
                        activationDepth: 0
                    ))
                    queued += 1
                }
            }
        }
        return queued
    }
}
