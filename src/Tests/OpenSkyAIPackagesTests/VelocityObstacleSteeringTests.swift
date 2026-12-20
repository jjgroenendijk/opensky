// A walker's velocity-obstacle steering: keep, the turn order, half speed, waiting, the
// held goal, and who gives way. Rules: docs/skyrim/ai/velocity-obstacles.md.

@testable import OpenSkyAIPackages
import simd
import Testing

struct VelocityObstacleSteeringTests {
    private typealias Steering = VelocityObstacleSteering

    /// A walker at the origin heading +y at 100 units a second.
    private static func walker(_ change: (inout VelocityObstacleWalker) -> Void = { _ in })
        -> VelocityObstacleWalker
    {
        var walker = VelocityObstacleWalker(
            position: .zero, radius: 20, heading: SIMD2(0, 1), speed: 100,
            forwardWalkSpeed: 100, stoppingSeconds: nil, goal: nil
        )
        change(&walker)
        return walker
    }

    private static let walkerRank = VelocityObstacleRank.moving(size: 20, order: 1)

    /// An actor walking toward the walker, ranked above it.
    private static func oncoming(at position: SIMD2<Float>) -> VelocityObstacle {
        VelocityObstacle(
            position: position, velocity: SIMD2(0, -100), radius: 20,
            rank: .moving(size: 30, order: 2)
        )
    }

    private static func decide(
        _ walker: VelocityObstacleWalker = walker(), obstacles: [VelocityObstacle],
        edges: [VelocityObstacleEdge] = []
    ) -> Steering.Decision {
        Steering.decide(walker, rank: walkerRank, obstacles: obstacles, edges: { edges })
    }

    @Test func aClearPathKeepsTheWantedVelocity() {
        #expect(Self.decide(obstacles: []) == .keep)
        let behind = Self.oncoming(at: SIMD2(0, -300))
        #expect(Self.decide(obstacles: [behind]) == .keep)
        let far = Self.oncoming(at: SIMD2(0, 1000))
        #expect(Self.decide(obstacles: [far]) == .keep, "no hit within a second")
    }

    @Test func aBlockedPathTurnsFortyFiveDegreesFirst() {
        guard case let .steer(direction, speed) = Self.decide(
            obstacles: [Self.oncoming(at: SIMD2(0, 150))]
        ) else {
            Issue.record("expected a steer")
            return
        }
        #expect(speed == 100)
        #expect(simd_distance(direction, Steering.rotated(SIMD2(0, 1), by: .pi / 4)) < 1e-4)
    }

    @Test func anEdgeRulesOutATurn() {
        let left = VelocityObstacleEdge(start: SIMD2(-60, -200), end: SIMD2(-60, 200))
        guard case let .steer(direction, _) = Self.decide(
            obstacles: [Self.oncoming(at: SIMD2(0, 150))], edges: [left]
        ) else {
            Issue.record("expected a steer")
            return
        }
        #expect(direction.x > 0, "the left turns cross the edge: \(direction)")
    }

    @Test func withNoClearTurnTheWalkerWaits() {
        let crowd = stride(from: -180, through: 180, by: 45).map { degrees in
            let angle = Float(degrees) * .pi / 180
            return VelocityObstacle(
                position: SIMD2(sinf(angle), cosf(angle)) * 60,
                velocity: -SIMD2(sinf(angle), cosf(angle)) * 50, radius: 20,
                rank: .moving(size: 30, order: 2)
            )
        }
        #expect(Self.decide(obstacles: crowd) == .wait)
    }

    @Test func aSlowWalkerTriesHalfSpeedLast() {
        let ahead = VelocityObstacle(
            position: SIMD2(0, 70), velocity: SIMD2(0, 60), radius: 20,
            rank: .moving(size: 30, order: 2)
        )
        let walls = [
            VelocityObstacleEdge(start: SIMD2(-25, -50), end: SIMD2(-25, 300)),
            VelocityObstacleEdge(start: SIMD2(25, -50), end: SIMD2(25, 300))
        ]
        let slow = Self.walker { $0.forwardWalkSpeed = 40 }
        #expect(Self.decide(slow, obstacles: [ahead], edges: walls)
            == .steer(direction: SIMD2(0, 1), speed: 50))
        #expect(Self.decide(obstacles: [ahead], edges: walls) == .wait)
    }

    @Test func aWalkerAvoidsOnlyHigherRanks() {
        var smaller = Self.oncoming(at: SIMD2(0, 150))
        smaller.rank = .moving(size: 10, order: 9)
        #expect(Self.decide(obstacles: [smaller]) == .keep, "the smaller one gives way")
        smaller.rank = .down
        #expect(Self.decide(obstacles: [smaller]) == .keep, "nobody avoids the dead")
        #expect(VelocityObstacleRank.moving(size: 20, order: 1)
            < VelocityObstacleRank.moving(size: 20, order: 2))
        #expect(Steering.rank(radius: 20.7, speed: 100, order: 3) == .moving(size: 20, order: 3))
        #expect(Steering.rank(radius: 20, speed: 4, order: 3) == .still)
    }

    @Test func aStandingActorOnThePathIsPassedStraight() {
        let standing = VelocityObstacle(
            position: SIMD2(0, 100), velocity: .zero, radius: 20, rank: .still
        )
        #expect(Self.decide(obstacles: [standing])
            == .steer(direction: SIMD2(0, 1), speed: 100))
    }

    @Test func anActorOnTheGoalHoldsTheWalker() {
        let goal = SIMD2<Float>(0, 80)
        let walker = Self.walker { $0.goal = (centre: goal, radius: 12) }
        let standing = VelocityObstacle(
            position: SIMD2(0, 75), velocity: .zero, radius: 20, rank: .still
        )
        #expect(Self.decide(walker, obstacles: [standing]) == .wait)
    }

    @Test func touchingCountsOnlyWhileClosing() {
        let walker = Self.walker()
        let touching = VelocityObstacle(
            position: SIMD2(0, 30), velocity: .zero, radius: 20, rank: .still
        )
        #expect(Steering.hits(walker, velocity: SIMD2(0, 100), obstacle: touching))
        #expect(!Steering.hits(walker, velocity: SIMD2(0, -100), obstacle: touching))
    }

    @Test func anEdgeAlreadyTouchedBlocksOnlyTowardIt() {
        let walker = Self.walker()
        let wall = VelocityObstacleEdge(start: SIMD2(-100, 10), end: SIMD2(100, 10))
        #expect(Steering.crosses(walker, velocity: SIMD2(0, 100), edge: wall, seconds: 1))
        #expect(!Steering.crosses(walker, velocity: SIMD2(100, 0), edge: wall, seconds: 1))
        let far = VelocityObstacleEdge(start: SIMD2(-100, 300), end: SIMD2(100, 300))
        #expect(Steering.crosses(walker, velocity: SIMD2(0, 400), edge: far, seconds: 1))
        #expect(!Steering.crosses(walker, velocity: SIMD2(0, 100), edge: far, seconds: 1))
        #expect(Steering.closestPoint(on: (SIMD2(1, 1), SIMD2(1, 1)), to: .zero) == SIMD2(1, 1))
    }
}
