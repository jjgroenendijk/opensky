// The cell and 3D events reach an alias script as they reach the script on the reference
// (docs/skyrim/scripting/script-lifetime.md).

@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct AliasCellEventTests {
    private static let events = ["OnCellAttach", "OnLoad", "OnCellLoad", "OnCellDetach", "OnUnload"]
    private static let ownScript = "OwnScript"

    private static func script(_ name: String, note: String) -> PexObject {
        PapyrusWorldFixture.eventScript(name, events: events.map {
            ($0, PapyrusWorldFixture.probeBody(note: "\(note).\($0.lowercased())"))
        })
    }

    private static func entry() throws -> RuntimeReferenceEntry {
        try PapyrusWorldFixture.referenceEntry(
            objectID: PapyrusQuestFixture.aliasReferenceObjectID,
            scripts: [VMADFixture.Script(ownScript, properties: [])],
            isPersistent: true
        )
    }

    private static func session() throws -> PapyrusWorldFixture.Session {
        try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(
                aliases: PapyrusQuestFixture.forcedAlias(),
                aliasScripts: [PapyrusQuestFixture.aliasScriptSection()]
            ),
            objects: PapyrusQuestFixture.objects([
                script(ownScript, note: "own"),
                script(PapyrusQuestFixture.aliasScript, note: "alias")
            ]),
            entries: [entry()]
        )
    }

    /// The notes that `change` adds, from the two scripts under test.
    private static func notes(
        in session: PapyrusWorldFixture.Session, _ change: () throws -> Void
    ) rethrows -> [String] {
        PapyrusWorldFixture.drain(session.world)
        let before = session.dispatch.notes.count
        try change()
        PapyrusWorldFixture.drain(session.world)
        return session.dispatch.notes.dropFirst(before).filter {
            $0.hasPrefix("own.") || $0.hasPrefix("alias.")
        }
    }

    @Test func theReferenceHearsEachEventBeforeItsAlias() throws {
        let session = try Self.session()
        let leaving = Self.notes(in: session) {
            session.world.detach(cell: PapyrusWorldFixture.cell)
        }
        #expect(leaving == [
            "own.oncelldetach", "alias.oncelldetach", "own.onunload", "alias.onunload"
        ])
        let entry = try Self.entry()
        let coming = Self.notes(in: session) {
            session.world.attach(
                cell: PapyrusWorldFixture.cell,
                references: RuntimeReferenceIndex(entries: [entry]),
                formIDResolver: PapyrusWorldFixture.resolver,
                firstIntegration: true
            )
        }
        #expect(Array(coming.prefix(4)) == [
            "own.oncellattach", "alias.oncellattach", "own.onload", "alias.onload"
        ])
    }

    @Test func aDisabledReferenceTellsItsAliasOfNoModel() throws {
        let session = try Self.session()
        PapyrusWorldFixture.drain(session.world)
        let key = ReferenceKey.plugin(
            name: PapyrusWorldFixture.pluginName,
            objectID: PapyrusQuestFixture.aliasReferenceObjectID
        )
        session.worldState.set(ReferenceEnableState(isEnabled: false), for: key)
        session.world.detach(cell: PapyrusWorldFixture.cell)
        let entry = try Self.entry()
        let coming = Self.notes(in: session) {
            session.world.attach(
                cell: PapyrusWorldFixture.cell,
                references: RuntimeReferenceIndex(entries: [entry]),
                formIDResolver: PapyrusWorldFixture.resolver,
                firstIntegration: true
            )
        }
        #expect(coming.contains("alias.oncellattach"))
        #expect(!coming.contains("alias.onload"))
    }
}
