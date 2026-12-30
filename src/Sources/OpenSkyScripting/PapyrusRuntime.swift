// Long-lived Papyrus script library, instance table, and invocation façade.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsPEX
public import OpenSkyScriptingInterface

nonisolated public enum PapyrusRuntimeError: Error, Equatable {
    case missingScript(String)
    case duplicateHandle(PapyrusObjectHandle)
    case unknownInitialValue(String)
    case invalidInitialValue(name: String, expected: String, actual: String)
}

public final class PapyrusRuntime {
    public let limits: PapyrusLimits
    public let nativeDispatch: any PapyrusNativeDispatch
    public let tally: PapyrusTally
    let coercion = PapyrusCoercion()
    let scriptLog = PapyrusScriptLog()
    /// `GotoState` and `GetState`, which every script has.
    let stateFunctions = PapyrusScriptIndex(.stateFunctions)

    public var scripts: [String: PexObject] = [:] {
        didSet {
            scriptChains.removeAll()
            indicesBySpelling.removeAll()
            indicesByKey.removeAll()
            indexChains.removeAll()
            scriptsGeneration &+= 1
        }
    }

    /// The source of each script, by its folded name.
    private(set) var sources: [String: PapyrusScriptSource] = [:]

    /// Changes whenever `scripts` does, so a cached lookup knows it may be stale.
    private(set) var scriptsGeneration = 0

    /// Instructions every script together may still run in this fixed step. The world
    /// runtime sets it for each step; outside a step nothing limits it.
    public var stepInstructionsLeft = Int.max
    /// `.game` makes every native but a non-delayed one return on the next fixed step.
    public var nativeTiming: PapyrusNativeTimingMode = .runToEnd

    public var instances: [PapyrusObjectHandle: PapyrusInstance] = [:] {
        didSet { variableGeneration.advance() }
    }

    /// Rises when an instance comes or goes, or one of their variables changes.
    public let variableGeneration = PapyrusVariableGeneration()
    /// Whether two handles name one form or alias, whose scripts are equal in a comparison.
    public var isSameObject: ((PapyrusObjectHandle, PapyrusObjectHandle) -> Bool)?
    /// Another script instance on the same form that is of the named type. The game lets a
    /// script be cast to another one of its form.
    public var siblingInstance: ((PapyrusObjectHandle, String) -> PapyrusObjectHandle?)?
    /// Whether the form behind a handle is an actor. A cast to `Actor` follows the form, not
    /// the scripts on it: a horse whose scripts extend `ObjectReference` is still an actor.
    public var isActorForm: ((PapyrusObjectHandle) -> Bool)?
    /// The alias script of the named type that serves the alias slot behind a handle.
    public var aliasSlotInstance: ((PapyrusObjectHandle, String) -> PapyrusObjectHandle?)?
    /// Whether a call other than the given one holds the lock of an instance, or still runs
    /// its `OnInit`.
    var isLocked: ((PapyrusObjectHandle, Interpreter) -> Bool)?
    /// The editor ID and form ID of a form, as the text of an object shows them.
    var formText: ((PapyrusObjectHandle) -> String?)?
    /// The world identity behind a handle, for fault text.
    public var describeHandle: ((PapyrusObjectHandle) -> String?)?
    /// Registers a script no attached script has named yet, such as the global script of a
    /// static call. False when it is missing or still loading.
    public var loadScript: ((String) -> Bool)?

    /// Each script's inheritance chain by folded name. A new script can complete a
    /// chain that stopped at a missing parent, so any change to `scripts` clears it.
    private var scriptChains: [String: [PexObject]] = [:]
    private var indicesBySpelling: [String: PapyrusScriptIndex] = [:]
    private var indicesByKey: [String: PapyrusScriptIndex] = [:]
    private var indexChains: [String: [PapyrusScriptIndex]] = [:]
    private var nextHandleValue: UInt64 = 1
    private var nextSuspensionValue: UInt64 = 1

    public init(
        files: [PexFile],
        nativeDispatch: any PapyrusNativeDispatch,
        limits: PapyrusLimits = .standard
    ) {
        self.limits = limits
        self.nativeDispatch = nativeDispatch
        tally = PapyrusTally(limits: limits)
        files.forEach(register)
    }

    @discardableResult
    public func makeInstance(
        scriptName: String,
        handle requestedHandle: PapyrusObjectHandle? = nil,
        initialValues: [String: PapyrusValue] = [:]
    ) throws -> PapyrusObjectHandle {
        guard let root = script(named: scriptName) else {
            throw PapyrusRuntimeError.missingScript(scriptName)
        }
        let handle = requestedHandle ?? allocateHandle()
        guard instances[handle] == nil else {
            throw PapyrusRuntimeError.duplicateHandle(handle)
        }
        let chain = try scriptChain(from: root.name)
        var storage: [String: [String: PapyrusValue]] = [:]
        for script in chain {
            storage[Self.key(script.name)] = initialStorage(for: script)
        }
        let instance = PapyrusInstance(
            handle: handle,
            rootScriptName: root.name,
            // A child with no auto state starts in its parent's (CK wiki, "States (Papyrus)").
            activeState: chain.lazy.map(\.automaticStateName).first { !$0.isEmpty } ?? "",
            variablesByScript: storage,
            generation: variableGeneration
        )
        for (name, value) in initialValues {
            guard let declaration = variable(named: name, in: chain) else {
                throw PapyrusRuntimeError.unknownInitialValue(name)
            }
            guard accepts(value, as: PapyrusType(name: declaration.variable.typeName)) else {
                throw PapyrusRuntimeError.invalidInitialValue(
                    name: name,
                    expected: declaration.variable.typeName,
                    actual: value.typeName
                )
            }
            _ = instance.setValue(
                value, named: name, declaredBy: declaration.script.name
            )
        }
        instances[handle] = instance
        return handle
    }

    func invoke(
        _ functionName: String,
        on handle: PapyrusObjectHandle,
        arguments: [PapyrusValue] = []
    ) -> PapyrusRunOutcome {
        tally.noteRun()
        return PapyrusRuntime.Interpreter(runtime: self).invoke(
            functionName, on: handle, arguments: arguments
        )
    }

    func setProperty(
        _ name: String,
        on handle: PapyrusObjectHandle,
        to value: PapyrusValue
    ) -> PapyrusRunOutcome {
        tally.noteRun()
        return PapyrusRuntime.Interpreter(runtime: self).setProperty(name, on: handle, to: value)
    }

    func invokeStatic(
        _ functionName: String,
        on scriptName: String,
        arguments: [PapyrusValue] = []
    ) -> PapyrusRunOutcome {
        tally.noteRun()
        return PapyrusRuntime.Interpreter(runtime: self).invokeStatic(
            functionName, on: scriptName, arguments: arguments
        )
    }

    public func script(named name: String) -> PexObject? {
        scripts[Self.key(name)]
    }

    /// The compiled form of the library script `name`, kept until the library changes.
    func index(named name: String) -> PapyrusScriptIndex? {
        if let known = indicesBySpelling[name] {
            return known
        }
        let key = Self.key(name)
        guard let script = scripts[key] else {
            return key == stateFunctions.key ? stateFunctions : nil
        }
        let index = indicesByKey[key] ?? PapyrusScriptIndex(script)
        indicesByKey[key] = index
        indicesBySpelling[name] = index
        return index
    }

    /// `scriptChain(from:)` as indices, child first.
    func indexChain(from name: String) throws(PapyrusFault) -> [PapyrusScriptIndex] {
        if let known = indexChains[name] {
            return known
        }
        let chain = try scriptChain(from: name).compactMap { index(named: $0.name) }
        indexChains[name] = chain
        return chain
    }

    public func instance(for handle: PapyrusObjectHandle) -> PapyrusInstance? {
        instances[handle]
    }

    public func scriptChain(from scriptName: String) throws(PapyrusFault) -> [PexObject] {
        let key = Self.key(scriptName)
        if let cached = scriptChains[key] {
            return cached
        }
        let chain = try uncachedScriptChain(from: scriptName)
        scriptChains[key] = chain
        return chain
    }

    private func uncachedScriptChain(from scriptName: String) throws(PapyrusFault) -> [PexObject] {
        var result: [PexObject] = []
        var visited: Set<String> = []
        var currentName = scriptName
        while let current = script(named: currentName) {
            let key = Self.key(current.name)
            guard visited.insert(key).inserted, result.count < limits.inheritanceDepth else {
                throw PapyrusFault.inheritanceDepthExceeded(script: current.name)
            }
            result.append(current)
            currentName = current.parentClassName
        }
        return result
    }

    func resolvesObject(_ handle: PapyrusObjectHandle, as typeName: String) -> Bool {
        guard
            let instance = instance(for: handle),
            let chain = attempt({ try scriptChain(from: instance.rootScriptName) })
        else {
            return false
        }
        return chain.contains { Self.matches($0.name, typeName) }
    }

    /// True when `typeName` or a parent declares a variable, as a script written for one
    /// form does and an engine type such as `Actor` does not. Loads the script on first use.
    func holdsVariables(_ typeName: String) -> Bool {
        if index(named: typeName) == nil {
            _ = loadScript?(typeName)
        }
        guard let chain = attempt({ try scriptChain(from: typeName) }) else { return false }
        return chain.contains { !$0.variables.isEmpty }
    }

    public func accepts(_ value: PapyrusValue, as type: PapyrusType) -> Bool {
        switch (value, type) {
        case (.none, .none), (.none, .object), (.none, .array):
            true
        case (.boolean, .boolean), (.integer, .integer), (.float, .float),
             (.string, .string):
            true
        case (.object, .object):
            true
        case let (.array(array), .array(elementType)):
            array.elementType == elementType
        default:
            false
        }
    }

    func runtimeValue(_ value: PexValue, typeName: String? = nil) -> PapyrusValue {
        switch value {
        case .null:
            typeName.map { PapyrusType(name: $0).defaultValue } ?? .none
        case .identifier:
            .none
        case let .string(value):
            .string(value)
        case let .integer(value):
            .integer(value)
        case let .float(value):
            .float(value)
        case let .boolean(value):
            .boolean(value)
        }
    }

    func allocateSuspensionID() -> UInt64 {
        defer { nextSuspensionValue &+= 1 }
        return nextSuspensionValue
    }

    nonisolated public static func key(_ value: String) -> String {
        PapyrusName.key(value)
    }

    nonisolated public static func matches(_ left: String, _ right: String) -> Bool {
        PapyrusName.matches(left, right)
    }

    private func allocateHandle() -> PapyrusObjectHandle {
        while instances[PapyrusObjectHandle(nextHandleValue)] != nil {
            nextHandleValue &+= 1
        }
        defer { nextHandleValue &+= 1 }
        return PapyrusObjectHandle(nextHandleValue)
    }

    /// First declaration wins, matching every lookup by name; see
    /// `docs/skyrim/scripting/papyrus-vm.md`.
    private func initialStorage(for script: PexObject) -> [String: PapyrusValue] {
        var values: [String: PapyrusValue] = [:]
        for variable in script.variables {
            let key = Self.key(variable.name)
            guard values[key] == nil else {
                tally.noteDuplicateVariable()
                continue
            }
            values[key] = runtimeValue(variable.initialValue, typeName: variable.typeName)
        }
        return values
    }
}

extension PapyrusRuntime {
    /// Adds a decoded file's objects to the script library, last writer wins,
    /// which is how a lazily loaded script joins a runtime built with an empty
    /// (or partial) file list.
    func register(_ file: PexFile) {
        for object in file.objects {
            scripts[Self.key(object.name)] = object
            sources[Self.key(object.name)] = PapyrusScriptSource(
                file: file.header.sourceFileName, debugInfo: file.debugInfo
            )
        }
    }

    private func variable(
        named name: String,
        in chain: [PexObject]
    ) -> (script: PexObject, variable: PexVariable)? {
        for script in chain {
            if let variable = script.variables.first(where: { Self.matches($0.name, name) }) {
                return (script, variable)
            }
        }
        return nil
    }
}
