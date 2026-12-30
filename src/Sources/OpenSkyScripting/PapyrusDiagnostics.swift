// Bounded execution policy, typed faults, outcomes, and coverage tally.

import Foundation
import OpenSkyFormatsPEX
public import OpenSkyScriptingInterface

nonisolated public struct PapyrusLimits: Equatable, Sendable {
    /// Instructions one call runs before it yields to the next tick.
    var instructionBudget = 100_000
    var callDepth = 256
    var inheritanceDepth = 64
    var arrayLength = 128
    var tallyNames = 256
    var faultRecords = 64
    public var nativeCallRecords = 1024

    public static let standard = PapyrusLimits()

    /// A headless sweep keeps every name it meets, so its report counts them all.
    public static let headless: PapyrusLimits = {
        var limits = PapyrusLimits()
        limits.tallyNames = 1_000_000
        return limits
    }()
}

nonisolated public enum PapyrusFault: Error, Equatable, Sendable {
    case callDepthExceeded(instruction: Int)
    case invalidJump(instruction: Int, target: Int)
    case typeMismatch(instruction: Int, expected: String, actual: String)
    case unknownOpcode(instruction: Int, rawValue: UInt8)
    case invalidOperand(instruction: Int, detail: String)
    case divideByZero(instruction: Int)
    case arrayBounds(instruction: Int, index: Int, count: Int)
    case arrayLimitExceeded(instruction: Int, requested: Int)
    case missingFunction(instruction: Int, script: String, function: String)
    case missingProperty(instruction: Int, script: String, property: String)
    case missingInstance(PapyrusObjectHandle)
    case inheritanceDepthExceeded(script: String)
    case invalidResume
    /// A failed operation with the text the game logs for it.
    case refused(instruction: Int, text: String)

    static let operandKind = "invalidOperand"

    var kind: String {
        switch self {
        case .callDepthExceeded: "callDepthExceeded"
        case .invalidJump: "invalidJump"
        case .typeMismatch: "typeMismatch"
        case .unknownOpcode: "unknownOpcode"
        case .invalidOperand: Self.operandKind
        case .divideByZero: "divideByZero"
        case .arrayBounds: "arrayBounds"
        case .arrayLimitExceeded: "arrayLimitExceeded"
        case .missingFunction: "missingFunction"
        case .missingProperty: "missingProperty"
        case .missingInstance: "missingInstance"
        case .inheritanceDepthExceeded: "inheritanceDepthExceeded"
        case .invalidResume: "invalidResume"
        case .refused: "refused"
        }
    }

    /// The log text of an error in script code, after which the function goes on
    /// (docs/skyrim/scripting/papyrus-values.md#what-a-failed-operation-leaves). Nil for
    /// damaged bytecode, which stops the call.
    var scriptErrorText: String? {
        switch self {
        case .callDepthExceeded:
            "Unable to push new stack frame"
        case let .typeMismatch(_, expected, actual):
            "Type mismatch: expected \(expected), got \(actual)"
        case .divideByZero:
            "Cannot divide by zero"
        case let .arrayBounds(_, index, count):
            "Array index \(index) is out of range (0-\(count - 1))"
        case let .arrayLimitExceeded(_, requested) where requested > 0:
            "Array size of \(requested) is too large, must be 128 or smaller"
        case let .arrayLimitExceeded(_, requested):
            "Array size of \(requested) must be greater then 0"
        case let .missingFunction(_, script, function):
            "Method \(function) not found on \(script). Aborting call and returning None"
        case let .missingProperty(_, script, property):
            "Property \(property) not found on \(script). Aborting call and returning None"
        case let .refused(_, text):
            text
        case .invalidJump, .unknownOpcode, .invalidOperand, .missingInstance,
             .inheritanceDepthExceeded, .invalidResume:
            nil
        }
    }
}

nonisolated public enum PapyrusRunOutcome {
    case completed(PapyrusValue)
    case faulted(PapyrusFault)
    case suspended(SuspendedCall)
}

nonisolated struct PapyrusTallySnapshot: Equatable, Sendable {
    let nativeCallTotal: Int
    let unimplementedNativeTotal: Int
    let suspensionTotal: Int
    let faultTotal: Int
}

nonisolated public final class PapyrusTally {
    public let limits: PapyrusLimits

    private(set) var runs = 0
    private(set) var instructionsExecuted = 0
    /// Indexed by opcode byte, because the run loop counts every instruction.
    private var countsByOpcodeByte = [Int](repeating: 0, count: 256)
    private(set) var nativeCallCounts: [String: Int] = [:]
    private(set) var nativeCallTotal = 0
    private(set) var unnamedNativeCalls = 0
    private(set) var unimplementedNativeCounts: [String: Int] = [:]
    private(set) var unimplementedNativeTotal = 0
    private(set) var unnamedUnimplementedNatives = 0
    private(set) var nativeFailureCounts: [String: Int] = [:]
    private(set) var nativeFailureTotal = 0
    private(set) var deferredAnimationTotal = 0
    private(set) var stubbedNativeTotal = 0
    /// Failed natives by name and reason, digits folded to `#`, so one reason is one name.
    private(set) var nativeFailureReasons: [String: Int] = [:]
    /// The natives that answered a stub or deferred an animation, by name.
    private(set) var deviationCounts: [String: Int] = [:]
    /// Natives that answered None where their signature promises a value, by name.
    private(set) var noneAnswerCounts: [String: Int] = [:]
    /// Activations refused because the chain reached
    /// `PapyrusWorldRuntime.maximumActivationDepth`.
    private(set) var activationRecursionCappedTotal = 0
    /// Variables skipped because an earlier one in the same object has the
    /// same case-folded name; the first declaration wins.
    private(set) var duplicateVariableTotal = 0
    private(set) var suspensionTotal = 0
    /// Native calls that returned a fixed step late under `PapyrusNativeTimingMode.game`.
    public private(set) var delayedNativeTotal = 0
    /// Method calls on `None`, which return the declared default instead of faulting.
    private(set) var noneReceiverTotal = 0
    private(set) var faultTotal = 0
    private(set) var faultKindCounts: [String: Int] = [:]
    /// What each bad operand was, so a sweep row says which operand faulted.
    private(set) var operandFaultCounts: [String: Int] = [:]
    private(set) var faults: [PapyrusFault] = []
    /// Kept past the `faults` cap, so an event can name the newest fault.
    private(set) var lastFault: String?

    public init(limits: PapyrusLimits = .standard) {
        self.limits = limits
    }

    var rankedUnimplementedNatives: [(name: String, count: Int)] {
        Self.ranked(unimplementedNativeCounts)
    }

    var rankedNativeFailures: [(name: String, count: Int)] {
        Self.ranked(nativeFailureCounts)
    }

    var rankedFaultKinds: [(name: String, count: Int)] {
        Self.ranked(faultKindCounts)
    }

    var snapshot: PapyrusTallySnapshot {
        PapyrusTallySnapshot(
            nativeCallTotal: nativeCallTotal,
            unimplementedNativeTotal: unimplementedNativeTotal,
            suspensionTotal: suspensionTotal,
            faultTotal: faultTotal
        )
    }

    func noteRun() {
        runs += 1
    }

    func noteInstruction(_ opcode: PexOpcode) {
        instructionsExecuted += 1
        countsByOpcodeByte[Int(opcode.rawValue)] += 1
    }

    var opcodeCounts: [PexOpcode: Int] {
        var counts: [PexOpcode: Int] = [:]
        for (byte, count) in countsByOpcodeByte.enumerated() where count > 0 {
            counts[PexOpcode(rawValue: UInt8(byte))] = count
        }
        return counts
    }

    func noteNative(_ call: PapyrusNativeCall) {
        nativeCallTotal += 1
        let name = call.qualifiedName
        if nativeCallCounts[name] != nil || nativeCallCounts.count < limits.tallyNames {
            nativeCallCounts[name, default: 0] += 1
        } else {
            unnamedNativeCalls += 1
        }
    }

    func noteNativeFailure(
        _ failure: PapyrusNativeFailure,
        call: PapyrusNativeCall
    ) {
        switch failure {
        case .unimplemented:
            unimplementedNativeTotal += 1
            if
                unimplementedNativeCounts[call.qualifiedName] != nil
                || unimplementedNativeCounts.count < limits.tallyNames
            {
                unimplementedNativeCounts[call.qualifiedName, default: 0] += 1
            } else {
                unnamedUnimplementedNatives += 1
            }
        case let .invalidArguments(_, detail), let .noNativeObject(_, detail),
             let .objectError(_, detail):
            nativeFailureTotal += 1
            Self.bump(
                &nativeFailureCounts,
                call.qualifiedName,
                limit: limits.tallyNames
            )
            let reason = String(detail.prefix(120).map { $0.isNumber ? "#" : $0 })
            Self.bump(
                &nativeFailureReasons, "\(call.qualifiedName): \(reason)", limit: limits.tallyNames
            )
        }
    }

    func noteDeviation(_ deviation: PapyrusNativeDeviation, call: PapyrusNativeCall) {
        switch deviation {
        case .deferredAnimation:
            deferredAnimationTotal += 1
            Self.bump(
                &deviationCounts,
                "deferred animation \(call.qualifiedName)",
                limit: limits.tallyNames
            )
        case .stubbed:
            stubbedNativeTotal += 1
            Self.bump(
                &deviationCounts,
                "stubbed native \(call.qualifiedName)",
                limit: limits.tallyNames
            )
        }
    }

    func noteNoneAnswer(_ call: PapyrusNativeCall) {
        Self.bump(&noneAnswerCounts, call.qualifiedName, limit: limits.tallyNames)
    }

    /// Every place the VM met something it does not handle and answered a default, each
    /// under a stable name (docs/opensky/tools/headless-sweeps.md, "Fallback counts").
    var fallbacks: [(name: String, count: Int)] {
        var entries: [(name: String, count: Int)] = []
        entries += unimplementedNativeCounts.map { ("unimplemented native \($0.key)", $0.value) }
        entries += nativeFailureReasons.map { ("failed native \($0.key)", $0.value) }
        entries += deviationCounts.map { ($0.key, $0.value) }
        entries += noneAnswerCounts.map { ("None from native \($0.key)", $0.value) }
        entries += faultKindCounts.filter { $0.key != PapyrusFault.operandKind }
            .map { ("fault \($0.key)", $0.value) }
        entries += operandFaultCounts
            .map { ("fault \(PapyrusFault.operandKind): \($0.key)", $0.value) }
        for (name, count) in [
            ("unimplemented native, name not kept", unnamedUnimplementedNatives),
            ("call on a None receiver", noneReceiverTotal),
            ("activation past the depth cap", activationRecursionCappedTotal)
        ] where count > 0 {
            entries.append((name, count))
        }
        return entries
    }

    /// One `Activate` refused because the activation chain hit its depth cap.
    func noteActivationRecursionCapped() {
        activationRecursionCappedTotal += 1
    }

    func noteDuplicateVariable() {
        duplicateVariableTotal += 1
    }

    func noteSuspension() {
        suspensionTotal += 1
    }

    func noteDelayedNative() {
        delayedNativeTotal += 1
    }

    func noteNoneReceiver() {
        noneReceiverTotal += 1
    }

    func noteFault(_ fault: PapyrusFault, in script: String? = nil) {
        faultTotal += 1
        lastFault = script.map { "\($0): \(fault)" } ?? "\(fault)"
        faultKindCounts[fault.kind, default: 0] += 1
        if case let .invalidOperand(_, detail) = fault {
            Self.bump(&operandFaultCounts, detail, limit: limits.tallyNames)
        }
        if faults.count < limits.faultRecords {
            faults.append(fault)
        }
    }

    private static func ranked(
        _ counts: [String: Int]
    ) -> [(name: String, count: Int)] {
        counts
            .sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }
            .map { ($0.key, $0.value) }
    }

    private static func bump(
        _ counts: inout [String: Int],
        _ name: String,
        limit: Int
    ) {
        if counts[name] != nil || counts.count < limit {
            counts[name, default: 0] += 1
        }
    }
}
