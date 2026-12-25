// The streamer lets a river carry the standing actors in it.

import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerNPCCurrentTests {
    private static let actor = CellStreamerNPCMovementTests.actor

    private static func river(speed: Float) throws -> CellStreamer {
        let water = try #require(WaterVolume(
            transform: MatrixMath.translation(SIMD3(0, 0, 0)),
            halfExtents: SIMD3(1000, 1000, 100), surface: 40,
            currents: [WaterCurrent(shape: .everywhere, linear: SIMD3(speed, 0, 0))]
        ))
        let streamer = try CellStreamerNPCMovementTests
            .streamerWithWalker(water: WaterVolumeSet(volumes: [water]))
        streamer.actors.npcStandingActors = {
            var standing = NPCNeighbour(key: actor, position: SIMD2(30, 30), radius: 20)
            standing.span = 0 ... 128
            return [standing, NPCNeighbour(key: .player, position: .zero, radius: 20)]
        }
        return streamer
    }

    @Test(arguments: [(speed: Float(600), moves: true), (speed: Float(0), moves: false)])
    func aStrongRiverCarriesAStandingActor(speed: Float, moves: Bool) throws {
        let streamer = try Self.river(speed: speed)
        for _ in 0 ..< 10 {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        }
        let place = streamer.actors.npcTransform(for: Self.actor)?.position.x ?? 30
        #expect((place > 40) == moves)
    }
}
