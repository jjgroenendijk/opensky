// The seams that cast rays around an actor and read the water it stands in.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyRenderCore
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct RuntimeStateSurroundingsTests {
    private static let actor = ReferenceKey.plugin(name: "Test.esm", objectID: 1)
    private static let target = ReferenceKey.plugin(name: "Test.esm", objectID: 2)
    private let host = SessionHost()

    private func context() -> ConditionContext {
        var context = ConditionContext()
        RuntimeStateSurroundingsAdapter(game: host).addSeams(to: &context)
        return context
    }

    private var collision: FakeCellStreamerCollisionPort? {
        host.fakeStreamer.collision
    }

    @Test func anActorThatIsNotLoadedHasNoAnswer() {
        let context = context()
        #expect(context.cameraRoom.playerIsFirstPerson == nil)
        #expect(context.cameraRoom.freeRoom(Self.actor, .left) == nil)
        #expect(context.cameraRoom.targetVisibleRoom(Self.actor, Self.target, .left) == nil)
        #expect(context[resolution: ActorWaterResolution.self].isInDangerousWater(Self.actor)
            == nil)
    }

    @Test func aKillCameraIsNoFirstPersonView() {
        let session = FakeGameSessionPort()
        session.movementMode = .walk
        host.gameSession = session
        #expect(context().cameraRoom.playerIsFirstPerson == true)
        host.fakeCinematicCamera.isPlaying = true
        #expect(context().cameraRoom.playerIsFirstPerson == false)
    }

    @Test func aRayLeavesTheActorAtTheCheckHeight() throws {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: [10, 0, 0]
        )
        let collision = try #require(collision)
        let room = context().cameraRoom
        #expect(room.freeRoom(Self.actor, .front) == .greatestFiniteMagnitude)
        #expect(collision.nearestCollisionHitCalls.last?.origin == [10, 0, 48])
        #expect(collision.nearestCollisionHitCalls.last?.maximumDistance == 10000)
        collision.nearestCollisionHitResult = InteractionRayHit(
            reference: FormID(5), position: .zero, distance: 70
        )
        #expect(room.freeRoom(Self.actor, .front) == 70)
    }

    @Test func anActorNearTheSpotBlocksTheView() {
        // The one fake answer stands for both, so the look goes from the side to the start.
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        let room = context().cameraRoom
        #expect(room.targetVisibleRoom(Self.actor, Self.target, .right) == 320)
        host.fakeActorWorld.combatActorsResult = [Float(-32), 32].map { side in
            CombatActorObservation(
                key: ReferenceKey.plugin(name: "Test.esm", objectID: side < 0 ? 3 : 4),
                feet: [side, 0, 0]
            )
        }
        #expect(room.targetVisibleRoom(Self.actor, Self.target, .right) == 0)
    }

    @Test func aDeadOrUnloadedActorKeepsItsLastWaterMark() throws {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let water = context()[resolution: ActorWaterResolution.self]
        #expect(water.isInDangerousWater(Self.actor) == false)
        session.motion.waterMarks[Self.actor] = NamedBodies.dangerousMark
        #expect(water.isInDangerousWater(Self.actor) == true)
        // The body lies on land of a cell whose water hurts.
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: [0, 0, 100], isDead: true
        )
        try #require(collision).waterResult = NamedBodies.dangerousWater
        #expect(water.isInDangerousWater(Self.actor) == true)
        session.motion.waterMarks[Self.actor] = nil
        #expect(water.isInDangerousWater(Self.actor) == false)
    }

    @Test func anActorOnLandIsInNoDangerousWater() {
        host.gameSession = FakeGameSessionPort()
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        let water = context()[resolution: ActorWaterResolution.self]
        #expect(water.isInDangerousWater(Self.actor) == false)
    }
}
