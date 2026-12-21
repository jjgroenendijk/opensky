// Scene fragments under the Papyrus world runtime: a fragment without a script name queues
// nothing.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusSceneFragmentTests {
    @Test func aFragmentWithoutAScriptNameQueuesNothing() throws {
        let session = PapyrusWorldFixture.session(objects: [], entries: [])
        PapyrusWorldFixture.drain(session.world)
        let scene = try Scene(record: ESMFixture.record("SCEN", formID: 0x3000, fields: []))
        let key = ReferenceKey.plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x3000)

        #expect(!session.bridge.fragments.runSceneFragment(
            of: scene, key: key, scriptName: "", functionName: "Fragment_0"
        ))
        #expect(session.world.eventQueue.isEmpty)
    }

    /// A queued fragment holds its scene until the script ran it.
    @Test func aQueuedFragmentIsRunningUntilItsScriptReturns() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        let key = try #require(session.world.instancesByKey.keys.first)
        func isRunning() -> Bool {
            session.bridge.fragments.isSceneFragmentRunning(
                key: key.reference, scriptName: key.scriptName, functionName: "Fragment_0"
            )
        }
        #expect(!isRunning())
        session.world.enqueue(PapyrusScriptEvent(
            target: key, functionName: "Fragment_0", arguments: []
        ))
        #expect(isRunning())
        PapyrusWorldFixture.drain(session.world)
        #expect(!isRunning())
        #expect(!session.bridge.fragments.isSceneFragmentRunning(
            key: key.reference, scriptName: "", functionName: "Fragment_0"
        ))
    }
}
