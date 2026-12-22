// `RegisterForSleep`, `OnSleepStart(afSleepStartTime, afDesiredSleepEndTime)`, and
// `OnSleepStop(abInterrupted)`. Only the instance that registered hears them (Creation
// Kit wiki "RegisterForSleep - Form"). See docs/skyrim/scripting/papyrus-registrations.md#sleep.

import Foundation
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.ScriptEvents {
    /// False when `handle` names no script instance.
    @discardableResult
    func registerSleep(handle: PapyrusObjectHandle, _ isRegistered: Bool) -> Bool {
        guard let key = world.keysByHandle[handle] else { return false }
        if isRegistered {
            world.sleepListeners.insert(key)
        } else {
            world.sleepListeners.remove(key)
        }
        return true
    }

    /// The times are in game days, and `end` is the wished one. Returns how many events
    /// were queued.
    @discardableResult
    public func queueSleepStart(start: Double, end: Double) -> Int {
        queueSleepEvent(
            PapyrusEngineEvents.onSleepStart, [.float(Float(start)), .float(Float(end))]
        )
    }

    @discardableResult
    public func queueSleepStop(interrupted: Bool) -> Int {
        queueSleepEvent(PapyrusEngineEvents.onSleepStop, [.boolean(interrupted)])
    }

    private func queueSleepEvent(_ name: String, _ arguments: [PapyrusValue]) -> Int {
        world.sleepListeners = world.sleepListeners.filter { world.instancesByKey[$0] != nil }
        let listeners = world.sleepListeners.sorted()
        for listener in listeners {
            world.enqueue(PapyrusScriptEvent(
                target: listener, functionName: name, arguments: arguments, activationDepth: 0
            ))
        }
        return listeners.count
    }
}

extension PapyrusNativeFunctions.SleepNatives {
    static func installSleep(into registry: inout PapyrusNativeRegistry) {
        for script in PapyrusNativeFunctions.UpdateTimersNatives.updateTimerScripts {
            for (name, isRegistered) in [("RegisterForSleep", true), (
                "UnregisterForSleep",
                false
            )] {
                registry.register(PapyrusNativeFunction(
                    scriptName: script, functionName: name
                ) { call, context in
                    guard
                        let bridge = context.world as? PapyrusWorldStateBridge,
                        let world = bridge.world, let receiver = call.receiver
                    else { return needsWorld(call) }
                    world.scriptEvents.registerSleep(handle: receiver, isRegistered)
                    return .returned(.none)
                })
            }
        }
    }
}
