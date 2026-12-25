// What a script error leaves behind, and the lock of an instance.

import Foundation
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

extension PapyrusRuntime.Interpreter {
    /// Runs one instruction. An error in script code is logged, and the function goes on.
    func stepLoggingErrors(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        do {
            return try step(instruction, frame: frame)
        } catch {
            try logScriptError(error)
            if let destination = instruction.callDestination {
                try write(.none, to: destination, frame: frame)
            }
            return .next
        }
    }

    /// Stores what a call returned. A value the target cannot hold leaves it as it was.
    func writeResult(
        _ value: PapyrusValue,
        to destination: PexValue,
        frame: PapyrusFrame
    ) throws(PapyrusFault) {
        do {
            try write(value, to: destination, frame: frame)
        } catch {
            try logScriptError(error)
        }
    }

    /// Throws `fault` again when it is damaged bytecode, which no script can go on from.
    private func logScriptError(_ fault: PapyrusFault) throws(PapyrusFault) {
        guard let text = fault.scriptErrorText else { throw fault }
        noteFault(fault)
        runtime.scriptLog.error(text)
    }

    func noteFault(_ fault: PapyrusFault) {
        var place = frames.last?.ownerScript.name
        if
            case let .missingInstance(handle) = fault,
            let receiver = runtime.describeHandle?(handle)
        {
            place = (place ?? "") + " on \(receiver)"
        }
        runtime.tally.noteFault(fault, in: place)
    }

    /// False when another call holds the lock of `instance`.
    func takeLock(of instance: PapyrusObjectHandle) -> Bool {
        guard runtime.isLocked?(instance, self) != true else { return false }
        lockedInstance = instance
        return true
    }

    var currentLock: PapyrusCallLock {
        PapyrusCallLock(
            call: ObjectIdentifier(self),
            instances: [lockedInstance, initializingInstance].compactMap(\.self)
        )
    }
}

nonisolated extension PexInstruction {
    /// Where a call or a property read stores its result. A failed one returns `None`; any
    /// other failed operation does not write its target.
    fileprivate var callDestination: PexValue? {
        let index: Int
        switch opcode {
        case .callMethod, .callStatic, .propertyGet: index = 2
        case .callParent: index = 1
        default: return nil
        }
        return operands.indices.contains(index) ? operands[index] : nil
    }
}
