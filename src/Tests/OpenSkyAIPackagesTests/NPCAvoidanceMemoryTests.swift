// When a walker plans its path again round the actors ahead of it.
// Rules: docs/skyrim/ai/navigation.md#blocked-walks.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCAvoidanceMemoryTests {
    private static let other = ReferenceKey.plugin(name: "movement.esm", objectID: 9)

    private static func neighbour(speed: Float) -> NPCNeighbour {
        NPCNeighbour(key: other, position: SIMD2(150, 0), radius: 20, speed: speed)
    }

    /// Feeds one frame per speed, plans when asked, and returns the frames that asked.
    private static func plans(
        speeds: [Float], blocking: Bool = true, obstacles: Bool, frameTime: Float = 0.1
    ) -> [Int] {
        var memory = NPCAvoidanceMemory()
        return speeds.indices.filter { index in
            let actor = neighbour(speed: speeds[index])
            let needsPlan = memory.needsPlan(
                ahead: [actor], blocking: blocking ? [other] : [],
                usesVelocityObstacles: obstacles, frameTime: frameTime
            )
            if needsPlan {
                let isZoned = !obstacles || NPCActorAvoidance.isStanding(actor)
                memory.notePlan(round: isZoned ? [actor] : [])
            }
            return needsPlan
        }
    }

    /// With velocity obstacles a mover is steered round; only its stop and the start of a
    /// standing actor with a zone ask for a plan.
    @Test func velocityObstaclesPlanOnAStopAndOnAStart() {
        #expect(Self.plans(speeds: [80, 80, 0, 0, 80, 80, 0], obstacles: true) == [2, 4, 6])
        #expect(Self.plans(speeds: [0, 0, 0], obstacles: true) == [0])
        #expect(Self.plans(speeds: [0, 80, 0], blocking: false, obstacles: true).isEmpty)
        #expect(Self.plans(
            speeds: Array(repeating: 0, count: 30), obstacles: true
        ) == [0])
    }

    @Test func otherWalkersPlanOnFirstSightAndOnEachChange() {
        #expect(Self.plans(speeds: [80, 80, 0, 0, 80], obstacles: false) == [0, 2, 4])
    }

    /// An actor that stays in the way asks again once more than a second has passed.
    @Test func otherWalkersPlanAgainAfterASecondInTheWay() {
        let still = [Float](repeating: 0, count: 12)
        #expect(Self.plans(speeds: still, obstacles: false, frameTime: 0.25) == [0, 5, 10])
        #expect(Self.plans(
            speeds: still, blocking: false, obstacles: false, frameTime: 0.25
        ) == [0])
    }

    @Test func aForgottenActorIsAFirstSightAgain() {
        var memory = NPCAvoidanceMemory()
        func sees(_ memory: inout NPCAvoidanceMemory) -> Bool {
            memory.needsPlan(
                ahead: [Self.neighbour(speed: 0)], blocking: [], usesVelocityObstacles: false,
                frameTime: 0
            )
        }
        let first = sees(&memory)
        memory.keepOnly([Self.other])
        let second = sees(&memory)
        memory.keepOnly([])
        let third = sees(&memory)
        #expect([first, second, third] == [true, false, true])
    }

    /// Closer to the path than both radii is in the way, except at the path's very end.
    @Test func onlyABodyOnThePathIsInTheWay() {
        let line: [SIMD2<Float>] = [.zero, SIMD2(200, 0), SIMD2(200, 200)]
        func isInTheWay(_ x: Float, _ y: Float) -> Bool {
            NPCActorAvoidance.isInTheWay(
                NPCNeighbour(key: Self.other, position: SIMD2(x, y), radius: 20), along: line,
                walkerRadius: 15
            )
        }
        #expect(isInTheWay(100, 34))
        #expect(!isInTheWay(100, 36))
        #expect(isInTheWay(200, 190))
        #expect(!isInTheWay(200, 200))
    }

    /// A wall holds the walker while an actor stands behind it on the path: the walker plans
    /// again each second, and its stuck time still runs out.
    @Test func aHeldWalkerPlansAgainAndStillGivesUp() {
        let walker = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
        let target = SIMD3<Float>(400, 0, 0)
        let path = NPCMovementRuntimeTests.path(waypoints: [target], target: target)
        var runtime = NPCMovementRuntime()
        let started = runtime.start(NPCMoveStart(
            actor: walker, formID: FormID(1),
            placement: PlacedReference.Placement(
                position: .zero, rotation: NPCMoverRampTests.facingPlusX
            ),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        ))
        #expect(started)
        let log = PlanLog()
        var world = NPCMovementRuntimeTests.world(repath: { query in
            log.zoneCounts.append(query.avoidZones.count)
            return .path(path)
        }, collisionQuery: { _ in [NPCMovementRuntimeTests.wall] })
        world.standingActors = {
            [NPCNeighbour(key: Self.other, position: SIMD2(60, 0), radius: 20)]
        }
        var gaveUp = false
        for _ in 0 ..< 400 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.05, world: world)
            gaveUp = gaveUp || runtime.readouts().first?.state == .gaveUp
        }
        #expect(log.zoneCounts.count >= 3)
        #expect(log.zoneCounts.allSatisfy { $0 == 1 })
        #expect(gaveUp || runtime.activeMoverCount == 0)
    }
}

/// How many avoid zones each path request held.
private final class PlanLog {
    var zoneCounts: [Int] = []
}
