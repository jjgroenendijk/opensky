// An actor that is a ragdoll stands where its root body is, and the world state learns it at
// rest or at a save (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

import OpenSkyActorsInterface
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

    /// A scene that still holds the package asks for its walk again after the death.
    @Test func aDeathDuringAScenePackagesWalkKeepsTheActorAtItsBody() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        let store = WorldStateStore()
        streamer.runtimeStates.bind(to: store)
        let goal = SIMD3<Float>(150, 30, 0)
        #expect(streamer.actors.moveActor(Self.actor, to: goal) == .started)
        streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        store.set(
            ActorDeathState.justDied, for: Self.actor, in: .exterior(CellCoordinate(x: 0, y: 0))
        )
        let body = SIMD3<Float>(40, 32, 12)
        streamer.actors.followBody(of: Self.actor, to: body, heading: 0, isAtRest: true)
        #expect(!streamer.actors.isActorWalking(Self.actor))
        #expect(streamer.actors.moveActor(Self.actor, to: goal) == .dead)
        #expect(!streamer.actors.faceActor(Self.actor, towards: goal))
        #expect(streamer.actors.turnActor(
            Self.actor, toHeading: 2, within: 0.01, pace: .plain
        ) == nil)
        #expect(!streamer.actors.pushActor(Self.actor, velocity: SIMD2(200, 0)))
        for _ in 0 ..< 60 {
            streamer.actors.advanceNPCMovement(frameTime: 1.0 / 60)
        }
        #expect(streamer.actors.npcTransform(for: Self.actor)?.position == body)
    }

    /// A walk or a slide that runs when the body first moves ends there.
    @Test func aBodyEndsASlide() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        #expect(streamer.actors.knockActor(Self.actor, velocity: SIMD3(300, 0, 0)))
        let body = SIMD3<Float>(40, 32, 12)
        streamer.actors.followBody(of: Self.actor, to: body, heading: 0, isAtRest: false)
        #expect(streamer.actors.npcTransform(for: Self.actor)?.position == body)
    }
}
