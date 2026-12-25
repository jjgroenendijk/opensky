// What `game state` reads of a reference's scripts: the calls they wait in and
// their live variables.

import Foundation
@testable import OpenSkyFormatsPEX
@testable import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusWorldWaitReadoutTests {
    @Test func aWaitingScriptShowsItsCallAndVariables() throws {
        let waiter = PapyrusWorldFixture.eventScript(
            "WaiterScript",
            events: [
                ("OnLoad", PapyrusWorldFixture.probeBody(note: "waiter.done", waitSeconds: 0.1))
            ],
            variables: [
                PexVariable(name: "count", typeName: "Int", userFlags: 0, initialValue: .integer(3))
            ]
        )
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [waiter], nativeDispatch: PapyrusWorldProbeDispatch()
        )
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
        let target = PapyrusWorldFixture.key(objectID: 1, script: "WaiterScript")
        world.eventQueue = [PapyrusScriptEvent(
            target: target,
            functionName: "OnLoad",
            arguments: []
        )]
        #expect(world.scriptEvents.stepFixed().dispatched == 1)

        let waits = world.waits(on: target.reference)
        #expect(waits.map(\.script) == [target.scriptName])
        #expect(waits.map { $0.native.lowercased() } == ["utility.wait"])
        let instances = world.instances(on: target.reference)
        #expect(instances.map(\.script) == [target.scriptName])
        #expect(instances.first?.variables.count == 1)
        #expect(instances.first?.variables.first?.hasPrefix("count = ") == true)
        let other = PapyrusWorldFixture.key(objectID: 2, script: "WaiterScript").reference
        #expect(world.waits(on: other).isEmpty)
        #expect(world.instances(on: other).isEmpty)
    }

    @Test func aVariableOrATimerOfAScriptUsesAReference() throws {
        let holder = PapyrusWorldFixture.eventScript(
            "HolderScript", events: [],
            variables: ["held", "list"].map {
                PexVariable(
                    name: $0, typeName: "ObjectReference", userFlags: 0, initialValue: .null
                )
            }
        )
        let session = try PapyrusWorldFixture.session(objects: [holder], entries: [
            PapyrusWorldFixture.referenceEntry(
                objectID: 1, scripts: [.init("HolderScript", properties: [])]
            )
        ])
        let world = session.world
        let target = PapyrusWorldFixture.key(objectID: 1, script: "HolderScript")
        let handle = try #require(world.instancesByKey[target])
        let instance = try #require(world.runtime.instance(for: handle))
        let held = PapyrusWorldFixture.key(objectID: 2, script: "").reference
        let listed = PapyrusWorldFixture.key(objectID: 3, script: "").reference
        #expect(!world.isUsedByScript(held))
        #expect(instance.setValue(
            .object(world.objectHandle(for: held)), named: "held", declaredBy: "HolderScript"
        ))
        #expect(instance.setValue(
            .array(PapyrusArray(
                elementType: .object("ObjectReference"),
                elements: [.integer(1), .object(world.objectHandle(for: listed))]
            )),
            named: "list", declaredBy: "HolderScript"
        ))
        #expect(world.isUsedByScript(held))
        #expect(world.isUsedByScript(listed))
        #expect(!world.isUsedByScript(target.reference))
    }

    @Test func anUpdateTimerUsesItsReference() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        let reference = PapyrusUpdateTimerFixture.instanceKey.reference
        #expect(!session.world.isUsedByScript(reference))
        PapyrusUpdateTimerFixture.invoke(session, "RegisterForSingleUpdate", interval: 5)
        #expect(session.world.isUsedByScript(reference))
    }
}
