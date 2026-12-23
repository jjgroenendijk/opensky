// The player's recent blows on a friend go into the script state of a save and come back.

import OpenSkyFormatsESM
import OpenSkyScriptingInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct FriendlyHitsSaveTests {
    private static let friend = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private let store = FakeWorldStateStorePort()

    /// The script state that `ages` leave beside what the actor had already.
    private func saved(_ ages: [Double], over old: ScriptedReferenceState) throws
        -> ScriptedReferenceState
    {
        store.componentResult = old
        RuntimeStateFriendlyHitsSave.store([Self.friend: ages], in: store)
        return try #require(store.setCalls.last?.component as? ScriptedReferenceState)
    }

    @Test func theBlowsOfASaveComeBackAndLeaveTheStateAsItWas() throws {
        var ghost = ScriptedReferenceState()
        ghost.setFlag("ghost", true)
        let state = try saved([4, 1], over: ghost)
        #expect(state.flag("ghost") == true)
        store.componentResult = state
        store.sortedDirtyKeysResult = [Self.friend]
        let ages = RuntimeStateFriendlyHitsSave.take(from: store)
        #expect(ages == [Self.friend: [4, 1]])
        #expect(store.setCalls.last?.component as? ScriptedReferenceState == ghost)
    }

    @Test func aStateWithNothingElseIsReset() throws {
        store.componentResult = try saved([2], over: ScriptedReferenceState())
        RuntimeStateFriendlyHitsSave.store([Self.friend: []], in: store)
        #expect(store.resetKindForCalls.map(\.key) == [Self.friend])
        store.componentResult = nil
        store.sortedDirtyKeysResult = [Self.friend]
        #expect(RuntimeStateFriendlyHitsSave.take(from: store).isEmpty)
    }
}
