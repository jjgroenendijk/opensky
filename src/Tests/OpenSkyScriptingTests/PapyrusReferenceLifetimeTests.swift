// The scripts of a persistent reference from the start, and the load events of a reference
// that is disabled (docs/skyrim/scripting/script-lifetime.md).

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusReferenceLifetimeTests {
    private static func entry(isPersistent: Bool = false) throws -> RuntimeReferenceEntry {
        try PapyrusWorldFixture.referenceEntry(
            objectID: 1, scripts: [.init("AScript", properties: [])], isPersistent: isPersistent
        )
    }

    @Test func aPersistentReferenceHasItsScriptsBeforeItsCellLoads() throws {
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.fullEventScript("AScript")], entries: []
        )
        let scripts = session.bridge.questScripts
        #expect(scripts.attachPersistentReferences() == 0, "no game data")
        let entry = try Self.entry(isPersistent: true)
        session.bridge.natives.session.persistentReferences = { [entry] }
        #expect(scripts.attachPersistentReferences() == 1)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["ascript.oninit"])
    }

    /// It has no 3D, so it is not loaded until something enables it.
    @Test func aDisabledReferenceHearsOfItsLoadWhenItIsEnabled() throws {
        let entry = try Self.entry()
        let store = WorldStateStore()
        store.set(ReferenceEnableState(isEnabled: false), for: entry.key)
        let events = ["OnCellAttach", "OnLoad", "OnUnload", "OnCellDetach"]
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("AScript", events: events.map {
                ($0, PapyrusWorldFixture.probeBody(note: $0))
            })],
            entries: [entry], worldState: store
        )
        session.bridge.advanceFrame(by: 0)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["OnCellAttach"])
        for (isEnabled, event) in [(true, "OnLoad"), (false, "OnUnload")] {
            store.set(ReferenceEnableState(isEnabled: isEnabled), for: entry.key)
            session.bridge.advanceFrame(by: 0)
            PapyrusWorldFixture.drain(session.world)
            #expect(session.dispatch.notes.last == event)
        }
        session.world.detach(cell: PapyrusWorldFixture.cell)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["OnCellAttach", "OnLoad", "OnUnload", "OnCellDetach"])
    }
}
