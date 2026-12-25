// The steps of GotoState: docs/skyrim/scripting/papyrus-vm.md#gotostate.

import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusGotoStateTests {
    private typealias Support = PapyrusTestSupport
    private static let key = PapyrusWorldFixture.key(objectID: 1, script: "StateScript")

    @Test func theEndEventStillSeesTheOldState() {
        let script = object([
            ("", [("Run", [Self.goto("Open"), Self.noteState])]),
            ("Shut", [("OnEndState", [Self.noteState])]),
            ("Open", [("OnBeginState", [Self.noteState])])
        ])
        #expect(notes(of: script) == ["Shut", "Open", "Open"])
    }

    @Test func theSameStateRunsBothEventsAgain() {
        let script = object([
            ("", [("Run", [Self.goto("Shut")])]),
            ("Shut", [("OnEndState", [Self.note("end")]), ("OnBeginState", [Self.note("begin")])])
        ])
        #expect(notes(of: script) == ["end", "begin"])
    }

    @Test func theOuterTargetWinsOverAChangeInTheEndEvent() {
        // OnEndState asks for "Third" once: it skips the call when `done` is true.
        let end = [
            Self.noteState,
            Support.instruction(.jumpTrue, .identifier("done"), .integer(3)),
            Support.instruction(.assign, .identifier("done"), .boolean(true)),
            Self.goto("Third")
        ]
        let script = object([
            ("", [("Run", [Self.goto("Open"), Self.noteState])]),
            ("Shut", [("OnEndState", end)]),
            ("Third", [("OnBeginState", [Self.noteState])])
        ])
        #expect(notes(of: script) == ["Shut", "Shut", "Third", "Open"])
    }

    @Test("a wait in OnEndState goes on after a load, and the new state follows")
    func aStateChangeGoesOnAfterALoad() throws {
        let script = object([
            ("", [("OnLoad", [Self.goto("Open")])]),
            ("Shut", [("OnEndState", [Self.wait(0.1)])]),
            ("Open", [("OnBeginState", [Self.noteState])])
        ])
        let saved = try Self.world(script, probe: PapyrusWorldProbeDispatch())
        saved.enqueue(PapyrusScriptEvent(target: Self.key, functionName: "OnLoad", arguments: []))
        saved.scriptEvents.stepFixed()
        let snapshot = saved.callStates()
        #expect(snapshot.calls.first?.frames.count == 3)

        let probe = PapyrusWorldProbeDispatch()
        let loaded = try Self.world(script, probe: probe)
        loaded.lifecycle.restore(calls: snapshot)
        for _ in 0 ..< 6 {
            loaded.scriptEvents.stepFixed()
        }
        #expect(probe.notes == ["Open"])
    }

    // MARK: Fixtures

    private func notes(of script: PexObject) -> [String] {
        let probe = PapyrusWorldProbeDispatch()
        let (runtime, handle) = Support.runtime(objects: [script], nativeDispatch: probe)
        guard case .completed = runtime.invoke("Run", on: handle) else {
            Issue.record("the state change stopped the function")
            return []
        }
        return probe.notes
    }

    /// `StateScript`, which starts in the state "Shut".
    private func object(
        _ states: [(String, [(String, [PexInstruction])])]
    ) -> PexObject {
        PexFixture.runtimeObject(
            name: "StateScript",
            automaticState: "Shut",
            variables: [PexVariable(
                name: "done", typeName: "Bool", userFlags: 0, initialValue: .boolean(false)
            )],
            states: states.map { state, functions in
                Support.state(state, functions: functions.map { name, instructions in
                    (name, PexFixture.runtimeFunction(
                        locals: [PexTypedName(name: "current", typeName: "String")],
                        instructions: instructions.flatMap {
                            $0 == Self.noteState ? [Self.readState, $0] : [$0]
                        }
                    ))
                })
            }
        )
    }

    private static func world(
        _ script: PexObject, probe: PapyrusWorldProbeDispatch
    ) throws -> PapyrusWorldRuntime {
        let world = PapyrusWorldFixture.worldRuntime(objects: [script], nativeDispatch: probe)
        try world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([PapyrusWorldFixture.referenceEntry(
                objectID: 1, scripts: [.init("StateScript", properties: [])]
            )]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        world.eventQueue = []
        return world
    }

    private static func goto(_ state: String) -> PexInstruction {
        Support.instruction(
            .callMethod, .identifier("GotoState"), .identifier("self"), .identifier("::nonevar"),
            .integer(1), .string(state)
        )
    }

    private static let readState = Support.instruction(
        .callMethod, .identifier("GetState"), .identifier("self"), .identifier("current"),
        .integer(0)
    )

    /// Notes the current state, which `object` reads in front of it.
    private static let noteState = Support.instruction(
        .callStatic, .identifier("Probe"), .identifier("Note"), .identifier("::nonevar"),
        .integer(1), .identifier("current")
    )

    private static func note(_ text: String) -> PexInstruction {
        Support.instruction(
            .callStatic, .identifier("Probe"), .identifier("Note"), .identifier("::nonevar"),
            .integer(1), .string(text)
        )
    }

    private static func wait(_ seconds: Float) -> PexInstruction {
        Support.instruction(
            .callStatic, .identifier("Utility"), .identifier("Wait"), .identifier("::nonevar"),
            .integer(1), .float(seconds)
        )
    }
}
