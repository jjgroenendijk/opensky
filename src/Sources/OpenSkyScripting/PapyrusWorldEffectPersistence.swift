// The scripts of running magic effects in a save. A load makes their instances first, and the
// effects that come back take them over.
// See docs/opensky/scripting/papyrus-magic-effects.md.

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
    /// The instances that wait for their effect and have no property values yet.
    var unbound: [PapyrusInstanceKey: PapyrusActiveEffectID] = [:]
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
        for variable in saved.variables {
            world.restore(variable, in: instance)
        }
        for kind in world.heldEffectScripts.registrations.removeValue(forKey: held) ?? [] {
            world.register(key, for: kind)
        }
    }

    /// Makes the instances of the saved effect scripts before their effects are back, so a
    /// variable, an array, or a waiting call can name them.
    func makeHeldInstances(of scripts: [PapyrusSavedScript]) {
        world.heldEffectScripts = PapyrusHeldEffectScripts()
        var missing: [(number: Int, script: String)] = []
        for script in scripts {
            guard let number = script.effect else { continue }
            world.savedInstanceCount += 1
            let id = PapyrusActiveEffectID(target: script.target, sequence: number)
            let key = PapyrusInstanceKey(
                reference: script.target, scriptName: script.script,
                effectRun: world.effectScripts.reserveSerial(for: id)
            )
            guard world.instancesByKey[key] == nil else { continue }
            guard
                let handle = attempt({ try world.runtime.makeInstance(scriptName: script.script) })
            else {
                world.skips.note(.unknownSaveScript)
                if world.scriptAvailability(named: script.script) == .missing {
                    missing.append(
                        (world.savedInstanceCount, world.savedTypes.name(of: script.script))
                    )
                }
                continue
            }
            world.storeInstance(handle, for: key)
            world.heldEffectScripts.unbound[key] = id
        }
        world.saveLog.instancesNotMade(missing)
    }

    /// Ends the wait of the held instances. A script that its effect's record no longer has
    /// stays on the effect. An instance whose effect did not come back goes away.
    func settleHeldInstances() {
        let unbound = world.heldEffectScripts.unbound
        world.heldEffectScripts.unbound = [:]
        for (key, id) in unbound.sorted(by: { $0.key < $1.key }) {
            if world.effectScripts.runs[id] == nil {
                world.lifecycle.retire(key)
                world.effectScripts.releaseSerial(of: id)
            } else {
                world.firedOnInit.insert(key)
                world.effectScripts.attach(key, to: id)
                restoreEffectScript(key, of: id)
            }
        }
    }
}

extension PapyrusWorldRuntime {
    /// `key` as a save names it, or nil for a script whose effect has ended.
    func savedKey(_ key: PapyrusInstanceKey) -> PapyrusInstanceKey? {
        guard key.effectRun != nil else { return key }
        return effectScripts.runsByInstance[key]?.last.map { effect in
            PapyrusInstanceKey(
                reference: key.reference, scriptName: key.scriptName, effectRun: effect.sequence
            )
        }
    }

    /// The live instance that a saved key names.
    func handle(ofSaved key: PapyrusInstanceKey) -> PapyrusObjectHandle? {
        liveKey(ofSaved: key).flatMap { instancesByKey[$0] }
    }

    func liveKey(ofSaved key: PapyrusInstanceKey) -> PapyrusInstanceKey? {
        guard let number = key.effectRun else { return key }
        let id = PapyrusActiveEffectID(target: key.reference, sequence: number)
        return effectScripts.serials[id].map {
            PapyrusInstanceKey(
                reference: key.reference, scriptName: key.scriptName, effectRun: $0
            )
        }
    }
}
