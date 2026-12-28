// The smoothed curve a static-pathing patrol walks (docs/skyrim/ai/static-pathing-patrols.md).

@testable import OpenSkyNavigation
import OpenSkyWorldInterface
import simd
import Testing

struct StaticPathCurveTests {
    @Test func aStraightLineStaysStraightAndEndsOnTheLastPoint() {
        let samples = StaticPathCurve.path(
            through: [.zero, SIMD3(256, 0, 0), SIMD3(512, 0, 0)], spacing: 128
        ).waypoints
        #expect(samples.count == 5)
        #expect(samples.last == SIMD3(512, 0, 0))
        #expect(samples.allSatisfy { abs($0.y) < 0.001 && abs($0.z) < 0.001 })
        #expect(abs(samples[1].x - 128) < 0.001)
    }

    @Test func theCurvePassesThroughEveryMarker() {
        let markers: [SIMD3<Float>] = [.zero, SIMD3(300, 0, 0), SIMD3(300, 300, 0)]
        let samples = StaticPathCurve.path(through: markers, spacing: 100).waypoints
        #expect(samples.contains(markers[1]))
        #expect(samples.last == markers[2])
        #expect(samples.first == markers[0])
    }

    /// At an inner marker the direction is half of next minus previous, so the curve
    /// passes the corner on the diagonal and swings outwards before it.
    @Test func aCornerSwingsOutwardsBeforeIt() {
        let markers: [SIMD3<Float>] = [.zero, SIMD3(300, 0, 0), SIMD3(300, 300, 0)]
        let samples = StaticPathCurve.path(through: markers, spacing: 100).waypoints
        // Two thirds along the first leg the end tangent (150, 150, 0) weighs -4/27.
        #expect(abs(samples[2].y - -150.0 * 4 / 27) < 0.01)
    }

    @Test func oneOrNoPointGivesNoWalk() {
        #expect(StaticPathCurve.path(through: []).waypoints.isEmpty)
        #expect(StaticPathCurve.path(through: [SIMD3(1, 2, 3)]).slopes.isEmpty)
    }

    /// The points between two markers do not change the curve.
    @Test func thePartsOfAStretchLieOnOneCurve() {
        let markers: [SIMD3<Float>] = [.zero, SIMD3(300, 0, 30), SIMD3(300, 300, 0)]
        let whole = PathCubic(
            from: (markers[0], markers[1]), to: (markers[1], markers[2] / 2)
        )
        let path = StaticPathCurve.path(through: markers, spacing: 100)
        let first = PathCubic(
            from: (path.waypoints[0], path.slopes[0].start),
            to: (path.waypoints[1], path.slopes[0].end)
        )
        let steps = Float(path.waypoints.firstIndex(of: markers[1]) ?? 0)
        #expect(simd_distance(first.point(at: 0.5), whole.point(at: 0.5 / steps)) < 0.01)
    }
}
