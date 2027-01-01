// What the script log says about a running call: the call stack, and the text of an object
// (docs/skyrim/scripting/papyrus-log.md#stack-traces).

import Foundation
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

/// The file a script was compiled from, and its line numbers.
nonisolated struct PapyrusScriptSource {
    let file: String
    let debugInfo: PexDebugInfo?
}

extension PapyrusRuntime.Interpreter {
    func logError(_ text: String) {
        runtime.scriptLog.write(.error, text) { self.stackLines }
    }

    func logWarning(_ text: String) {
        runtime.scriptLog.write(.warning, text) { self.stackLines }
    }

    /// An error of the native `call`, whose own line comes first.
    func logNativeError(_ text: String, call: PapyrusNativeCall) {
        runtime.scriptLog.write(.error, text) { self.stackLines(innermost: call) }
    }

    func stackLines(innermost call: PapyrusNativeCall) -> [String] {
        let receiver = call.kind == .staticFunction ? nil : call.receiver
        let script = receiver.flatMap { runtime.instance(for: $0)?.rootScriptName }
        return [ScriptLogMessage.stackLine(
            object: receiver.map { objectText($0, typed: call.scriptName) },
            script: script ?? call.scriptName, function: call.functionName,
            file: ScriptLogMessage.nativeFile
        )] + stackLines
    }

    /// `[ScriptName < (0001A696)>]`. An object with no script shows `typeName`.
    func objectText(_ handle: PapyrusObjectHandle, typed typeName: String?) -> String {
        let script = runtime.instance(for: handle)?.rootScriptName ?? typeName ?? "Object"
        let text = "[\(script) <\(runtime.formText?(handle) ?? "")>]"
        return String(text.prefix(ScriptLogMessage.objectTextLimit))
    }

    /// The waiting calls, innermost first.
    private var stackLines: [String] {
        frames.reversed().map { frame in
            let owner = frame.ownerScript.name
            let script = frame.instanceHandle
                .flatMap { runtime.instance(for: $0)?.rootScriptName }
            let source = runtime.sources[PapyrusRuntime.key(owner)]
            let place = frame.compiled.place
            let isSaved = frame.compiled.isFromSave
            let line = runtime.scriptLog.showsLines && !isSaved
                ? source?.debugInfo?.line(
                    of: max(0, frame.instructionIndex - 1), in: place, object: owner
                ) : nil
            return ScriptLogMessage.stackLine(
                object: frame.instanceHandle.map { objectText($0, typed: owner) },
                script: script ?? owner, function: place.name,
                file: isSaved ? ScriptLogMessage.savedFile : source?.file ?? "", line: line
            )
        }
    }
}
