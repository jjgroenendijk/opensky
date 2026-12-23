// The share of an actor under water, from its feet and its height alone.

@testable import OpenSkyPhysics
import Testing

struct ActorSubmersionTests {
    @Test func theShareCountsFromTheFeetAndStaysWithinOne() {
        #expect(ActorSubmersion.share(feetZ: -100, height: 128, surface: 12) == 0.875)
        #expect(ActorSubmersion.share(feetZ: 0, height: 100, surface: 500) == 1)
        #expect(ActorSubmersion.share(feetZ: 0, height: 100, surface: -5) == 0)
    }

    @Test func noWaterOrNoHeightIsDry() {
        #expect(ActorSubmersion.share(feetZ: 0, height: 100, surface: nil) == 0)
        #expect(ActorSubmersion.share(feetZ: 0, height: 0, surface: 50) == 0)
        #expect(ActorSubmersion.share(feetZ: 0, height: 100, surface: .infinity) == 0)
    }
}
