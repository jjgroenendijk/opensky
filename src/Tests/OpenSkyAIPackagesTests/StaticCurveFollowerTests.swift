// The steering of a static-pathing walker along its curve
// (docs/skyrim/ai/static-pathing-patrols.md#following-the-curve).

@testable import OpenSkyAIPackages
import simd
import Testing

struct StaticCurveFollowerTests {
    private static let line = [
        SIMD3<Float>(0, 0, 0),
        SIMD3(100, 0, 0),
        SIMD3(200, 0, 0),
        SIMD3(300, 0, 0)
    ]

    @Test
    func aWalkerOnTheCurveFollowsItsDirection() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        let steer = follower.steer(from: SIMD3(40, 0, 0))
        #expect(simd_distance(steer.direction, SIMD2(1, 0)) < 0.001)
        #expect(steer.distance < 0.001)
    }

    /// At d = R the weight is 0.5: half toward the point d ahead, half along the curve.
    @Test
    func aWalkerOffTheCurveBlendsTowardIt() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        let steer = follower.steer(from: SIMD3(40, 50, 0))
        let toTarget = simd_normalize(SIMD2<Float>(90, 0) - SIMD2(40, 50))
        let expected = simd_normalize(toTarget * 0.5 + SIMD2(1, 0) * 0.5)
        #expect(abs(steer.distance - 50) < 0.001)
        #expect(simd_distance(steer.direction, expected) < 0.001)
    }

    /// Past 2R the walker heads straight for the target.
    @Test
    func aWalkerFarOffTheCurveHeadsForTheTarget() {
        var follower = StaticCurveFollower(points: Self.line, radius: 10)
        let steer = follower.steer(from: SIMD3(40, 30, 0))
        let expected = simd_normalize(SIMD2<Float>(70, 0) - SIMD2(40, 30))
        #expect(simd_distance(steer.direction, expected) < 0.001)
    }

    @Test
    func theClosestPointNeverGoesBack() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        _ = follower.steer(from: SIMD3(250, 0, 0))
        #expect(follower.segment == 2)
        let steer = follower.steer(from: SIMD3(50, 0, 0))
        #expect(follower.segment == 2)
        #expect(steer.direction.x > 0.99, "it heads back to the curve, not along an old segment")
    }

    /// A curve that runs out and turns back close beside itself, as after a walk back to a
    /// start marker behind the walker.
    private static let hairpin = [SIMD3<Float>(0, 0, 0), SIMD3(200, 0, 0), SIMD3(0, 15, 0)]

    @Test
    func aWalkerWithinTenUnitsKeepsItsSegment() {
        var follower = StaticCurveFollower(points: Self.hairpin, radius: 50)
        _ = follower.steer(from: SIMD3(50, 8, 0))
        #expect(follower.segment == 0, "the way back is nearer, but 8 units is under 10")
    }

    @Test
    func aWalkerTenUnitsOffTakesANearerLaterSegment() {
        var follower = StaticCurveFollower(points: Self.hairpin, radius: 50)
        _ = follower.steer(from: SIMD3(50, 11, 0))
        #expect(follower.segment == 1)
        _ = follower.steer(from: SIMD3(50, 0, 0))
        #expect(follower.segment == 1, "it never goes back")
    }

    @Test
    func theClosestPointNeverGoesBackInsideItsSegment() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        _ = follower.steer(from: SIMD3(80, 0, 0))
        let steer = follower.steer(from: SIMD3(20, 0, 0))
        #expect(abs(steer.distance - 60) < 0.001)
    }

    /// 5 units to the side and 9 up is over 10 units, so the later segment above it counts.
    /// The distance that steers stays flat.
    @Test
    func heightCountsInTheDistanceToTheCurve() {
        let points = [SIMD3<Float>(0, 0, 0), SIMD3(200, 0, 0), SIMD3(200, 5, 9), SIMD3(0, 5, 9)]
        var follower = StaticCurveFollower(points: points, radius: 50)
        let level = follower.steer(from: SIMD3(50, 5, 0))
        #expect(follower.segment == 0)
        #expect(abs(level.distance - 5) < 0.001)
        let above = follower.steer(from: SIMD3(50, 5, 9))
        #expect(follower.segment == 2)
        #expect(above.distance < 0.001)
    }

    @Test
    func theRestOfTheCurveIsItsLengthToTheEnd() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        #expect(follower.remaining == 300)
        _ = follower.steer(from: SIMD3(140, 0, 0))
        #expect(abs(follower.remaining - 160) < 0.001)
        #expect(StaticCurveFollower(points: [.zero], radius: 50).remaining == 0)
    }

    @Test
    func pastTheEndItAimsAtTheLastPoint() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        let steer = follower.steer(from: SIMD3(320, 40, 0))
        let expected = simd_normalize(SIMD2<Float>(300, 0) - SIMD2(320, 40))
        #expect(simd_distance(steer.direction, expected) < 0.001)
    }

    @Test
    func aWalkerAlmostOnItsWayStartsAtOnce() {
        var turn = NPCStartTurn.unchecked
        let holds = turn.holds(yaw: 0, toward: 10 * .pi / 180)
        #expect(!holds)
        #expect(turn == .done)
    }

    @Test
    func aWalkerFacingAwayTurnsInPlaceUntilWithinFiveDegrees() {
        var turn = NPCStartTurn.unchecked
        let holds = [0, 80, 86, 0].map { degrees in
            turn.holds(yaw: Float(degrees) * .pi / 180, toward: .pi / 2)
        }
        #expect(holds == [true, true, false, false], "the turn happens only at the start")
    }
}
