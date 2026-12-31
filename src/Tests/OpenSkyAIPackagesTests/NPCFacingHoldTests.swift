// Turns on the spot (docs/skyrim/ai/path-animations.md#the-normal-turn).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCFacingHoldTests {
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    private static let frame: Float = 1.0 / 60

    /// A person: both turn rates 180 degrees a second, a race time of 0.25 s.
    private static var person: ActorMovementSpeeds {
        var speeds = ActorMovementSpeeds(speeds: MovementType.Speeds(
            values: [80, 370, 80, 370, 80, 370, 80, 370, .pi, .pi, .pi]
        ))
        speeds.ramp = MovementRamp(
            accelerationTime: 0.25, decelerationTime: 0.25, angularAccelerationTime: 0.25
        )
        return speeds
    }

    private static func world(_ clips: FakePathClips? = nil) -> NPCMovementWorld {
        var world = NPCMovementRuntimeTests.world()
        world.movementSpeeds = { _ in person }
        world.pathClips = clips?.hooks
        return world
    }

    /// Starts along +X; `degrees` counter-clockwise from there.
    private static func face(_ degrees: Float, pace: NPCTurnPace) -> NPCFaceStart {
        let yaw = degrees * .pi / 180
        var start = NPCMovementRuntimeTests.face(
            actor: actor, target: SIMD3(cosf(yaw), sinf(yaw), 0) * 100
        )
        start.angularTolerance = 5 * .pi / 180
        start.pace = pace
        return start
    }

    /// A turn on a package's path goes about 5 degrees past the heading, and a plain turn,
    /// which takes 1 s, ends on it.
    @Test(arguments: [(NPCTurnPace.package, 95, 0.87), (.plain, 90, 1)])
    func aTurnStopsSteeringInsideTheAllowedError(pace: NPCTurnPace, end: Float, time: Float) {
        var runtime = NPCMovementRuntime()
        runtime.face(Self.face(90, pace: pace))
        var seconds: Float = 0
        while runtime.facing(for: Self.actor)?.isSettled == false, seconds < 5 {
            runtime.advance(by: Self.frame, world: Self.world())
            seconds += Self.frame
        }
        let degrees = (runtime.facing(for: Self.actor)?.yaw ?? 0) * 180 / .pi
        #expect(abs(degrees - end) < 1, "\(degrees)")
        #expect(abs(seconds - time) < 0.12, "\(seconds)")
        // The same request does not start the turn again, and another heading does.
        runtime.face(Self.face(90, pace: pace))
        #expect(runtime.facing(for: Self.actor)?.isSettled == true)
        #expect(runtime.hasTurned(Self.actor, to: .pi / 2) == true)
        runtime.face(Self.face(0, pace: pace))
        #expect(runtime.facing(for: Self.actor)?.isSettled == false)
    }

    @Test func anActorThatLooksThereAlreadyMakesNoTurn() {
        var runtime = NPCMovementRuntime()
        runtime.face(Self.face(4, pace: .plain))
        #expect(runtime.activeFacingCount == 0)
    }

    /// A clip of the Path End list turns the actor instead, up to the heading.
    @Test func aPathEndIdleTurnsAStandingActor() {
        var runtime = NPCMovementRuntime()
        let clips = FakePathClips()
        clips.endClips = [PathClipFixture.clip("NPC_TurnLeft90", turn: 1.4)]
        clips.set = .loading
        runtime.face(Self.face(90, pace: .plain))
        let world = Self.world(clips)
        runtime.advance(by: 0.1, world: world)
        #expect(runtime.facing(for: Self.actor)?.yaw == 0)
        #expect(clips.asked.first?.pathingCheck?.targetSpeed == 0)
        clips.set = .ready
        for _ in 0 ..< 11 {
            runtime.advance(by: 0.1, world: world)
        }
        #expect(clips.played == ["NPC_TurnLeft90"])
        #expect(clips.releases == 1)
        #expect(abs((runtime.facing(for: Self.actor)?.yaw ?? 0) - .pi / 2) < 0.001)
        #expect(runtime.facing(for: Self.actor)?.isSettled == true)
        #expect(runtime.readouts().first?.endMove == "played NPC_TurnLeft90")
    }

    /// No idle and no clip set give the normal turn; a refusal ends the turn.
    @Test func whatPlaysNoIdleSaysWhy() {
        let clip = PathClipFixture.clip("Turn", turn: 1.4)
        let cases: [([NPCPathClip], String)] = [
            ([], "no clips"), ([clip], "no clip set for Turn"),
            ([clip], "graph refused Turn")
        ]
        for (found, report) in cases {
            var runtime = NPCMovementRuntime()
            let clips = FakePathClips()
            (clips.endClips, clips.takes) = (found, false)
            clips.set = report.hasPrefix("no clip set") ? .missing : .ready
            runtime.face(Self.face(90, pace: .plain))
            runtime.advance(by: 0.1, world: Self.world(clips))
            #expect(runtime.readouts().first?.endMove == report)
            let isRefusal = report.hasPrefix("graph refused")
            #expect(runtime.facing(for: Self.actor)?.isSettled == isRefusal)
        }
    }

    /// An actor with a face target of its own asks for no idle.
    @Test func aFaceTargetTurnsWithoutAnIdle() {
        var runtime = NPCMovementRuntime()
        let clips = FakePathClips()
        clips.endClips = [PathClipFixture.clip("Turn", turn: 1.4)]
        #expect(!runtime.isTurning(Self.actor))
        runtime.face(Self.face(90, pace: .faceTarget))
        runtime.advance(by: 0.1, world: Self.world(clips))
        #expect(clips.asked.isEmpty)
        #expect(runtime.isTurning(Self.actor))
        for _ in 0 ..< 40 {
            runtime.advance(by: 0.1, world: Self.world(clips))
        }
        #expect(!runtime.isTurning(Self.actor))
    }

    /// A clip that travels moves the actor over the ground.
    @Test func aClipThatTravelsMovesTheActor() {
        var runtime = NPCMovementRuntime()
        let clips = FakePathClips()
        clips.endClips = [
            PathClipFixture.clip("TurnLeft180", travel: SIMD2(0, 30), turn: .pi - 0.01)
        ]
        runtime.face(Self.face(179, pace: .plain))
        for _ in 0 ..< 12 {
            runtime.advance(by: 0.1, world: Self.world(clips))
        }
        let feet = runtime.transform(for: Self.actor)?.position ?? .zero
        #expect(simd_distance(feet, SIMD3(30, 0, 0)) < 0.5, "\(feet)")
    }

    /// A rate of 172 degrees a second runs out at 360 degrees a second in a second: 41
    /// degrees, without turning back.
    @Test func theRateOfAStoppedWalkRunsOut() throws {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(0, 400, 0)], target: SIMD3(0, 400, 0)
        )
        var runtime = NPCMovementRuntime()
        var stopped: [NPCMovementPersistence] = []
        runtime.onPersist = { stopped.append($0) }
        _ = runtime.start(NPCMovementRuntimeTests.start(actor: Self.actor, path: path))
        runtime.movers[Self.actor]?.raceRamp.turnController = AngleController(rate: 3)
        runtime.stop(Self.actor)
        let before = try #require(runtime.readouts().first)
        #expect(before.state == .halted)
        for _ in 0 ..< 60 {
            runtime.advance(by: Self.frame, world: Self.world())
        }
        let after = try #require(runtime.readouts().first)
        #expect(runtime.activeFacingCount == 0)
        #expect(after.state == .halted)
        #expect(abs(after.yaw - before.yaw - 9 / (4 * .pi)) < 0.02)
        #expect(stopped.map(\.reason) == [.halt, .turn])
    }

    /// A released turn keeps no heading, and only its rate runs out.
    @Test func aReleasedTurnRunsOut() {
        var runtime = NPCMovementRuntime()
        runtime.face(Self.face(170, pace: .plain))
        for _ in 0 ..< 12 {
            runtime.advance(by: Self.frame, world: Self.world())
        }
        let released = runtime.releaseFacing(Self.actor)
        #expect(released)
        #expect(runtime.hasTurned(Self.actor, to: 170 * .pi / 180) == nil)
        for _ in 0 ..< 60 {
            runtime.advance(by: Self.frame, world: Self.world())
        }
        #expect(runtime.activeFacingCount == 0)
        let degrees = (runtime.readouts().first?.yaw ?? 0) * 180 / .pi
        #expect(degrees > 5 && degrees < 60)
    }

    /// Root motion moves an actor whose turn is over, and not one that turns.
    @Test func rootMotionMovesOnlyASettledHold() {
        var runtime = NPCMovementRuntime()
        runtime.face(Self.face(90, pace: .plain))
        let early = runtime.shiftFacing(of: Self.actor, by: SIMD2(5, 0), turning: 0.1)
        #expect(!early)
        for _ in 0 ..< 90 {
            runtime.advance(by: Self.frame, world: Self.world())
        }
        let yaw = runtime.facing(for: Self.actor)?.yaw ?? 0
        let moved = runtime.shiftFacing(of: Self.actor, by: SIMD2(5, 0), turning: 0.1)
        #expect(moved)
        #expect(runtime.transform(for: Self.actor)?.position.x == 5)
        #expect(abs((runtime.facing(for: Self.actor)?.yaw ?? 0) - yaw - 0.1) < 1e-5)
    }
}
