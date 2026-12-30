// Native dispatch and suspension boundary for the Papyrus interpreter.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

extension PapyrusNativeCalls {
    func suspend(
        call: PapyrusNativeCall,
        request: PapyrusNativeSuspension,
        target: PapyrusResumeTarget,
        holdsInstance: Bool = false
    ) -> SuspendedCall {
        if !holdsInstance {
            interpreter.lockedInstance = nil
        }
        let id = runtime.allocateSuspensionID()
        interpreter.pendingResume = (id, target)
        runtime.tally.noteSuspension()
        return SuspendedCall(
            id: id,
            nativeCall: call,
            request: request,
            continuation: PapyrusContinuation(interpreter: interpreter),
            holdsInstance: interpreter.lockedInstance != nil,
            lock: interpreter.currentLock
        )
    }

    /// A used-up slice waits one tick and goes on, as the game's VM time-slices scripts
    /// (CK wiki "Papyrus INI Settings", `fUpdateBudgetMS`).
    func yieldSlice() -> SuspendedCall {
        let call = PapyrusNativeCall(
            kind: .staticFunction,
            scriptName: "Utility",
            functionName: "Wait",
            receiver: nil,
            arguments: [.float(0)],
            returnType: .none
        )
        return suspend(
            call: call, request: .realSeconds(0), target: .assign(.null), holdsInstance: true
        )
    }

    /// The call goes on once no other call holds the lock of `instance`.
    func waitForLock(of instance: PapyrusObjectHandle) -> SuspendedCall {
        let call = PapyrusNativeCall(
            kind: .method,
            scriptName: runtime.instance(for: instance)?.rootScriptName ?? "",
            functionName: "lock",
            receiver: instance,
            arguments: [],
            returnType: .none
        )
        return suspend(call: call, request: .lock(instance), target: .assign(.null))
    }

    func nativeFlow(
        _ call: PapyrusNativeCall,
        destination: PexValue
    ) throws(PapyrusFault) -> PapyrusFlow {
        let typedCall = call.returning(nativeReturnType(destination))
        let value: PapyrusValue
        switch dispatch(typedCall) {
        case let .returned(returned), let .deviated(returned, _):
            value = returned
        case let .failed(failure):
            value = failure.answersDefault ? typedCall.returnType.defaultValue : .none
        case let .suspended(request):
            return .suspended(suspend(
                call: typedCall,
                request: request,
                target: .assign(destination)
            ))
        }
        if let delayed = delay(typedCall, returning: value, target: .assign(destination)) {
            return .suspended(delayed)
        }
        guard let frame = interpreter.frames.last else {
            return .returned(value)
        }
        try interpreter.writeResult(value, to: destination, frame: frame)
        return .next
    }

    func nativeOutcome(
        _ call: PapyrusNativeCall,
        target: PapyrusResumeTarget
    ) -> PapyrusRunOutcome {
        let value: PapyrusValue
        switch dispatch(call) {
        case let .returned(returned), let .deviated(returned, _):
            value = returned
        case .failed:
            value = call.returnType.defaultValue
        case let .suspended(request):
            return .suspended(suspend(call: call, request: request, target: target))
        }
        if let delayed = delay(call, returning: value, target: target) {
            return .suspended(delayed)
        }
        return .completed(value)
    }

    /// Under game timing a native that is not non-delayed answers on the next fixed step. A
    /// delayed native on self keeps the lock meanwhile; every other one releases it.
    private func delay(
        _ call: PapyrusNativeCall,
        returning value: PapyrusValue,
        target: PapyrusResumeTarget
    ) -> SuspendedCall? {
        let timing = PapyrusNativeTimingTable.timing(of: call.key)
        guard runtime.nativeTiming == .game, timing != .nonDelayed else { return nil }
        runtime.tally.noteDelayedNative()
        let isOnSelf = call.kind != .staticFunction && call.receiver != nil
            && call.receiver == interpreter.lockedInstance
        return suspend(
            call: call, request: .realSecondsAnswering(0, value), target: target,
            holdsInstance: isOnSelf && timing == .delayed
        )
    }

    private func dispatch(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
        runtime.tally.noteNative(call)
        let result = runtime.nativeDispatch.invoke(withStack(call))
        switch result {
        case let .failed(failure):
            runtime.tally.noteNativeFailure(failure, call: call)
            log(failure, of: call)
        case let .deviated(_, deviation):
            runtime.tally.noteDeviation(deviation, call: call)
        case let .returned(value):
            if case .none = value, call.returnType != .none {
                runtime.tally.noteNoneAnswer(call)
            }
        case .suspended:
            break
        }
        return result
    }

    private func log(_ failure: PapyrusNativeFailure, of call: PapyrusNativeCall) {
        switch failure {
        case let .invalidArguments(_, detail):
            interpreter.logNativeError(detail, call: call)
        case let .objectError(_, detail):
            let object = call.receiver.map {
                interpreter.objectText($0, typed: call.scriptName)
            }
            interpreter.logNativeError(
                ScriptLogMessage.objectError(detail, object: object), call: call
            )
        case .unimplemented, .noNativeObject:
            interpreter.logError(errorText(of: failure, call: call))
        }
    }

    private func errorText(of failure: PapyrusNativeFailure, call: PapyrusNativeCall) -> String {
        if case .noNativeObject = failure {
            return Self.noObjectText(call.functionName)
        }
        let (script, function) = (call.scriptName, call.functionName)
        let owner = runtime.index(named: script)
        if owner?.declaresNative(function) == true {
            return "Unbound native function \"\(function)\" called"
        }
        guard call.kind == .staticFunction else {
            return "Method \(function) not found on \(script). "
                + "Aborting call and returning None"
        }
        return owner == nil
            ? "Unable to obtain function call information - returning None"
            : "Static function \(function) not found on object \(script). "
            + "Aborting call and returning None"
    }

    static func noObjectText(_ function: String) -> String {
        "Unable to call \(function) - no native object bound to the script object, "
            + "or object is of incorrect type"
    }

    /// `Debug.TraceStack` prints the callers, which only the interpreter knows.
    private func withStack(_ call: PapyrusNativeCall) -> PapyrusNativeCall {
        guard
            call.scriptName.caseInsensitiveCompare("Debug") == .orderedSame,
            call.functionName.caseInsensitiveCompare("TraceStack") == .orderedSame
        else { return call }
        let lines = interpreter.stackLines(innermost: call)
        var arguments = Array(call.arguments.prefix(2))
        while arguments.count < 2 {
            arguments.append(arguments.isEmpty ? .string("Tracing stack on request") : .integer(0))
        }
        return PapyrusNativeCall(
            kind: call.kind,
            scriptName: call.scriptName,
            functionName: call.functionName,
            receiver: call.receiver,
            arguments: arguments + [.string(lines.joined(separator: "\n"))],
            returnType: call.returnType,
            key: call.key
        )
    }

    func nativeReturnType(_ destination: PexValue) -> PapyrusType {
        guard let frame = interpreter.frames.last else { return .none }
        if case let .identifier(name) = destination, frame.compiled.binding(for: name).isDiscard {
            return .none
        }
        return attempt { try interpreter.destinationType(destination, frame: frame) } ?? .none
    }
}
