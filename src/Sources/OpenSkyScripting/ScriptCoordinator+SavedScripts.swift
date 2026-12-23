// Reads the scripts that a save names before the load restores them, because a new session
// holds only the scripts its cells and quests used so far.
// See docs/opensky/scripting/papyrus-world.md#script-state-in-a-save.

import OpenSkyFormatsPEX
import OpenSkyGameData
public import OpenSkyScriptingInterface

/// The files of a save's scripts, and the scripts that could not be read.
nonisolated struct PapyrusSavedScriptFiles: Sendable {
    var files: [PexFile] = []
    var failures: [String: AssetLoadFailure] = [:]
}

extension ScriptCoordinator {
    /// Puts every script the save names in the library, with its ancestors and the scripts
    /// they call global functions on. The files are read off the main actor. A script that is
    /// not in the install is logged; the restore then skips and counts its state.
    public func loadScripts(
        of instances: [PapyrusInstanceState], calls: PapyrusCallSnapshot
    ) async {
        guard let runtime, let readChain else { return }
        let names = Set(instances.map(\.key.scriptName)).union(calls.scriptNames)
        let read = await Self.readScripts(
            names.sorted() + PapyrusWorldRuntime.Lifecycle.referenceTypeScripts,
            known: runtime.runtime.scripts, readChain: readChain
        )
        runtime.lifecycle.register(read)
        for (name, failure) in read.failures.sorted(by: { $0.key < $1.key }) {
            Self.logUnavailable(name, failure)
        }
    }

    @concurrent
    nonisolated private static func readScripts(
        _ names: [String], known: [String: PexObject],
        readChain: @Sendable (String) throws -> [PexFile]
    ) async -> PapyrusSavedScriptFiles {
        var objects = known
        var read = PapyrusSavedScriptFiles()
        var pending = names
        var seen: Set<String> = []
        while let name = pending.popLast() {
            let key = PapyrusRuntime.key(name)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            if objects[key] == nil {
                do {
                    for file in try readChain(name)
                        where !file.objects
                        .contains(where: { objects[PapyrusRuntime.key($0.name)] != nil })
                    {
                        read.files.append(file)
                        for object in file.objects {
                            objects[PapyrusRuntime.key(object.name)] = object
                        }
                    }
                } catch {
                    read.failures[key] = AssetLoadFailure(error)
                }
            }
            guard let object = objects[key] else { continue }
            pending += object.staticCallScripts + [object.parentClassName]
        }
        return read
    }
}

nonisolated extension PapyrusCallSnapshot {
    /// The scripts of the waiting calls, the queued fragments, and the running effects.
    var scriptNames: Set<String> {
        Set(calls.flatMap(\.frames).map(\.script))
            .union(scripts.map(\.script))
            .union(fragmentEvents.map(\.target.scriptName))
            .union(questScripts.map(\.key.scriptName))
    }
}

extension PapyrusWorldRuntime.Lifecycle {
    /// A script that play loaded in the meantime stays as it is.
    func register(_ read: PapyrusSavedScriptFiles) {
        for file in read.files
            where !file.objects.contains(where: { world.runtime.script(named: $0.name) != nil })
        {
            world.runtime.register(file)
        }
        world.unresolvableScripts.formUnion(read.failures.keys)
    }
}
