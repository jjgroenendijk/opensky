// Debug natives. `TraceStack` reads the call stack the interpreter appends as a third
// argument. The rules are in docs/skyrim/scripting/papyrus-log.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.DebugNatives {
    private static var debugLogger: EngineLogger {
        EngineLogger(subsystem: Bundle.main.bundleIdentifier ?? "OpenSky", category: "PapyrusDebug")
    }

    public static func installDebug(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug",
            functionName: "Trace"
        ) { call, context in
            guard let message = string(call, at: 0) else {
                return failure(call, "Trace needs a string message")
            }
            let severity = integer(call, at: 1) ?? 0
            guard ScriptLogSeverity(papyrus: severity) != nil else {
                return rangeError(call, severity, context)
            }
            context.log.append("Trace: \(message)")
            context.logBook.trace(message)
            debugLogger.info("\(message, privacy: .public)")
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug",
            functionName: "TraceStack"
        ) { call, context in
            let message = string(call, at: 0) ?? "Tracing stack on request"
            let value = integer(call, at: 1) ?? 0
            guard let severity = ScriptLogSeverity(papyrus: value) else {
                return rangeError(call, value, context)
            }
            let stack = (string(call, at: 2) ?? "").split(separator: "\n").map(String.init)
            let text = ScriptLogMessage.text(severity, message, stack: stack)
            context.log.append(text)
            context.logBook.trace(text)
            switch severity {
            case .error: debugLogger.error("\(text, privacy: .public)")
            case .warning: debugLogger.warning("\(text, privacy: .public)")
            case .info: debugLogger.info("\(text, privacy: .public)")
            }
            return .returned(.none)
        })
        installUserLogs(into: &registry)
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug",
            functionName: "ToggleMenus"
        ) { call, context in
            guard
                let toggle = (context.world as? PapyrusWorldStateBridge)?.natives.player
                    .toggleMenus
            else {
                return failure(call, "ToggleMenus needs the HUD")
            }
            toggle()
            return .returned(.none)
        })
    }

    /// Written only with tracing on, as the text itself would be.
    private static func rangeError(
        _ call: PapyrusNativeCall, _ severity: Int32, _ context: PapyrusNativeContext
    ) -> PapyrusNativeResult {
        guard context.logBook.options.isTracing else {
            return .returned(call.returnType.defaultValue)
        }
        return failure(call, ScriptLogSeverity.rangeError(severity))
    }

    private static func installUserLogs(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug",
            functionName: "OpenUserLog"
        ) { call, context in
            guard let name = string(call, at: 0) else {
                return failure(call, "OpenUserLog needs a log name")
            }
            return .returned(.boolean(context.logBook.openUserLog(name)))
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug",
            functionName: "CloseUserLog"
        ) { call, context in
            if let name = string(call, at: 0) {
                context.logBook.closeUserLog(name)
            }
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Debug",
            functionName: "TraceUser"
        ) { call, context in
            let severity = integer(call, at: 2) ?? 0
            guard ScriptLogSeverity(papyrus: severity) != nil else {
                return rangeError(call, severity, context)
            }
            guard
                let name = string(call, at: 0), let message = string(call, at: 1),
                context.logBook.traceUser(name, message)
            else { return .returned(.boolean(false)) }
            context.log.append("\(name): \(message)")
            debugLogger.info("\(name, privacy: .public): \(message, privacy: .public)")
            return .returned(.boolean(true))
        })
    }
}
