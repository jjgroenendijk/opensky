// The scripts on a reference when its cell leaves the scene.

import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusBridgeCellDetachTests {
    /// Only a destroyed reference loses its scripts.
    @Test(arguments: [false, true])
    func detachingACellKeepsTheScriptsOfWhatStillExists(isDestroyed: Bool) throws {
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: 1, scripts: [VMADFixture.Script("AScript", properties: [])]
        )
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("AScript", events: [])],
            entries: [entry]
        )
        PapyrusWorldFixture.drain(session.world)
        #expect(!session.world.instancesByKey.isEmpty)

        if isDestroyed {
            session.worldState.set(
                ReferenceDeletionState.deleted, for: entry.key, in: PapyrusWorldFixture.cell
            )
        }
        session.bridge.detachScripts(from: PapyrusWorldFixture.cell)

        #expect(session.world.instancesByKey.isEmpty == isDestroyed)
    }
}
