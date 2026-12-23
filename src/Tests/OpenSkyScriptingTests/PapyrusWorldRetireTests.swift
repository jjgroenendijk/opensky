import Foundation
@testable import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldRetireTests {
    @Test("a waiting call of a retired instance never resumes")
    func aRetiredWaitNeverResumes() throws {
        let probe = PapyrusWorldProbeDispatch()
        let world = try Self.waitingWorld(probe: probe)
        world.lifecycle.retire(PapyrusWorldFixture.key(objectID: 1, script: "WaiterScript"))
        #expect(world.scheduler.pendingCount == 0)
        for _ in 0 ..< 10 {
            #expect(world.scriptEvents.stepFixed().resumed == 0)
        }
        #expect(probe.notes.isEmpty)
    }

    @Test("a wait goes on after its cell detaches, also when the reference is destroyed")
    func aWaitOutlivesTheDetach() throws {
        let probe = PapyrusWorldProbeDispatch()
        let world = try Self.waitingWorld(probe: probe)
        let key = PapyrusWorldFixture.key(objectID: 1, script: "WaiterScript")
        world.lifecycle.detach(cell: PapyrusWorldFixture.cell) { _ in true }
        #expect(world.scheduler.pendingCount == 1)
        #expect(world.retiringKeys.contains(key))
        for _ in 0 ..< 20 {
            world.scriptEvents.stepFixed()
        }
        #expect(probe.notes == ["waiter.done"])
        #expect(world.instancesByKey[key] == nil)
    }

    /// One instance whose `OnLoad` waits 0.1 s and then notes `waiter.done`.
    private static func waitingWorld(
        probe: PapyrusWorldProbeDispatch
    ) throws -> PapyrusWorldRuntime {
        let waiter = PapyrusWorldFixture.eventScript("WaiterScript", events: [
            ("OnLoad", PapyrusWorldFixture.probeBody(note: "waiter.done", waitSeconds: 0.1))
        ])
        let world = PapyrusWorldFixture.worldRuntime(objects: [waiter], nativeDispatch: probe)
        try world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([
                PapyrusWorldFixture.referenceEntry(
                    objectID: 1, scripts: [.init("WaiterScript", properties: [])]
                )
            ]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: false
        )
        world.eventQueue = [PapyrusScriptEvent(
            target: PapyrusWorldFixture.key(objectID: 1, script: "WaiterScript"),
            functionName: "OnLoad",
            arguments: []
        )]
        #expect(world.scriptEvents.stepFixed().dispatched == 1)
        #expect(world.scheduler.pendingCount == 1)
        return world
    }

    @Test("a retired instance's handle still names its reference")
    func aRetiredHandleStillNamesItsReference() throws {
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: 2, scripts: [.init("LeverScript", properties: [])]
        )
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [PapyrusWorldFixture.eventScript("LeverScript", events: [])],
            nativeDispatch: PapyrusWorldProbeDispatch()
        )
        world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([entry]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: false
        )
        let handle = world.objectHandle(for: entry.key)

        world.lifecycle.detach(cell: PapyrusWorldFixture.cell) { _ in true }
        #expect(world.instancesByKey.isEmpty)
        #expect(world.referenceKey(for: handle) == entry.key)
    }
}
