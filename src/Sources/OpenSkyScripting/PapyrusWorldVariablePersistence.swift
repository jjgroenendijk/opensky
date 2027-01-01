// The variables that hold objects and arrays, and the scripts of running magic effects, in
// a save. Shares the array table of the saved calls, so one array stays one array.
// See docs/skyrim/formats/ess-papyrus.md#what-a-load-restores.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

/// What a load learned from the script types of the save.
struct PapyrusSavedTypeNotes {
    /// The variables whose type is not the saved one.
    var retyped: Set<PapyrusWorldRuntime.SavedVariableName> = []
    /// The names of the scripts as written, by folded name.
    var names: [String: String] = [:]

    func name(of script: String) -> String {
        names[PapyrusName.key(script)] ?? script
    }
}

extension PapyrusWorldRuntime {
    /// One script's variable, by folded names.
    struct SavedVariableName: Hashable {
        let script: String
        let name: String

        init(script: String, name: String) {
            self.script = PapyrusName.key(script)
            self.name = PapyrusName.key(name)
        }
    }

    /// The declared types of every script that has a live instance.
    func savedScriptTypes() -> [PapyrusSavedScriptTypes] {
        let roots = Set(instancesByKey.values.compactMap {
            runtime.instance(for: $0)?.rootScriptName
        })
        var types: [String: PapyrusSavedScriptTypes] = [:]
        for root in roots {
            for script in attempt({ try runtime.scriptChain(from: root) }) ?? [] {
                let key = PapyrusName.key(script.name)
                guard types[key] == nil else { continue }
                types[key] = PapyrusSavedScriptTypes(
                    script: script.name,
                    variables: script.variables.map {
                        PexTypedName(name: $0.name, typeName: $0.typeName)
                    }
                )
            }
        }
        return types.sorted { $0.key < $1.key }.map(\.value)
    }

    /// Finds the variables whose type is not the saved one. They keep the fresh value
    /// (docs/skyrim/scripting/script-lifetime.md#a-load).
    func compareTypes(with saved: [PapyrusSavedScriptTypes]) {
        savedTypes = PapyrusSavedTypeNotes()
        for entry in saved {
            savedTypes.names[PapyrusName.key(entry.script)] = entry.script
            if let script = runtime.script(named: entry.script) {
                compare(entry, with: script)
            } else if scriptAvailability(named: entry.script) == .missing {
                saveLog.missingType(entry.script)
            }
        }
    }

    private func compare(_ entry: PapyrusSavedScriptTypes, with script: PexObject) {
        for variable in entry.variables {
            let now = script.variables.first { PapyrusName.matches($0.name, variable.name) }
            guard let now else {
                saveLog.missingVariable(variable.name, of: entry.script)
                continue
            }
            guard !PapyrusName.matches(now.typeName, variable.typeName) else { continue }
            savedTypes.retyped.insert(.init(script: entry.script, name: variable.name))
            saveLog.retypedVariable(
                variable.name, of: entry.script, savedType: variable.typeName,
                exists: isKnownType(variable.typeName)
            )
        }
    }

    private func isKnownType(_ name: String) -> Bool {
        var type = PapyrusType(name: name)
        if case let .array(element) = type {
            type = element
        }
        guard case let .object(script) = type else { return true }
        return scriptAvailability(named: script) != .missing
    }

    /// A variable that is gone or has another type is skipped and counted.
    func restore(_ variable: PapyrusVariableState, in instance: PapyrusInstance) {
        let name = SavedVariableName(script: variable.declaringScript, name: variable.name)
        if savedTypes.retyped.contains(name) || !instance.restore(variable) {
            skips.note(.unknownSaveVariable)
        }
    }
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
    /// Whether a variable of `type` can hold this kind of value. The script of an object is
    /// not looked at, because one handle stands for every script of its form.
    func fits(_ type: PapyrusType) -> Bool {
        switch (self, type) {
        case (.none, .none), (.none, .object), (.none, .array), (.boolean, .boolean),
             (.integer, .integer), (.float, .float), (.string, .string), (.object, .object):
            true
        case let (.array(array), .array(element)):
            PapyrusName.matches(array.elementType.name, element.name)
        default:
            false
        }
    }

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
        for script in scripts {
            let variables = script.variables.map {
                PapyrusVariableState(
                    declaringScript: $0.declaringScript, name: $0.name,
                    value: restoredValue($0.value, arrays: arrays) ?? .none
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
            for variable in variables {
                world.restore(variable, in: instance)
            }
        }
    }
}
