import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

/// A cast to `Actor` follows the form: a horse whose own script extends `ObjectReference`
/// still casts, and an `Actor` method on it runs, as a trigger script that checks
/// `(akActionRef as Actor).GetActorBase()` needs.
@MainActor
struct PapyrusActorCastTests {
    typealias Support = PapyrusTestSupport

    @Test func anActorWithAReferenceScriptCastsToActor() throws {
        let (runtime, caller, horse, door) = try Self.world()
        let asActor = { (handle: PapyrusObjectHandle) in
            Support.value(runtime.invoke("IsActor", on: caller, arguments: [.object(handle)]))
        }
        #expect(asActor(horse) == .boolean(true))
        #expect(asActor(door) == .boolean(false))
    }

    @Test func anActorMethodRunsOnTheCastActor() throws {
        let (runtime, caller, horse, _) = try Self.world()
        let base = runtime.invoke("BaseOf", on: caller, arguments: [.object(horse)])
        #expect(Support.value(base) == .integer(7))
    }

    private static func world() throws -> (
        PapyrusRuntime, PapyrusObjectHandle, PapyrusObjectHandle, PapyrusObjectHandle
    ) {
        var registry = PapyrusNativeRegistry()
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor", functionName: "GetActorBase",
            body: { _, _ in .returned(.integer(7)) }
        ))
        let runtime = PapyrusRuntime(
            files: [PexFixture.runtimeFile(objects: [
                engineReference, engineActor, referenceScript, caller
            ])],
            nativeDispatch: registry
        )
        let horse = try runtime.makeInstance(scriptName: "HorseLoadScript")
        let door = try runtime.makeInstance(scriptName: "HorseLoadScript")
        runtime.isActorForm = { $0 == horse }
        let caller = try runtime.makeInstance(scriptName: "CallerScript")
        return (runtime, caller, horse, door)
    }

    private static let engineReference = PexFixture.runtimeObject(
        name: "ObjectReference", states: []
    )

    private static let engineActor = PexFixture.runtimeObject(
        name: "Actor",
        parent: "ObjectReference",
        states: [Support.state(functions: [(
            "GetActorBase",
            PexFixture.runtimeFunction(returnType: "Int", flags: .native, instructions: [])
        )])]
    )

    private static let referenceScript = PexFixture.runtimeObject(
        name: "HorseLoadScript",
        parent: "ObjectReference",
        variables: [PexVariable(
            name: "stage", typeName: "Int", userFlags: 0, initialValue: .integer(0)
        )],
        states: []
    )

    private static let caller = PexFixture.runtimeObject(
        name: "CallerScript",
        states: [Support.state(functions: [
            (
                "IsActor",
                PexFixture.runtimeFunction(
                    returnType: "Bool",
                    parameters: [PexTypedName(name: "ref", typeName: "ObjectReference")],
                    locals: [
                        PexTypedName(name: "actorRef", typeName: "Actor"),
                        PexTypedName(name: "result", typeName: "Bool")
                    ],
                    instructions: [
                        PexInstruction(
                            opcode: .cast, operands: [.identifier("actorRef"), .identifier("ref")]
                        ),
                        PexInstruction(
                            opcode: .cast,
                            operands: [.identifier("result"), .identifier("actorRef")]
                        ),
                        PexInstruction(opcode: .returnValue, operands: [.identifier("result")])
                    ]
                )
            ),
            (
                "BaseOf",
                PexFixture.runtimeFunction(
                    returnType: "Int",
                    parameters: [PexTypedName(name: "ref", typeName: "ObjectReference")],
                    locals: [
                        PexTypedName(name: "actorRef", typeName: "Actor"),
                        PexTypedName(name: "base", typeName: "Int")
                    ],
                    instructions: [
                        PexInstruction(
                            opcode: .cast, operands: [.identifier("actorRef"), .identifier("ref")]
                        ),
                        PexInstruction(opcode: .callMethod, operands: [
                            .identifier("GetActorBase"), .identifier("actorRef"),
                            .identifier("base"), .integer(0)
                        ]),
                        PexInstruction(opcode: .returnValue, operands: [.identifier("base")])
                    ]
                )
            )
        ])]
    )
}
