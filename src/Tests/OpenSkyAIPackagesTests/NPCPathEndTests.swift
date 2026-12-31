// The turn a walk chooses before it arrives
// (docs/skyrim/ai/path-animations.md#animation-at-the-end-of-a-path).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCPathEndTests {
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)

    /// A straight walk of `length` along +X to a goal that faces +Y.
    private static func start(length: Float, endsExactly: Bool = false) -> NPCMoveStart {
        let goal = SIMD3<Float>(length, 0, 0)
        var start = NPCMovementRuntimeTests.start(
            actor: actor, path: NPCMovementRuntimeTests.path(waypoints: [goal], target: goal)
        )
        start.goalRadius = 50
        start.asksFacing = true
        start.limits.goalFacing = SIMD2(0, 1)
        start.limits.endsExactly = endsExactly
        return start
    }

    private static func world(_ clips: FakePathClips) -> NPCMovementWorld {
        var world = NPCMovementRuntimeTests.world()
        world.pathClips = clips.hooks
        world.movementSpeeds = { _ in
            var speeds = ActorMovementSpeeds(speeds: MovementType.Speeds(
                values: [80, 370, 80, 370, 80, 370, 80, 370, .pi, .pi, .pi]
            ))
            speeds.ramp = MovementRamp(
                accelerationTime: 0.25, decelerationTime: 0.25, angularAccelerationTime: 0.25
            )
            return speeds
        }
        return world
    }

    /// An actor that needs no turn at its goal forgets the turn it chose.
    @Test func aTurnThatIsNotNeededIsDropped() {
        var runtime = NPCMovementRuntime()
        _ = runtime.start(Self.start(length: 400))
        let clips = FakePathClips()
        clips.endClips = [PathClipFixture.clip("NPC_TurnLeft90", turn: .pi / 2)]
        while runtime.activeMoverCount > 0 {
            runtime.advance(by: 1.0 / 60, world: Self.world(clips))
        }
        #expect(runtime.pathEnds[Self.actor] != nil)
        runtime.dropPathEnd(of: Self.actor)
        #expect(runtime.pathEnds[Self.actor] == nil)
    }

    /// The page's example: 400 units and a radius of 50 give a choice after 175.5 units.
    @Test func theTurnIsChosenInTheMiddleOfTheLastStretch() throws {
        var start = Self.start(length: 400)
        start.gait = .walk
        var runtime = NPCMovementRuntime()
        _ = runtime.start(start)
        let clips = FakePathClips()
        clips.endClips = [PathClipFixture.clip("NPC_TurnLeft90", turn: .pi / 2)]
        let world = Self.world(clips)
        while clips.prepared.isEmpty, runtime.activeMoverCount > 0 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        let feet = try #require(runtime.transform(for: Self.actor)).position
        #expect(abs(feet.x - 175.5) < 3, "\(feet)")
        #expect(clips.played.isEmpty)
        #expect(runtime.readouts().first?.endMove == "chose NPC_TurnLeft90")
        // The conditions see the end of the walk, at the walk's speed.
        let facts = try #require(clips.asked.last)
        #expect(facts.pathingCheck?.targetSpeed == 0)
        #expect(facts.pathingCheck?.pathDirection == SIMD2(0, 1))
        #expect(abs(simd_length(facts.velocity) - 80) < 1)

        while runtime.activeMoverCount > 0 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        #expect(clips.releases == 0, "the set is kept for the turn")
        let asked = clips.asked.count
        let place = try #require(runtime.transform(for: Self.actor)).position
        var face = NPCMovementRuntimeTests.face(
            actor: Self.actor, target: place + SIMD3(0, 100, 0)
        )
        face.pace = .package
        runtime.face(face)
        for _ in 0 ..< 70 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        #expect(clips.asked.count == asked, "the list is not read again")
        #expect(clips.played == ["NPC_TurnLeft90"])
        #expect(abs((runtime.facing(for: Self.actor)?.yaw ?? 0) - .pi / 2) < 0.001)
        #expect(clips.releases == 1)
    }

    /// A short walk chooses while the actor still stands.
    @Test func aShortWalkChoosesAtOnce() {
        var runtime = NPCMovementRuntime()
        _ = runtime.start(Self.start(length: 60))
        let clips = FakePathClips()
        runtime.advance(by: 1.0 / 60, world: Self.world(clips))
        #expect(runtime.readouts().first?.endMove == "no clips")
    }

    /// A walk to an exact place goes on inside the radius until it stands there.
    @Test(arguments: [true, false])
    func onlyAnExactWalkGoesToThePlaceItself(isExact: Bool) throws {
        var runtime = NPCMovementRuntime()
        _ = runtime.start(Self.start(length: 400, endsExactly: isExact))
        let world = Self.world(FakePathClips())
        for _ in 0 ..< 1200 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        #expect(runtime.activeMoverCount == 0)
        let feet = try #require(runtime.transform(for: Self.actor)).position
        #expect(abs(400 - feet.x) < (isExact ? 3 : 51), "\(feet)")
    }
}
