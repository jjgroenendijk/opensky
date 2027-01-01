// The lock of a script instance and the order of the calls that wait for it:
// docs/skyrim/scripting/papyrus-threads.md. `Probe.Note` is a delayed global native, so
// it releases the lock and answers one step later.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
@testable import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusInstanceLockTests {
    private static let first = PapyrusWorldFixture.key(objectID: 1, script: "FirstScript")
    private static let second = PapyrusWorldFixture.key(objectID: 2, script: "SecondScript")

    private let probe = PapyrusWorldProbeDispatch()

    @Test("a delayed native on self keeps the lock, and a global one releases it")
    func onlyANativeOnSelfKeepsTheLock() throws {
        let world = try world(first: [
            ("OnLoad", [Self.slowOnSelf, Self.note("held")]),
            ("OnCellAttach", [Self.note("next")])
        ])
        queue(world, "OnLoad", on: Self.first)
        queue(world, "OnCellAttach", on: Self.first)
        world.scriptEvents.stepFixed()
        #expect(world.busyInstances == [Self.first])
        #expect(probe.notes.isEmpty)
        world.scriptEvents.stepFixed()
        #expect(probe.notes == ["held", "next"])
        #expect(world.busyInstances.isEmpty)
    }

    @Test("a call to a locked instance waits behind the events that wait since longer")
    func aCallWaitsItsTurn() throws {
        let world = try worldWithALockedSecond()
        queue(world, "OnCellAttach", on: Self.second)
        queue(world, "OnLoad", on: Self.first, with: Self.second)
        run(world)
        #expect(probe.notes == ["unlocked", "event", "ping", "back"])
    }

    @Test("an event waits behind a call that waits since longer")
    func anEventWaitsBehindTheCall() throws {
        let world = try worldWithALockedSecond()
        queue(world, "OnLoad", on: Self.first, with: Self.second)
        world.scriptEvents.stepFixed()
        #expect(world.scheduler.hasLockWaits)
        #expect(world.scheduler.pendingWaits.map(\.wake).contains(.realSeconds(0, answer: nil)))
        queue(world, "OnCellAttach", on: Self.second)
        run(world)
        #expect(probe.notes == ["unlocked", "ping", "event", "back"])
        #expect(!world.scheduler.hasLockWaits)
    }

    @Test("a call that waits for a lock waits again after a load")
    func aLockWaitComesBackAfterALoad() throws {
        let world = try worldWithALockedSecond()
        queue(world, "OnLoad", on: Self.first, with: Self.second)
        world.scriptEvents.stepFixed()
        let snapshot = world.callStates()
        #expect(snapshot.calls.count == 2)
        world.lifecycle.restore(calls: snapshot)
        run(world)
        #expect(probe.notes == ["unlocked", "ping", "back"])
    }

    @Test("a returning call goes ahead when the lock is free, and to the back when it is not")
    func aReturningCallGoesFirst() throws {
        let events: [(String, [PexInstruction])] = [
            ("OnLoad", [Self.note("one"), Self.note("two")]),
            ("OnCellAttach", [Self.note("event")]),
            ("OnCellDetach", [Self.slowOnSelf, Self.note("taker")])
        ]
        let world = try world(first: events)
        queue(world, "OnLoad", on: Self.first)
        world.scriptEvents.stepFixed()
        queue(world, "OnCellAttach", on: Self.first)
        run(world)
        #expect(probe.notes == ["one", "two", "event"])

        queue(world, "OnLoad", on: Self.first)
        queue(world, "OnCellDetach", on: Self.first)
        run(world)
        #expect(Array(probe.notes.dropFirst(3)) == ["one", "taker", "two"])
    }

    @Test("other calls to an instance wait until its OnInit has ended, waits included")
    func onInitKeepsOtherCallsOut() throws {
        let wait = PapyrusTestSupport.instruction(
            .callStatic, .identifier("Utility"), .identifier("Wait"),
            .identifier("::nonevar"), .integer(1), .float(0.1)
        )
        let world = try world(first: [
            ("OnInit", [wait, Self.note("init")]), ("OnLoad", [Self.note("load")])
        ])
        queue(world, "OnInit", on: Self.first)
        queue(world, "OnLoad", on: Self.first)
        world.scriptEvents.stepFixed()
        #expect(world.busyInstances == [Self.first])
        world.lifecycle.restore(calls: world.callStates())
        #expect(world.busyInstances == [Self.first])
        run(world)
        #expect(probe.notes == ["init", "load"])
    }

    @Test("a script as text shows the form ID of its form")
    func aScriptAsTextShowsTheFormID() throws {
        let world = try world(first: [])
        let runtime = world.runtime
        let handle = try #require(world.instancesByKey[Self.first])
        #expect(runtime.formText?(handle) == " (00000001)")
        #expect(runtime.formText?(world.objectHandle(for: .player)) == " (00000014)")
        #expect(runtime.formText?(world.objectHandle(for: .generated(5))) == " (FF000005)")
        #expect(runtime.formText?(PapyrusObjectHandle(9999))
            == "Unknown handle (000000000000270F)")
    }

    // MARK: Fixtures

    /// The second script holds its own lock for one step. The first one calls its `Ping`.
    private func worldWithALockedSecond() throws -> PapyrusWorldRuntime {
        let ping = PapyrusTestSupport.instruction(
            .callMethod, .identifier("Ping"), .identifier("other"),
            .identifier("::nonevar"), .integer(0)
        )
        let world = try world(
            first: [("OnLoad", [ping, Self.note("back")])],
            second: [
                ("OnLoad", [Self.slowOnSelf, Self.note("unlocked")]),
                ("OnCellAttach", [Self.note("event")]), ("Ping", [Self.note("ping")])
            ]
        )
        queue(world, "OnLoad", on: Self.second, with: Self.first)
        return world
    }

    private func queue(
        _ world: PapyrusWorldRuntime, _ name: String, on key: PapyrusInstanceKey,
        with other: PapyrusInstanceKey? = nil
    ) {
        let handle = other.flatMap { world.instancesByKey[$0] }
        world.firedOnInit.remove(key)
        world.enqueue(PapyrusScriptEvent(
            target: key, functionName: name, arguments: handle.map { [.object($0)] } ?? []
        ))
    }

    private func run(_ world: PapyrusWorldRuntime) {
        for _ in 0 ..< 8 {
            world.scriptEvents.stepFixed()
        }
    }

    private func world(
        first: [(String, [PexInstruction])], second: [(String, [PexInstruction])] = []
    ) throws -> PapyrusWorldRuntime {
        let scripts = [("FirstScript", first), ("SecondScript", second)].map { name, events in
            PapyrusWorldFixture.eventScript(name, events: events.map { event, instructions in
                (event, PexFixture.runtimeFunction(
                    parameters: event == "OnLoad"
                        ? [PexTypedName(name: "other", typeName: "SecondScript")] : [],
                    instructions: instructions
                ))
            })
        }
        let world = PapyrusWorldFixture.worldRuntime(objects: scripts, nativeDispatch: probe)
        world.runtime.nativeTiming = .game
        try world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index(scripts.enumerated().map { index, script in
                try PapyrusWorldFixture.referenceEntry(
                    objectID: UInt32(index + 1), scripts: [.init(script.name, properties: [])]
                )
            }),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        world.eventQueue = []
        world.pendingOnInit = []
        return world
    }

    /// A native no table names, on self: delayed, so it answers one step later.
    private static let slowOnSelf = PapyrusTestSupport.instruction(
        .callMethod, .identifier("SlowRead"), .identifier("self"),
        .identifier("::nonevar"), .integer(0)
    )

    private static func note(_ text: String) -> PexInstruction {
        PapyrusTestSupport.instruction(
            .callStatic, .identifier("Probe"), .identifier("Note"),
            .identifier("::nonevar"), .integer(1), .string(text)
        )
    }
}
