// A fighter that keeps its face on a point while it walks another way.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverFacedWalkTests {
    private typealias Fixture = NPCMovementRuntimeTests

    private let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 7)

    /// A fighter at the origin that looks along +x and walks to `target` with its face on
    /// `face`. Forward it walks 80 and runs 370, back 70 and 200, to a side 75 and 300.
    private func runtime(
        to target: SIMD3<Float>, face: SIMD3<Float>?, isCombat: Bool = true
    ) -> (NPCMovementRuntime, NPCMovementWorld) {
        var start = Fixture.start(
            actor: actor, path: Fixture.path(waypoints: [.zero, target], target: target)
        )
        start.isCombat = isCombat
        start.gait = .run
        start.limits.facePoint = face
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)
        var world = Fixture.world(repath: Fixture.straightPath)
        let speeds = MovementType.Speeds(values: [75, 300, 75, 300, 80, 370, 70, 200, 3, 3])
        world.movementSpeeds = { _ in ActorMovementSpeeds(speeds: speeds) }
        return (runtime, world)
    }

    @Test func aStepBackKeepsTheFaceAndUsesTheBackwardSpeed() throws {
        var drives: [NPCLocomotionDriveUpdate] = []
        var (runtime, world) = runtime(to: SIMD3(-400, 0, 0), face: SIMD3(500, 0, 0))
        runtime.onDrive = { drives.append($0) }
        for _ in 0 ..< 10 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        let mover = try #require(runtime.movers[actor])
        #expect(abs(mover.yaw) < 0.001)
        #expect(mover.controller.feetPosition.x < -10)
        #expect(abs((mover.lastStep?.speed ?? 0) - 200) < 0.1)
        let intent = try #require(drives.last?.intent)
        #expect(abs(intent.moveForward + 1) < 0.001 && abs(intent.moveRight) < 0.001)
    }

    @Test func aStepToTheSideTurnsWithTheTarget() throws {
        var (runtime, world) = runtime(to: SIMD3(0, -400, 0), face: SIMD3(500, 0, 0))
        runtime.advance(by: 1.0 / 60, world: world)
        #expect(runtime.movers[actor]?.lastStep?.speed == 300)
        #expect(abs((runtime.movers[actor]?.yaw ?? 9)) < 0.001)
        runtime.faceWalk(of: actor, on: SIMD3(500, 500, 0))
        for _ in 0 ..< 60 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        let mover = try #require(runtime.movers[actor])
        let feet = mover.controller.feetPosition
        #expect(abs(mover.yaw - atan2(500 - feet.y, 500 - feet.x)) < 0.05)
        #expect(abs(feet.x) < 1 && feet.y < -100)
    }

    @Test func withoutAPointTheWalkerFacesItsWayAgain() throws {
        var (runtime, world) = runtime(to: SIMD3(0, 900, 0), face: SIMD3(500, 0, 0))
        runtime.advance(by: 1.0 / 60, world: world)
        let goesOn = runtime.faceWalk(of: actor, on: nil)
        #expect(goesOn)
        for _ in 0 ..< 90 {
            runtime.advance(by: 1.0 / 60, world: world)
        }
        let mover = try #require(runtime.movers[actor])
        let feet = mover.controller.feetPosition
        #expect(feet.y > 100)
        #expect(abs(mover.yaw - atan2(900 - feet.y, -feet.x)) < 0.05)
    }

    @Test func aTurnLeavesAFightersWalkAndStopsAnyOther() {
        for isCombat in [true, false] {
            var (runtime, _) = runtime(to: SIMD3(400, 0, 0), face: nil, isCombat: isCombat)
            runtime.face(NPCFaceStart(
                actor: actor, formID: FormID(1),
                placement: .init(position: .zero, rotation: Fixture.facingPlusX), scale: 1,
                target: SIMD3(0, 100, 0)
            ))
            #expect((runtime.movers[actor] != nil) == isCombat)
            #expect((runtime.facings[actor] == nil) == isCombat)
        }
    }

    @Test(arguments: [
        (SIMD2<Float>(0, 1), Float(0)), (SIMD2(1, 0), 0.25), (SIMD2(0, -1), 0.5),
        (SIMD2(-1, 0), 0.75), (SIMD2(0, 0), 0)
    ])
    func theGraphDirectionIsAShareOfATurnClockwise(way: SIMD2<Float>, direction: Float) {
        #expect(abs(ActorGraphMotion.direction(along: way) - direction) < 0.0001)
    }

    @Test func onlyAFightersWalkShowsItsWholePath() {
        let target = SIMD3<Float>(400, 0, 0)
        let (fighter, _) = runtime(to: target, face: nil)
        #expect(fighter.pathPoints(of: actor) == [.zero, target])
        #expect(fighter.pathPoints(of: .player).isEmpty)
        let (walker, _) = runtime(to: target, face: nil, isCombat: false)
        #expect(walker.pathPoints(of: actor).isEmpty)
    }
}
