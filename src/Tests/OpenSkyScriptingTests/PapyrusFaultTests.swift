import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusFaultTests {
    typealias Support = PapyrusTestSupport

    @Test("a loop that uses up its slice yields and goes on with a new slice")
    func aRunawayLoopYields() {
        var limits = PapyrusLimits.standard
        limits.instructionBudget = 25
        let (runtime, handle) = runtime(
            instructions: [op(.jump, .integer(0))],
            limits: limits
        )
        guard case let .suspended(call) = runtime.invoke("Run", on: handle) else {
            Issue.record("expected a yield")
            return
        }
        #expect(call.request == .realSeconds(0))
        #expect(runtime.tally.instructionsExecuted == 25)
        guard case .suspended = call.resume(returning: nil) else {
            Issue.record("expected a second yield")
            return
        }
        #expect(runtime.tally.instructionsExecuted == 50)
    }

    @Test func aCallPastTheDepthCapReturnsNone() {
        var limits = PapyrusLimits.standard
        limits.callDepth = 3
        let call = op(
            .callMethod,
            .identifier("Run"),
            .identifier("self"),
            .identifier("::nonevar"),
            .integer(0)
        )
        let (runtime, handle) = runtime(instructions: [call], limits: limits)
        #expect(Support.value(runtime.invoke("Run", on: handle)) == PapyrusValue.none)
        #expect(runtime.tally.faults.map(\.kind) == ["callDepthExceeded"])
        #expect(runtime.scriptLog.lines.messages == ["error: Unable to push new stack frame"])
    }

    @Test func theSystemLogShowsALineOnce() {
        let log = PapyrusScriptLog()
        log.write(.error, "Cannot call GetValue() on a None object")
        log.write(.error, "Cannot call GetValue() on a None object") { [] }
        log.write(.warning, "Cannot call GetValue() on a None object")
        #expect(log.lines.total == 3)
        #expect(log.shownLines.count == 2)
    }

    @Test func invalidJumpIsAFault() {
        let (runtime, handle) = runtime(
            instructions: [op(.jump, .integer(100))]
        )
        #expect(Support.fault(runtime.invoke("Run", on: handle))?.kind == "invalidJump")
    }

    @Test func anOperandOfTheWrongTypeLeavesTheTarget() {
        let (runtime, handle) = runtime(
            locals: [PexTypedName(name: "result", typeName: "Int")],
            instructions: [
                op(
                    .integerAdd,
                    .identifier("result"),
                    .string("wrong"),
                    .integer(1)
                )
            ]
        )
        #expect(Support.value(runtime.invoke("Run", on: handle)) == PapyrusValue.none)
        #expect(runtime.tally.faults.map(\.kind) == ["typeMismatch"])
        #expect(
            runtime.scriptLog.lines.messages == ["error: Type mismatch: expected Int, got String"]
        )
    }

    @Test func aCallOnNoneReturnsTheDefaultAndGoesOn() {
        let (runtime, handle) = runtime(
            locals: [
                PexTypedName(name: "target", typeName: "ObjectReference"),
                PexTypedName(name: "result", typeName: "Int")
            ],
            instructions: [
                op(.assign, .identifier("result"), .integer(7)),
                op(
                    .callMethod, .identifier("GetCount"), .identifier("target"),
                    .identifier("result"), .integer(0)
                ),
                op(.returnValue, .identifier("result"))
            ]
        )
        guard case let .completed(value) = runtime.invoke("Run", on: handle) else {
            Issue.record("the call on None stopped the function")
            return
        }
        #expect(value == .integer(0))
        #expect(runtime.tally.noneReceiverTotal == 1)
    }

    @Test func aCastToAnotherScriptOnTheFormFindsItsSibling() {
        let (runtime, handle) = runtime(
            locals: [PexTypedName(name: "other", typeName: "OtherScript")],
            instructions: [
                op(.cast, .identifier("other"), .identifier("self")),
                op(.returnValue, .identifier("other"))
            ]
        )
        // A failed cast gives None (CK wiki "Cast Reference").
        #expect(Support.value(runtime.invoke("Run", on: handle)) == PapyrusValue.none)
        let sibling = PapyrusObjectHandle(99)
        runtime.siblingInstance = { $1 == "OtherScript" ? sibling : nil }
        guard case let .completed(value) = runtime.invoke("Run", on: handle) else {
            Issue.record("the cast to a sibling script faulted")
            return
        }
        #expect(value == .object(sibling))
    }

    @Test func unknownOpcodeIsAFault() {
        let (runtime, handle) = runtime(
            instructions: [op(.unknown(0xFF))]
        )
        #expect(Support.fault(runtime.invoke("Run", on: handle)) == .unknownOpcode(
            instruction: 0,
            rawValue: 0xFF
        ))
    }

    private func runtime(
        locals: [PexTypedName] = [],
        instructions: [PexInstruction],
        limits: PapyrusLimits = .standard
    ) -> (PapyrusRuntime, PapyrusObjectHandle) {
        let function = PexFixture.runtimeFunction(
            locals: locals,
            instructions: instructions
        )
        let script = PexFixture.runtimeObject(
            name: "FaultScript",
            states: [Support.state(functions: [("Run", function)])]
        )
        return Support.runtime(objects: [script], limits: limits)
    }

    private func op(_ opcode: PexOpcode, _ operands: PexValue...) -> PexInstruction {
        PexInstruction(opcode: opcode, operands: operands)
    }
}
