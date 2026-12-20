// The game side of `input walk`: the player's pose, the navmesh route, and its goal.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct AgentWalkAdapterTests {
    private let host = AgentHost()
    private let world: AgentWorldAdapter
    private let walk = FakeWalkPort()

    init() {
        world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        let session = FakeGameSessionPort()
        walk.feetPosition = [10, 20, 30]
        session.walkController = walk
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.gameSession = session
    }

    private func path(_ points: [SIMD3<Float>]) -> NavigationPathResult {
        .path(NavigationPath(
            waypoints: points, doorCrossings: [],
            stats: NavigationPathStats(nodesExpanded: 0, corridorTriangleCount: 0),
            corridor: [], cellSequences: [:], target: points.last ?? .zero
        ))
    }

    @Test func thePoseIsThePlayersFeet() throws {
        #expect(try world.walker.walkerPose().feet == [10, 20, 30])
    }

    @Test func aPathThatStopsShortEndsAtTheGoal() throws {
        host.fakeStreamer.findPathResult = path([[100, 0, 0]])
        let route = try world.walker.walkRoute(to: .point([300, 0, 0]), from: .zero)
        #expect(route.waypoints == [[100, 0, 0], [300, 0, 0]])
        #expect(route.onNavmesh)
    }

    @Test func aMissedPathIsAStraightLine() throws {
        host.fakeStreamer.findPathResult = .miss(.disconnected)
        let route = try world.walker.walkRoute(to: .point([300, 0, 0]), from: .zero)
        #expect(route.waypoints == [[300, 0, 0]])
        #expect(!route.onNavmesh)
    }

    @Test func anActorReferenceIsWalkedToItsFeet() throws {
        host.fakeStreamer.findPathResult = .miss(.disconnected)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: .player, feet: [5, 6, 7], name: "player"
        )
        let route = try world.walker.walkRoute(to: .reference("player"), from: .zero)
        #expect(route.waypoints == [[5, 6, 7]])
    }

    @Test func anUnloadedReferenceCannotBeWalkedTo() {
        #expect(throws: AgentFailure.self) {
            try world.walker.walkRoute(to: .reference("player"), from: .zero)
        }
    }
}
