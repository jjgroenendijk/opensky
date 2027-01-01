// The lines the script log gets for script data that a load cannot bring back. None has stack
// lines (docs/skyrim/scripting/papyrus-log.md#script-data-from-a-save).

import Foundation
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

/// One call of a saved chain. Calls count from the outermost one, which is 0.
struct PapyrusSavedCallPlace {
    let frame: Int
    let chain: UInt64

    var text: String {
        "in stack frame \(frame) in stack \(chain)"
    }
}

struct PapyrusSaveLog {
    /// The game writes no line for this script of the Creation Club.
    private static let silentScript = "ccqdrsse002_shelterscript"

    let log: PapyrusScriptLog

    private func isSilent(_ script: String) -> Bool {
        PapyrusName.matches(script, Self.silentScript)
    }

    // MARK: - Types

    func missingType(_ script: String) {
        guard !isSilent(script) else { return }
        log.write(
            .warning,
            "Unable to get type \(script) referenced by the save game. "
                + "Objects of this type will not be loaded."
        )
    }

    func missingVariable(_ name: String, of script: String) {
        guard !isSilent(script) else { return }
        log.write(
            .warning,
            "Variable \(name) on script \(script) loaded from save not found within the actual "
                + "object. This variable will be skipped."
        )
    }

    func retypedVariable(_ name: String, of script: String, savedType: String, exists: Bool) {
        guard !isSilent(script) else { return }
        log.write(
            .warning,
            exists
                ? "Type of variable \(name) on script \(script), which is \(savedType), doesn't "
                + "match the type loaded in the actual object. This variable will be skipped."
                : "Variable \(name) on script \(script) has an invalid type \(savedType) loaded "
                + "from save. This variable will be skipped."
        )
    }

    // MARK: - Instances and values

    /// The game makes every instance before it reads the data of any. The first line ends
    /// without the name of the object.
    func instancesNotMade(_ all: [(number: Int, script: String)]) {
        let instances = all.filter { !isSilent($0.script) }
        for instance in instances {
            log.write(.error, "Unable to re-create a \(instance.script) object attached to")
        }
        for instance in instances {
            log.write(.error, "Object \(Self.handle(instance.number)) not found on load")
        }
    }

    func unknownValueType(_ script: String) {
        guard !isSilent(script) else { return }
        log.write(.error, "Variable object type \(script) is unknown - data will be ignored")
    }

    func missingArray(number: Int) {
        log.write(
            .error,
            "Array handle \(Self.handle(number)) is missing from the array table - "
                + "variable value will be cleared"
        )
    }

    // MARK: - Calls

    func changedFunction(
        _ place: PexFunctionPlace, of script: String, at call: PapyrusSavedCallPlace,
        isInstalled: Bool
    ) {
        log.write(
            .warning,
            "Function \(script).\(place.state).\(place.name) \(call.text) "
                + (isInstalled ? "differs from" : "doesn't exist in")
                + " the in-game resource files - using version from save"
        )
    }

    func droppedChain(at call: PapyrusSavedCallPlace) {
        log.write(
            .error, "Failed to read stack frame \(call.frame) in stack \(call.chain) from save"
        )
        chainNotLoaded(at: call)
    }

    /// The saved values do not fit the function. `variable` is the first one with another type,
    /// and nil stands for another number of values.
    func valuesDoNotFit(
        _ place: PexFunctionPlace, of script: String, variable: String?,
        at call: PapyrusSavedCallPlace
    ) {
        if let variable {
            log.write(
                .warning,
                "Variable \(variable) \(call.text) loaded from save doesn't match compiled type - "
                    + "this function will be prevented from running"
            )
        }
        let state = place.state.isEmpty ? "the empty state" : "the \"\(place.state)\" state"
        log.write(
            .warning,
            "Function \(script).\(place.name) in \(state) differs since this save game was made - "
                + "function will not be resumed"
        )
        chainNotLoaded(at: call)
    }

    private func chainNotLoaded(at call: PapyrusSavedCallPlace) {
        log.write(
            .error,
            "Failed to load frame \(call.frame) data for stack \(call.chain) from save game"
        )
        log.write(.error, "Unable to load stack \(call.chain) from save game")
    }

    /// The instances and the arrays of a save count from 1.
    private static func handle(_ number: Int) -> String {
        "0x" + String(UInt32(truncatingIfNeeded: number), radix: 16, uppercase: true)
    }
}

extension PapyrusWorldRuntime {
    var saveLog: PapyrusSaveLog {
        PapyrusSaveLog(log: runtime.scriptLog)
    }
}
