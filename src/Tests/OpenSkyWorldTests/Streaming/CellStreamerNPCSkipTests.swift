// The loaded actors after time passed at once, and one that comes into the loaded area.
// Rules: docs/skyrim/actors/unloaded-actors.md.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerNPCSkipTests {
    private static let actor = CellStreamerNPCMovementTests.actor

    private static func position(_ streamer: CellStreamer) throws -> SIMD3<Float> {
        try #require(streamer.actors.npcTransform(for: actor)).position
    }

    @Test func aSkipTakesAWalkerToTheEndOfItsPath() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        let goal = SIMD3<Float>(150, 30, 0)
        #expect(streamer.actors.moveActor(Self.actor, to: goal) == .started)
        streamer.actors.skipNPCWalks(seconds: 900)
        #expect(try simd_distance(Self.position(streamer), goal) < 1)
        // A walker far from the camera does not step in every frame.
        for _ in 0 ..< 60 {
            streamer.actors.advanceNPCMovement(frameTime: 1 / 60)
        }
        #expect(!streamer.actors.isActorWalking(Self.actor))
    }

    @Test func anArrivingActorEndsItsWalkAndStandsClear() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        var rests: [NPCMovementPersistence] = []
        streamer.actors.onNPCMovementPersist = { rests.append($0) }
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        let place = SIMD3<Float>(100, 100, 0)
        var query = NavigationArrivalQuery(point: place, radius: 16)
        query.blockers = [NavigationBlocker(point: place, radius: 16)]
        #expect(streamer.actors.placeArrivingActor(Self.actor, query, heading: 1))
        #expect(!streamer.actors.isActorWalking(Self.actor))
        let transform = try #require(streamer.actors.npcTransform(for: Self.actor))
        #expect(simd_distance(transform.position, place) >= 32)
        #expect(transform.rotation.z == 1)
        #expect(rests.last?.transform.position == transform.position)
        #expect(rests.last?.reason == .halt)
    }

    /// Neither the navmesh nor the land has a place for it, so the actor keeps its own.
    @Test func anActorWithNoPointStaysWhereItIs() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        let place = SIMD3<Float>(100, 100, 0)
        var query = NavigationArrivalQuery(point: place, radius: 16)
        query.blockers = [NavigationBlocker(point: place, radius: 5000)]
        #expect(!streamer.actors.placeArrivingActor(Self.actor, query, heading: nil))
        query.blockers = []
        query.spread = NavigationSpread(center: place, radius: 5000)
        query.spread?.startsGame = true
        #expect(!streamer.actors.placeArrivingActor(Self.actor, query, heading: nil))
    }
}
