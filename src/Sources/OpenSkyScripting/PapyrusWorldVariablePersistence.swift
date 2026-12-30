// The variables that hold objects and arrays, and the scripts of running magic effects, in
// a save. Shares the array table of the saved calls, so one array stays one array.
// See docs/skyrim/formats/ess-papyrus.md#what-a-load-restores.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

/// The saved scripts of magic effects, until the effect's scripts attach again.
struct PapyrusHeldEffectScripts {
    struct Key: Hashable {
        let effect: PapyrusActiveEffectID
        let script: String
    }

    struct Saved {
        let activeState: String
        let variables: [PapyrusVariableState]
    }

    var saved: [Key: Saved] = [:]
    var registrations: [Key: [PapyrusSavedRegistration.Kind]] = [:]
}

extension PapyrusCallSaver {
    /// One entry per instance that has something to keep, in key order.
    mutating func savedScripts() -> [PapyrusSavedScript] {
        var scripts: [PapyrusSavedScript] = []
        for key in world.instancesByKey.keys.sorted() {
            guard
                let handle = world.instancesByKey[key],
                let instance = world.runtime.instance(for: handle)
            else { continue }
            let effect = world.effectScripts.runsByInstance[key]?.last?.sequence
            guard key.effectRun == nil || effect != nil else { continue }
            let states = instance.sortedVariableStates()
                .filter { key.effectRun != nil || $0.value.isObjectOrArray }
            guard key.effectRun != nil || !states.isEmpty else { continue }
            var script = PapyrusSavedScript(
                target: key.reference, effect: effect, script: key.scriptName,
                variables: states.map {
                    .init(
                        declaringScript: $0.declaringScript,
                        name: $0.name,
                        value: saved($0.value)
                    )
                }
            )
            script.activeState = key.effectRun == nil ? "" : instance.activeState
            scripts.append(script)
        }
        return scripts
    }
}

extension PapyrusValue {
    fileprivate var isObjectOrArray: Bool {
        switch self {
        case .object, .array: true
        default: false
        }
    }
}

extension PapyrusWorldRuntime.Lifecycle.CallRestore {
    /// After every saved instance exists, because a variable may name any of them. An
    /// object that is not found is `None`.
    func restore(scripts: [PapyrusSavedScript], arrays: [PapyrusArray]) {
        let world = owner.world
        world.heldEffectScripts = PapyrusHeldEffectScripts()
        for script in scripts {
            let variables = script.variables.map {
                PapyrusVariableState(
                    declaringScript: $0.declaringScript, name: $0.name,
                    value: runtimeValue($0.value, arrays: arrays)
                )
            }
            if let effect = script.effect {
                let id = PapyrusActiveEffectID(target: script.target, sequence: effect)
                world.heldEffectScripts.saved[.init(effect: id, script: script.script)] = .init(
                    activeState: script.activeState, variables: variables
                )
                continue
            }
            let key = PapyrusInstanceKey(reference: script.target, scriptName: script.script)
            guard
                let handle = world.instancesByKey[key],
                let instance = world.runtime.instance(for: handle)
            else {
                world.skips.note(.unknownSaveScript)
                continue
            }
            for variable in variables where !instance.restore(variable) {
                world.skips.note(.unknownSaveVariable)
            }
        }
    }
}

extension PapyrusWorldRuntime.ActiveEffects {
    /// A load in the session that made the save finds the effect's scripts running.
    func restoreRunningEffectScripts(of effect: PapyrusActiveEffectID) {
        for (key, runs) in world.effectScripts.runsByInstance where runs.contains(effect) {
            restoreEffectScript(key, of: effect)
        }
    }

    /// Gives a script of an effect that a save brought back its variables and state.
    func restoreEffectScript(_ key: PapyrusInstanceKey, of effect: PapyrusActiveEffectID) {
        let held = PapyrusHeldEffectScripts.Key(effect: effect, script: key.scriptName)
        guard
            let saved = world.heldEffectScripts.saved.removeValue(forKey: held),
            let handle = world.instancesByKey[key],
            let instance = world.runtime.instance(for: handle)
        else { return }
        instance.activeState = saved.activeState
        for variable in saved.variables where !instance.restore(variable) {
            world.skips.note(.unknownSaveVariable)
        }
        for kind in world.heldEffectScripts.registrations.removeValue(forKey: held) ?? [] {
            world.register(key, for: kind)
        }
    }
}
