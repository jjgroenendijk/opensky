// A reference that only an effect's script watches: it hears the cell, but not the 3D
// (docs/skyrim/scripting/script-lifetime.md).

@testable import OpenSkyFormatsPEX
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusEffectCellEventTests {
    @Test func anEffectAloneHearsTheCellButNoModel() throws {
        let target = try PapyrusWorldFixture.referenceEntry(
            objectID: 0x900, scripts: [], isPersistent: true
        )
        let script = PapyrusWorldFixture.eventScript(
            PapyrusMagicEffectScriptTests.effectScript,
            events: ["OnCellAttach", "OnLoad", "OnCellDetach", "OnUnload"].map {
                ($0, PapyrusWorldFixture.probeBody(note: $0))
            }
        )
        let session = PapyrusWorldFixture.session(objects: [script], entries: [target])
        session.bridge.stores.magicEffectStore = try PapyrusMagicEffectScriptTests.store()
        session.bridge.effectEvents.skipMagicEffectJournal()
        session.worldState.set(
            ActiveEffectState(effects: [PapyrusMagicEffectScriptTests.effect(sequence: 1)]),
            for: target.key
        )
        session.bridge.effectEvents.queueMagicEffectEvents()
        PapyrusWorldFixture.drain(session.world)
        #expect(!session.dispatch.notes.contains("OnLoad"))

        session.world.detach(cell: PapyrusWorldFixture.cell)
        session.world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([target]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["OnCellDetach", "OnCellAttach"])
    }
}
