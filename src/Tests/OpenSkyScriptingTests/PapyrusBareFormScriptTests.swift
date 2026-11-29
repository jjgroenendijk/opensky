import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

/// A form with no instance of a script that has variables is not of that script: a cast
/// to it gives `None`, and a call through a variable of that type is skipped.
@MainActor
struct PapyrusBareFormScriptTests {
    typealias Support = PapyrusTestSupport

    private static let bare = PapyrusObjectHandle(900)

    private var counter: PexObject {
        let hits = PexFixture.runtimeFunction(
            returnType: "Int",
            instructions: [op(.returnValue, .identifier("numHits"))]
        )
        return PexFixture.runtimeObject(
            name: "ProbeTrainerScript",
            variables: [PexVariable(
                name: "numHits", typeName: "Int", userFlags: 0, initialValue: .integer(3)
            )],
            states: [Support.state(functions: [("Hits", hits)])]
        )
    }

    private func run(
        _ function: PexFunction, targetType: String, extra: [PexObject] = []
    ) throws -> (value: PapyrusValue?, runtime: PapyrusRuntime) {
        let script = PexFixture.runtimeObject(
            name: "CallerScript",
            variables: [PexVariable(
                name: "target", typeName: targetType, userFlags: 0, initialValue: .null
            )],
            states: [Support.state(functions: [("Run", function)])]
        )
        let runtime = PapyrusRuntime(
            files: [PexFixture.runtimeFile(objects: [script, counter] + extra)],
            nativeDispatch: PapyrusRecordingNativeDispatch()
        )
        let caller = try runtime.makeInstance(
            scriptName: script.name, initialValues: ["target": .object(Self.bare)]
        )
        return (Support.value(runtime.invoke("Run", on: caller)), runtime)
    }

    @Test func aCallThroughATypedVariableIsSkippedWithoutTheScript() throws {
        let function = PexFixture.runtimeFunction(
            returnType: "Int",
            locals: [PexTypedName(name: "count", typeName: "Int")],
            instructions: [
                op(
                    .callMethod, .identifier("Hits"), .identifier("target"),
                    .identifier("count"), .integer(0)
                ),
                op(.returnValue, .identifier("count"))
            ]
        )
        let result = try run(function, targetType: "ProbeTrainerScript")
        #expect(result.value == .integer(0))
        #expect(result.runtime.tally.faultKindCounts.isEmpty)
    }

    @Test func aCastToAScriptWithVariablesGivesNone() throws {
        let function = PexFixture.runtimeFunction(
            returnType: "ProbeTrainerScript",
            locals: [PexTypedName(name: "trainer", typeName: "ProbeTrainerScript")],
            instructions: [
                op(.cast, .identifier("trainer"), .identifier("target")),
                op(.returnValue, .identifier("trainer"))
            ]
        )
        #expect(try run(function, targetType: "ObjectReference").value == PapyrusValue.none)
    }

    @Test func aCastToAnEngineTypeKeepsTheForm() throws {
        let actor = PexFixture.runtimeObject(name: "Actor", states: [])
        let function = PexFixture.runtimeFunction(
            returnType: "Actor",
            locals: [PexTypedName(name: "actor", typeName: "Actor")],
            instructions: [
                op(.cast, .identifier("actor"), .identifier("target")),
                op(.returnValue, .identifier("actor"))
            ]
        )
        let result = try run(function, targetType: "ObjectReference", extra: [actor])
        #expect(result.value == .object(Self.bare))
    }

    private func op(_ opcode: PexOpcode, _ operands: PexValue...) -> PexInstruction {
        PexInstruction(opcode: opcode, operands: operands)
    }
}
