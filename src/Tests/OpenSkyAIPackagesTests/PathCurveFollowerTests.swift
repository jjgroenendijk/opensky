// The steering of a walker along the curve of its path
// (docs/skyrim/ai/following-a-path.md#steering-along-the-curve).

@testable import OpenSkyAIPackages
import OpenSkyNavigation
import OpenSkyWorldInterface
import simd
import Testing

struct PathCurveFollowerTests {
    private static let line = [SIMD3<Float>(100, 0, 0), SIMD3(200, 0, 0), SIMD3(300, 0, 0)]

    private static func follower(
        _ points: [SIMD3<Float>] = line, radius: Float = 50, slopes: [NavigationPathSlope] = []
    ) -> PathCurveFollower {
        var path = NavigationPath.through(points)
        path.slopes = slopes
        return PathCurveFollower(start: .zero, path: path, radius: radius)
    }

    private static func steer(
        _ follower: inout PathCurveFollower, from feet: SIMD3<Float>
    ) -> SIMD2<Float> {
        follower.follow(feet)
        return follower.steer(from: feet)
    }

    @Test func aWalkerOnTheCurveFollowsItsDirection() {
        var follower = Self.follower()
        #expect(simd_distance(Self.steer(&follower, from: SIMD3(40, 0, 0)), SIMD2(1, 0)) < 0.001)
        #expect(follower.distance < 0.001)
    }

    /// The horse of the docs page: 50 units beside its way, it heads about 31 degrees back.
    @Test func aWalkerOffTheCurveTurnsBackToIt() {
        var follower = Self.follower(radius: 52.7)
        let direction = Self.steer(&follower, from: SIMD3(40, 50, 0))
        #expect(abs(follower.distance - 50) < 0.001)
        #expect(abs(atan2(-direction.y, direction.x) * 180 / .pi - 31) < 1)
    }

    @Test func aWalkerFarOffTheCurveHeadsForTheTarget() {
        var follower = Self.follower(radius: 10)
        let direction = Self.steer(&follower, from: SIMD3(40, 30, 0))
        #expect(simd_distance(direction, simd_normalize(SIMD2(30, -30))) < 0.001)
    }

    @Test func theNearestPointNeverGoesBack() {
        var follower = Self.follower()
        follower.follow(SIMD3(250, 0, 0))
        #expect(follower.stretch == 2)
        let direction = Self.steer(&follower, from: SIMD3(50, 0, 0))
        #expect(follower.stretch == 2)
        #expect(direction.x > 0.99)
        #expect(abs(follower.distance - 200) < 0.01)
    }

    /// 100 units along +x, then back along -x 40 units further north.
    private static let hairpin = [
        SIMD3<Float>(100, 0, 0), SIMD3(100, 40, 0), SIMD3(0, 40, 0)
    ]

    @Test func theNextStretchIsSearchedOnlyFromTenUnitsAway() {
        var follower = Self.follower(Self.hairpin)
        follower.follow(SIMD3(50, 9, 0))
        #expect(follower.stretch == 0)
        #expect(abs(follower.distance - 9) < 0.001)
        follower.follow(SIMD3(50, 30, 0), through: 1)
        #expect(follower.stretch < 2, "it does not search past the next stop")
        follower.follow(SIMD3(50, 30, 0))
        #expect(follower.stretch == 2)
        #expect(abs(follower.distance - 10) < 0.001)
    }

    @Test func theHeightCountsForASwimmerAndFarAbove() {
        var follower = Self.follower()
        follower.follow(.zero)
        follower.follow(SIMD3(50, 0, 170))
        #expect(follower.distance < 0.001)
        follower.follow(SIMD3(50, 0, 170), countsHeight: true)
        #expect(follower.distance > 100)
        var first = Self.follower()
        first.follow(SIMD3(50, 0, 170))
        #expect(first.distance > 100, "the first search counts it")
        var above = Self.follower()
        above.follow(.zero)
        above.follow(SIMD3(50, 0, 190))
        #expect(above.distance > 100)
    }

    @Test func theRestIsMeasuredAlongThePath() {
        var follower = Self.follower(Self.hairpin)
        #expect(abs((follower.remaining(to: 2) ?? 0) - 240) < 0.01)
        follower.follow(SIMD3(50, 0, 0))
        #expect(abs((follower.remaining(to: 0) ?? 0) - 50) < 0.01)
        #expect(abs((follower.remaining(to: 2) ?? 0) - 190) < 0.01)
        #expect(!follower.hasPassed(0))
        follower.follow(SIMD3(50, 40, 0))
        #expect(follower.remaining(to: 0) == nil)
        #expect(abs((follower.remaining(to: 2) ?? 0) - 50) < 0.01)
        #expect(follower.hasPassed(1))
        #expect(simd_distance(follower.point(after: 20), SIMD3(30, 40, 0)) < 0.01)
        #expect(simd_distance(follower.point(after: 500), SIMD3(0, 40, 0)) < 0.01)
    }

    @Test func atTheEndItKeepsTheLastDirection() {
        var follower = Self.follower()
        #expect(simd_distance(Self.steer(&follower, from: SIMD3(300, 0, 0)), SIMD2(1, 0)) < 0.001)
        #expect(follower.hasPassed(2))
    }

    /// The arc of the docs page, from (158.6,81) to (241.4,81).
    private static let arc = follower(
        [SIMD3(158.6, 81, 0), SIMD3(241.4, 81, 0)],
        slopes: [NavigationPathSlope(
            start: SIMD3(0.891, 0.455, 0) * 82.8, end: SIMD3(0.891, -0.455, 0) * 82.8
        )]
    )

    @Test func theCurveBulgesOutBetweenTheEndsOfAnArc() {
        let cubic = Self.arc.stretches[1]
        #expect(simd_distance(cubic.point(at: 0.25), SIMD3(178.5, 88.1, 0)) < 0.2)
        #expect(simd_distance(cubic.point(at: 0.5), SIMD3(200, 90.4, 0)) < 0.1)
        #expect(abs(cubic.bendRadius(at: 0) - 74.7) < 0.5)
        #expect(abs(cubic.bendRadius(at: 0.5) - 101.3) < 0.7)
    }

    // MARK: Bends

    @Test func aRunSlowsBeforeATightBendAndAWalkDoesNot() {
        let bend = NPCBendSpeed(turnRate: 3.14, turnSeconds: 0, deceleration: 370)
        #expect(abs(bend.limit(at: 370, before: [(74.7, 0)]) - 234.6) < 0.1)
        #expect(abs(bend.limit(at: 370, before: [(74.7, 111)]) - 370) < 1)
        #expect(bend.limit(at: 370, before: [(.infinity, 0)]) == .infinity)
        let walk = NPCBendSpeed(turnRate: 1.57, turnSeconds: 0, deceleration: 370)
        #expect(walk.limit(at: 80.1, before: [(74.7, 0)]) > 80.1)
    }

    @Test func aBendThatNeedsLittleBrakingComesLater() {
        let bend = NPCBendSpeed(turnRate: 3.14, turnSeconds: 0.5, deceleration: 370)
        #expect(abs(bend.limit(at: 370, before: [(74.7, 0)]) - (234.6 + 185)) < 0.1)
    }

    @Test func theBendsAheadComeWithTheirDistance() {
        var follower = Self.arc
        follower.follow(SIMD3(158.6, 81, 0))
        let bends = follower.bends(within: 40)
        #expect(bends.count > 3)
        #expect(bends.last.map { $0.distance <= 40 } == true)
    }

    // MARK: The start turn

    @Test func aWalkerAlmostOnItsWayStartsAtOnce() {
        var turn = NPCStartTurn.unchecked
        let holds = turn.holds(yaw: 0, toward: 10 * .pi / 180)
        #expect(!holds)
        #expect(turn == .done)
    }

    @Test func aWalkerFacingAwayTurnsInPlaceUntilWithinFiveDegrees() {
        var turn = NPCStartTurn.unchecked
        let holds = [0, 80, 86, 0].map { degrees in
            turn.holds(yaw: Float(degrees) * .pi / 180, toward: .pi / 2)
        }
        #expect(holds == [true, true, false, false], "the turn happens only at the start")
    }
}
