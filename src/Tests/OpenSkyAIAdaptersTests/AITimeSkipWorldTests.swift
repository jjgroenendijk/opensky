// What the package world asks of the streamer and the menus while time passes at once.

import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AITimeSkipWorldTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = PackageRuntimeFixture.key(0x20)

    init() {
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    @Test func walksAndRestsGoToTheirPorts() {
        adapter.worlds.skipLoadedWalks(seconds: 900)
        #expect(host.fakeStreamer.actors.skipNPCWalksCalls == [900])
        let sleepWait = FakeSleepWaitMenuPort()
        host.fakeMenuScreens.sleepWait = sleepWait
        adapter.worlds.stopPlayerRest()
        #expect(sleepWait.stopRestCallCount == 1)
    }

    /// The player keeps the arriving actor clear from any distance.
    @Test func anArrivalNamesTheBodiesNearIt() throws {
        #expect(!adapter.worlds.placeOnNavmesh(Self.actor, spread: nil, heading: nil))
        #expect(host.fakeStreamer.actors.placeArrivingActorCalls.isEmpty, "it has no place")

        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        host.gameSession = session
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .one)
        host.fakeStreamer.actors.placeArrivingActorResult = true
        let spread = NavigationSpread(center: .zero, radius: 300)
        #expect(adapter.worlds.placeOnNavmesh(Self.actor, spread: spread, heading: 2))
        let call = try #require(host.fakeStreamer.actors.placeArrivingActorCalls.first)
        #expect(call.actor == Self.actor)
        #expect(call.heading == 2)
        #expect(call.query.point == .one)
        #expect(call.query.spread == spread)
        #expect(call.query.blockers.map(\.reach) == [.infinity])
    }
}
