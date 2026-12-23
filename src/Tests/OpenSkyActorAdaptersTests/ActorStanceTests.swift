// An NPC's sneak flag for the conditions comes from its actor graph.

import OpenSkyActorAdapters
import OpenSkySessionTesting
import OpenSkyWorldTesting
import Testing

@MainActor
struct ActorStanceTests {
    @Test func anNPCSneaksWhileItsGraphDoes() {
        let host = ActorHost()
        let graphs = FakeActorGraphPort()
        host.fakeActorGraphWorld.graphs = graphs
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let key = PackageRuntimeFixture.key(0x20)
        graphs.isSneakingResult = true
        #expect(actors.isSneaking(key))
        graphs.isSneakingResult = false
        #expect(!actors.isSneaking(key))
        #expect(graphs.isSneakingCalls == [key, key])
        graphs.isSprintingResult = true
        #expect(actors.isSprinting(key))
    }
}
