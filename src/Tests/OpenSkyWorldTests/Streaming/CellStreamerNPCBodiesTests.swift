// An actor that is a ragdoll stands where its root body is, and the world state learns it at
// rest or at a save (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerNPCBodiesTests {
    private static let actor = CellStreamerNPCMovementTests.actor

    @Test func aBodyMovesItsActorAndWritesOnceItRests() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        var rests: [NPCMovementPersistence] = []
        streamer.actors.onNPCMovementPersist = { rests.append($0) }
        streamer.actors.followBody(
            of: Self.actor, to: SIMD3(60, 40, 12), heading: 1, isAtRest: false
        )
        let place = try #require(streamer.actors.npcTransform(for: Self.actor))
        #expect(place.position == SIMD3(60, 40, 12))
        #expect(place.rotation.z == 1)
        #expect(rests.isEmpty)
        streamer.actors.persistNPCMovementForSave()
        #expect(rests.map(\.transform.position) == [SIMD3(60, 40, 12)])
        streamer.actors.followBody(
            of: Self.actor, to: SIMD3(61, 40, 9), heading: 1, isAtRest: true
        )
        #expect(rests.last?.transform.position == SIMD3(61, 40, 9))
        #expect(rests.last?.reason == .halt)
        streamer.actors.persistNPCMovementForSave()
        #expect(rests.count == 2, "a body at rest is written already")
    }

    @Test func aBodyThatRestsOverTheBorderChangesItsCell() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        var handed: [CellSceneLocation?] = []
        streamer.actors.onNPCCellHandoff = { handed.append($0.cell) }
        streamer.actors.followBody(
            of: Self.actor, to: SIMD3(60, 40, 0), heading: 0, isAtRest: true
        )
        #expect(handed.isEmpty)
        streamer.actors.followBody(
            of: Self.actor, to: SIMD3(-20, 40, 0), heading: 0, isAtRest: true
        )
        #expect(handed == [.exterior(CellCoordinate(x: -1, y: 0))])
    }

    @Test func aKnockedDownActorKeepsItsHold() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        _ = streamer.actors.takeRiddenActor(Self.actor)
        streamer.actors.followBody(
            of: Self.actor, to: SIMD3(60, 40, 12), heading: 0, isAtRest: false
        )
        let hold = try #require(streamer.actors.riddenHold(of: Self.actor))
        #expect(hold.feetPosition == SIMD3(60, 40, 12))
        #expect(abs(hold.yaw - .pi / 2) < 0.001)
        #expect(streamer.npcMovementState.movingBodies.isEmpty)
    }

    @Test func aFallenActorIsHeldUntilItIsUp() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        #expect(streamer.actors.takeFallenActor(.generated(999)) == nil, "no such resident")
        let hold = try #require(streamer.actors.takeFallenActor(Self.actor))
        #expect(streamer.actors.riddenHold(of: Self.actor)?.feetPosition == hold.feetPosition)
        streamer.actors.releaseRiddenActor(Self.actor)
        streamer.actors.raiseFallenActor(Self.actor)
        #expect(streamer.actors.riddenHold(of: Self.actor) == nil)
    }
}
