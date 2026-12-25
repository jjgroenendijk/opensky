// The landing curve: the turn per step, the straight first step, the retries with steps away
// from the approach point, giving up, and the smoothing on a descent
// (docs/skyrim/world/dragon-landing.md#path-to-the-approach-point).

@testable import OpenSkyWorldInterface
import simd
import Testing

struct DragonLandingCurveTests {
    private static let curve = DragonLandingCurve(radius: 400, turnRate: .pi / 2, speed: 2000)
    private static func flat(_ point: SIMD3<Float>) -> SIMD3<Float> {
        point
    }

    private static func start(_ feet: SIMD3<Float>, yaw: Float = 0) -> DragonLandingCurve.Start {
        DragonLandingCurve.Start(feet: feet, yaw: yaw, pitch: 0)
    }

    @Test func oneStepTurnsAtMostTheTurnRateTimesTheStepOverTheSpeed() {
        #expect(abs(Self.curve.turnPerStep(at: 2000) - .pi / 5) < 1e-5)
        #expect(abs(Self.curve.turnPerStep(at: 7400) * 180 / .pi - 9.73) < 0.01)
        #expect(Self.curve.turnPerStep(at: 100) == .pi / 2)
        #expect(DragonLandingCurve(radius: 400, turnRate: 0, speed: 2000).turnRate == .pi / 2)
    }

    @Test func theFirstStepGoesStraightAhead() {
        let path = Self.curve.path(
            from: Self.start(.zero, yaw: .pi / 2), through: [SIMD3(8000, 0, 0)], raise: Self.flat
        )
        #expect(simd_distance(path[0], SIMD3(0, 800, 0)) < 0.01)
    }

    @Test func thePathEndsOnTheApproachPointAndOneStepPastIt() {
        let approach = SIMD3<Float>(8000, 0, 0)
        let path = Self.curve.path(from: Self.start(.zero), through: [approach], raise: Self.flat)
        #expect(path[path.count - 2] == approach)
        #expect(simd_distance(path[path.count - 1], SIMD3(8800, 0, 0)) < 0.01)
        let lastCurvePoint = path[path.count - 3]
        #expect(simd_distance(lastCurvePoint, approach) <= 1600)
        #expect(simd_distance(lastCurvePoint, approach) >= 800)
    }

    /// The approach point lies inside the turning circle: the curve first flies away from it,
    /// then turns back, instead of circling.
    @Test func aPointInsideTheTurningCircleIsReachedByFlyingAwayFirst() {
        let approach = SIMD3<Float>(1200, 0, 0)
        let path = Self.curve.path(
            from: Self.start(.zero, yaw: .pi / 2), through: [approach], raise: Self.flat
        )
        #expect(path.count < 40)
        let curvePoints = path.dropLast(2)
        #expect(curvePoints.contains { $0.x < 0 })
        #expect(simd_distance(curvePoints.last ?? .zero, approach) <= 1600)
    }

    @Test func aDragonThatCannotTurnGivesUpWithOnePointStraightAhead() {
        let stiff = DragonLandingCurve(radius: 400, turnRate: 0.000_01, speed: 2000)
        let path = stiff.path(
            from: Self.start(.zero), through: [SIMD3(-4000, 0, 0)], raise: Self.flat
        )
        #expect(path.count == 3)
        #expect(simd_distance(path[0], SIMD3(800, 0, 0)) < 0.01)
    }

    @Test func eachPointIsRaisedAndTheFacingFollowsIt() {
        let path = Self.curve.path(from: Self.start(.zero), through: [SIMD3(8000, 0, 2000)]) {
            SIMD3($0.x, $0.y, max($0.z, 400))
        }
        #expect(path.allSatisfy { $0.z >= 400 })
        #expect(path[1].z > path[0].z)
    }

    @Test func aDescentSmoothsEveryPointLowerThanTheNextFromTheEndBack() {
        let smoothed: [SIMD3<Float>] = DragonLandingCurve.smoothed([
            SIMD3(0, 0, 1000), SIMD3(1, 0, 200), SIMD3(2, 0, 600), SIMD3(3, 0, 100)
        ])
        #expect(smoothed.map(\.z) == [800, 600])
    }

    @Test func aDragonAtTheApproachPointGetsNoCurve() {
        let path = Self.curve.path(
            from: Self.start(SIMD3(5, 5, 5)), through: [SIMD3(5, 5, 5.05)], raise: Self.flat
        )
        #expect(path.count == 2)
    }
}
