// The count of failed paths at one spot and the values of the fallback.
// Rules: docs/skyrim/ai/failed-paths.md.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCPathFallbackTests {
    private static let inn = SceneSpace.interior(FormID(0x200))

    @Test func onlyFailuresAtOneSpotAddUp() {
        func next(_ previous: PathFailureState?, x: Float, in space: SceneSpace) -> Int {
            NPCPathFallbackRule.counting(previous, at: SIMD3(x, 0, 0), in: space).count
        }
        let two = PathFailureState(count: 2, place: .zero, space: Self.inn)
        #expect(next(nil, x: 0, in: Self.inn) == 1)
        #expect(next(two, x: 50, in: Self.inn) == 3)
        #expect(next(two, x: 51, in: Self.inn) == 1)
        #expect(next(two, x: 0, in: .worldspace("tamriel")) == 1)
    }

    @Test func thePointLiesAHundredUnitsBackAlongThePath() {
        let line: [SIMD3<Float>] = [SIMD3(300, 0, 0), SIMD3(60, 0, 0), .zero]
        #expect(NPCPathFallbackRule.point(along: line) == SIMD3(100, 0, 0))
        #expect(NPCPathFallbackRule.point(along: [SIMD3(40, 0, 0), .zero]) == SIMD3(40, 0, 0))
        #expect(NPCPathFallbackRule.point(along: []) == nil)
    }

    @Test func theNearestOthersGetAZoneWithTheirRadiusAsCost() {
        let others = (0 ..< 40).map { index in
            NPCNeighbour(
                key: .plugin(name: "test.esm", objectID: UInt32(index)),
                position: SIMD2(Float(index * 14), 0), radius: 20
            )
        }
        let zones = NPCPathFallbackRule.zones(round: others, near: SIMD3(0, 0, 7))
        #expect(zones.count == 32)
        #expect(zones.last?.start == SIMD3(434, 0, 7))
        #expect(zones.allSatisfy { $0.radius == 20 && $0.cost == 20 })
        #expect(NPCPathFallbackRule.zones(round: others, near: SIMD3(-505, 0, 0)).count == 1)
    }

    /// The camera at the origin looks along +Y with a square view of 90 degrees.
    @Test func aPointOffThePictureOrInItsLowerHalfIsNotSeen() {
        let camera = NPCFallbackCamera(
            eye: .zero, forward: SIMD3(0, 1, 0), up: SIMD3(0, 0, 1),
            frustum: Frustum(viewProjection: Self.projection(near: 1, far: 1000))
        )
        func misses(_ x: Float, _ y: Float, _ z: Float) -> Bool {
            camera.misses(standingOn: SIMD3(x, y, z), radius: 20)
        }
        #expect(!misses(0, 300, 0))
        #expect(misses(400, 300, 0), "outside the right edge")
        #expect(!misses(310, 300, 0), "touches the right edge")
        #expect(misses(0, 1200, 0), "beyond the far depth")
        #expect(misses(0, 300, -60), "wholly in the lower half")
        #expect(!misses(400, -300, 0), "behind the camera")
    }

    @Test func anUnseenActorMovesAtOnceAndASeenOneAfterFiveSeconds() {
        var fallback = PathFallbackMove(point: .zero, radius: 20)
        #expect(fallback.isDue(isSeen: false))
        #expect(!fallback.isDue(isSeen: true))
        fallback.seconds = 5
        #expect(fallback.isDue(isSeen: true))
    }

    /// A path that stops short of its goal has failed, but a fighter's may stop short.
    @Test(arguments: [false, true])
    func theEndOfAShortPathIsAFailure(isCombat: Bool) {
        var path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(60, 0, 0)], target: SIMD3(200, 0, 0)
        )
        path.isIncomplete = true
        var start = NPCMovementRuntimeTests.start(
            actor: .plugin(name: "movement.esm", objectID: 1), path: path
        )
        start.goalRadius = 300
        start.isCombat = isCombat
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)
        for _ in 0 ..< 60 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: NPCMovementRuntimeTests.world())
        }
        let outcome = runtime.takePathOutcomes().first?.outcome
        if isCombat {
            #expect(outcome == .completed)
        } else if case let .failed(failure)? = outcome {
            #expect(failure.cause == .shortPath)
            #expect(failure.start == .zero, "where the path was asked from")
            #expect(failure.goal == SIMD3(200, 0, 0), "the goal, not the end of the path")
            #expect(failure.door == nil)
        } else {
            Issue.record("no failure: \(String(describing: outcome))")
        }
    }

    /// Held close to its goal, the walker has arrived.
    @Test func aWalkerHeldInsideItsGoalRadiusArrives() {
        var start = NPCMovementRuntimeTests.start(
            actor: .plugin(name: "movement.esm", objectID: 1),
            path: NPCMovementRuntimeTests.path(
                waypoints: [SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
            )
        )
        start.goalRadius = 120
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)
        let world = NPCMovementRuntimeTests.world(
            collisionQuery: { _ in [NPCMovementRuntimeTests.wall] }
        )
        for _ in 0 ..< 60 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: world)
        }
        #expect(runtime.takePathOutcomes().map(\.outcome) == [.completed])
    }

    /// The goal radius belongs to the goal, so a walker held before a load door has failed.
    @Test func aWalkerHeldBeforeALoadDoorFailsAtTheDoor() {
        let door = SIMD3<Float>(100, 0, 0)
        let path = NavigationPath(
            waypoints: [door, SIMD3(100, 5, 0), SIMD3(120, 5, 0)],
            doorCrossings: [NavigationDoorCrossing(door: FormID(0x55), waypointIndex: 0)],
            stats: NavigationPathStats(nodesExpanded: 0, corridorTriangleCount: 0),
            corridor: [], cellSequences: [:], target: SIMD3(120, 5, 0)
        )
        var start = NPCMovementRuntimeTests.start(
            actor: .plugin(name: "movement.esm", objectID: 1), path: path
        )
        start.goalRadius = 200
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)
        let world = NPCMovementRuntimeTests.world(
            collisionQuery: { _ in [NPCMovementRuntimeTests.wall] }
        )
        for _ in 0 ..< 60 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: world)
        }
        guard case let .failed(failure)? = runtime.takePathOutcomes().first?.outcome else {
            Issue.record("the walk did not fail")
            return
        }
        #expect(failure.cause == .stuck)
        #expect(failure.door == door)
    }

    /// Each procedure's walk names how near counts as there.
    @Test func aProcedureNamesItsGoalRadius() {
        func radius(_ kind: PackageProcedureKind) -> PackageGoalRadius? {
            var machine = PackageProcedureMachine(
                kind: kind, center: .zero, radius: 90, seed: 1
            )
            machine.lastGoal = SIMD3(10, 0, 0)
            return machine.goalRadius
        }
        #expect(radius(.travel) == .units(90))
        #expect(radius(.wander) == .bodyRadii(2.5))
        #expect(radius(.follow) == .units(0))
        #expect(radius(.sit) == nil)
        var toArea = PackageProcedureMachine(kind: .wander, center: .zero, radius: 90, seed: 1)
        toArea.lastGoal = .zero
        #expect(toArea.goalRadius == .units(90))
        var back = PackageProcedureMachine(kind: .sandbox, center: .zero, radius: 10, seed: 1)
        back.sandbox.returnsToCentre = true
        #expect(back.goalRadius == .units(35))
    }

    /// Clip space of a camera that looks along +Y, with +Z up.
    private static func projection(near: Float, far: Float) -> simd_float4x4 {
        let depth = far / (far - near)
        return simd_float4x4(rows: [
            SIMD4(1, 0, 0, 0), SIMD4(0, 0, 1, 0),
            SIMD4(0, depth, 0, -near * depth), SIMD4(0, 1, 0, 0)
        ])
    }
}
