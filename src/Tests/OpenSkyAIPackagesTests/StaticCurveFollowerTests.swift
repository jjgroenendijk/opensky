// The steering of a static-pathing walker along its curve
// (docs/engine/static-pathing-patrols.md#following-the-curve).

@testable import OpenSkyAIPackages
import simd
import Testing

struct StaticCurveFollowerTests {
    private static let line = [SIMD2<Float>(0, 0), SIMD2(100, 0), SIMD2(200, 0), SIMD2(300, 0)]

    @Test
    func aWalkerOnTheCurveFollowsItsDirection() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        let steer = follower.steer(from: SIMD2(40, 0))
        #expect(simd_distance(steer.direction, SIMD2(1, 0)) < 0.001)
        #expect(steer.distance < 0.001)
    }

    /// At d = R the weight is 0.5: half toward the point d ahead, half along the curve.
    @Test
    func aWalkerOffTheCurveBlendsTowardIt() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        let steer = follower.steer(from: SIMD2(40, 50))
        let toTarget = simd_normalize(SIMD2<Float>(90, 0) - SIMD2(40, 50))
        let expected = simd_normalize(toTarget * 0.5 + SIMD2(1, 0) * 0.5)
        #expect(abs(steer.distance - 50) < 0.001)
        #expect(simd_distance(steer.direction, expected) < 0.001)
    }

    /// Past 2R the walker heads straight for the target.
    @Test
    func aWalkerFarOffTheCurveHeadsForTheTarget() {
        var follower = StaticCurveFollower(points: Self.line, radius: 10)
        let steer = follower.steer(from: SIMD2(40, 30))
        let expected = simd_normalize(SIMD2<Float>(70, 0) - SIMD2(40, 30))
        #expect(simd_distance(steer.direction, expected) < 0.001)
    }

    @Test
    func theClosestPointNeverGoesBack() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        _ = follower.steer(from: SIMD2(250, 0))
        #expect(follower.segment == 2)
        let steer = follower.steer(from: SIMD2(50, 0))
        #expect(follower.segment == 2)
        #expect(steer.direction.x > 0.99, "it heads back to the curve, not along an old segment")
    }

    @Test
    func pastTheEndItAimsAtTheLastPoint() {
        var follower = StaticCurveFollower(points: Self.line, radius: 50)
        let steer = follower.steer(from: SIMD2(320, 40))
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
