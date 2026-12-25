// Calls that go wrong, by docs/skyrim/scripting/papyrus-values.md#calls-that-go-wrong.

import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusFailedCallTests {
    typealias Support = PapyrusTestSupport

    private static let defaultWarning =
        "warning: Assigning None to a non-object variable named \"result\""

    @Test func aMissingFunctionReturnsTheDefault() {
        #expect(log(of: method("Missing")) == [
            "error: Method Missing not found on CallScript. Aborting call and returning None",
            Self.defaultWarning
        ])
        #expect(log(of: op(
            .callStatic, .identifier("Tools"), .identifier("Missing"), .identifier("result"),
            .integer(0)
        )) == [
            "error: Static function Missing not found on object Tools. "
                + "Aborting call and returning None",
            Self.defaultWarning
        ])
        #expect(log(of: op(
            .callStatic, .identifier("Nowhere"), .identifier("Missing"), .identifier("result"),
            .integer(0)
        )) == [
            "error: Unable to obtain function call information - returning None",
            Self.defaultWarning
        ])
    }

    @Test func aNativeWithoutACodeIsUnbound() {
        #expect(log(of: method("Unwritten")) == [
            "error: Unbound native function \"Unwritten\" called", Self.defaultWarning
        ])
    }

    @Test func aNativeWithWrongArgumentsDoesNotRun() {
        #expect(log(of: method("Roll", .integer(1), .integer(2))) == [
            "error: Incorrect number of arguments passed. Expected 1, got 2.", Self.defaultWarning
        ])
        #expect(log(of: op(
            .callStatic, .identifier("Tools"), .identifier("Roll"), .identifier("result"),
            .integer(1), .string("six")
        )) == ["error: Type mismatch for argument 1.", Self.defaultWarning])
        #expect(log(of: method("Roll", .integer(1))) == [
            "error: Unbound native function \"Roll\" called", Self.defaultWarning
        ])
    }

    @Test func aNativeWithoutItsObjectSaysSo() {
        for (name, receiver) in [("GetPositionX", "door"), ("IsDead", "actor")] {
            let call = op(
                .callMethod, .identifier(name), .identifier(receiver), .identifier("result"),
                .integer(0)
            )
            #expect(log(of: call, natives: PapyrusNativeFunctions.standardRegistry) == [
                "error: Unable to call \(name) - no native object bound to the script object, "
                    + "or object is of incorrect type",
                Self.defaultWarning
            ])
        }
    }

    @Test func aMissingPropertyReturnsTheDefault() {
        #expect(log(of: op(
            .propertyGet, .identifier("Size"), .identifier("self"), .identifier("result")
        )) == [
            "error: Property Size not found on CallScript. Aborting call and returning None",
            Self.defaultWarning
        ])
        #expect(log(of: op(
            .propertyGet, .identifier("Size"), .identifier("stranger"), .identifier("result")
        ), expected: .integer(0)) == [
            "error: Property Size not found on Form. Aborting call and returning None",
            Self.defaultWarning
        ])
    }

    @Test func wrongArgumentsStopOnlyTheCall() {
        #expect(log(of: method("Echo")) == [
            "error: Incorrect number of arguments passed. Expected 1, got 0.", Self.defaultWarning
        ])
        #expect(log(of: method("Echo", .string("one"))) == [
            "error: Type mismatch for argument 1.", Self.defaultWarning
        ])
    }

    @Test func noneForANumberStillCalls() {
        #expect(log(of: method("Echo", .null)) == [
            "warning: Passing NONE to non-object argument 1.", Self.defaultWarning
        ])
        #expect(log(of: method("Echo", .integer(4)), expected: .integer(4)).isEmpty)
    }

    @Test func aFunctionWithoutAReturnGivesNone() {
        #expect(log(of: method("Silent")) == [Self.defaultWarning])
    }

    @Test func aStateCallOnAFormWithoutScriptsIsRefused() {
        let call = op(
            .callMethod, .identifier("GetState"), .identifier("stranger"), .identifier("result"),
            .integer(0)
        )
        #expect(log(of: call) == [
            "error: Unable to call GetState - no native object bound to the script object, "
                + "or object is of incorrect type",
            Self.defaultWarning
        ])
    }

    @Test func aNonDelayedNativeReturnsAtOnceWithoutTheScriptOfItsReceiver() {
        let dispatch = PapyrusRecordingNativeDispatch()
        let run = PexFixture.runtimeFunction(
            parameters: [PexTypedName(name: "target", typeName: "Actor")],
            instructions: ["RegisterForUpdate", "EnableNoWait", "GetLevel"].map {
                op(
                    .callMethod, .identifier($0), .identifier("target"),
                    .identifier("::nonevar"), .integer(0)
                )
            }
        )
        let script = PexFixture.runtimeObject(
            name: "CallScript", states: [Support.state(functions: [("Run", run)])]
        )
        let (runtime, handle) = Support.runtime(objects: [script], nativeDispatch: dispatch)
        runtime.nativeTiming = .game
        let outcome = runtime.invoke(
            "Run", on: handle, arguments: [.object(PapyrusObjectHandle(500))]
        )
        #expect(dispatch.calls.map(\.qualifiedName) == [
            "Form.RegisterForUpdate", "ObjectReference.EnableNoWait", "Actor.GetLevel"
        ])
        guard case .suspended = outcome else {
            Issue.record("GetLevel is delayed")
            return
        }
        #expect(runtime.tally.delayedNativeTotal == 1)
        #expect(PapyrusNativeTimingTable.nonDelayedOwner(
            of: "RegisterForUpdate", receiverScript: "ReferenceAlias"
        ) == nil)
    }

    // MARK: Fixtures

    private func method(_ name: String, _ arguments: PexValue...) -> PexInstruction {
        PexInstruction(opcode: .callMethod, operands: [
            .identifier(name), .identifier("self"), .identifier("result"),
            .integer(Int32(arguments.count))
        ] + arguments)
    }

    /// Runs `call` with 7 in its target and checks what it leaves there.
    private func log(
        of call: PexInstruction, expected: PapyrusValue = .integer(0),
        natives: PapyrusNativeRegistry = .empty
    ) -> [String] {
        let run = PexFixture.runtimeFunction(
            returnType: "Int",
            parameters: [
                PexTypedName(name: "stranger", typeName: "Form"),
                PexTypedName(name: "door", typeName: "ObjectReference"),
                PexTypedName(name: "actor", typeName: "Actor")
            ],
            locals: [PexTypedName(name: "result", typeName: "Int")],
            instructions: [
                op(.assign, .identifier("result"), .integer(7)), call,
                op(.returnValue, .identifier("result"))
            ]
        )
        let echo = PexFixture.runtimeFunction(
            returnType: "Int",
            parameters: [PexTypedName(name: "value", typeName: "Int")],
            instructions: [op(.returnValue, .identifier("value"))]
        )
        let silent = PexFixture.runtimeFunction(returnType: "Int", instructions: [])
        let unwritten = PexFixture.runtimeFunction(
            returnType: "Int", flags: .native, instructions: []
        )
        let roll = PexFixture.runtimeFunction(
            returnType: "Int", flags: .native,
            parameters: [PexTypedName(name: "sides", typeName: "Int")], instructions: []
        )
        let script = PexFixture.runtimeObject(name: "CallScript", states: [
            Support.state(functions: [
                ("Run", run), ("Echo", echo), ("Silent", silent), ("Unwritten", unwritten),
                ("Roll", roll)
            ])
        ])
        let tools = PexFixture.runtimeObject(
            name: "Tools", states: [Support.state(functions: [("Roll", roll)])]
        )
        let (runtime, handle) = Support.runtime(
            objects: [script, tools], nativeDispatch: natives
        )
        let outcome = runtime.invoke(
            "Run", on: handle,
            arguments: ([500, 501, 502] as [UInt64]).map { .object(PapyrusObjectHandle($0)) }
        )
        #expect(Support.value(outcome) == expected)
        return runtime.scriptLog.lines.messages
    }

    private func op(_ opcode: PexOpcode, _ operands: PexValue...) -> PexInstruction {
        PexInstruction(opcode: opcode, operands: operands)
    }
}
