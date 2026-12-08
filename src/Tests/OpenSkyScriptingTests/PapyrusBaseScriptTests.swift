import Foundation
@testable import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusBaseScriptTests {
    @Test("a reference runs its base object's scripts beside its own")
    func baseScriptsAttach() throws {
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [
                PapyrusWorldFixture.fullEventScript("AScript"),
                PapyrusWorldFixture.fullEventScript("BScript")
            ],
            nativeDispatch: PapyrusWorldProbeDispatch()
        )
        let own = try PapyrusWorldFixture.referenceEntry(
            objectID: 1, scripts: [.init("BScript", properties: [])]
        )
        let base = try PapyrusWorldFixture.referenceEntry(
            objectID: 2, scripts: [.init("AScript", properties: [])]
        )
        let entry = RuntimeReferenceEntry(
            key: own.key, formID: own.formID, isPersistent: false, record: own.record,
            baseScripts: base.scripts
        )
        world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([entry]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        let names = world.instanceKeys(on: entry.key).map(\.scriptName)
        #expect(names == ["ascript", "bscript"])
    }

    @Test("an inherited reference script runs once with the base's values, and value 3 removes one")
    func inheritedAndRemovedScripts() throws {
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [
                PapyrusWorldFixture.setterScript("LimitScript"),
                PapyrusWorldFixture.fullEventScript("BScript")
            ],
            nativeDispatch: PapyrusWorldProbeDispatch()
        )
        let own = try PapyrusWorldFixture.referenceEntry(objectID: 1, scripts: [
            .init("LimitScript", flags: 1, properties: []),
            .init("BScript", flags: 3, properties: [])
        ])
        let base = try PapyrusWorldFixture.referenceEntry(objectID: 2, scripts: [
            .init("LimitScript", properties: [.init("Limit", .integer(2))]),
            .init("BScript", properties: [])
        ])
        let entry = RuntimeReferenceEntry(
            key: own.key, formID: own.formID, isPersistent: false, record: own.record,
            baseScripts: base.scripts
        )
        world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([entry]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        let keys = world.instanceKeys(on: entry.key)
        #expect(keys.map(\.scriptName) == ["limitscript"])
        let handle = try #require(keys.first.flatMap { world.instancesByKey[$0] })
        let instance = try #require(world.runtime.instance(for: handle))
        #expect(instance.value(named: "limitStore", declaredBy: "LimitScript") == .integer(2))
    }

    @Test("a reference's VMAD value reaches a full property's setter on attach")
    func fullPropertySetterRunsOnAttach() throws {
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [PapyrusWorldFixture.setterScript("LimitScript")],
            nativeDispatch: PapyrusWorldProbeDispatch()
        )
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: 1, scripts: [.init("LimitScript", properties: [.init("Limit", .integer(2))])]
        )
        world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([entry]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        let key = try #require(world.instanceKeys(on: entry.key).first)
        let handle = try #require(world.instancesByKey[key])
        let instance = try #require(world.runtime.instance(for: handle))
        #expect(instance.value(named: "limitStore", declaredBy: "LimitScript") == .integer(2))
    }
}
