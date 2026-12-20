// The smoothed curve a static-pathing patrol walks (docs/skyrim/ai/static-pathing-patrols.md).

@testable import OpenSkyNavigation
import simd
import Testing

struct StaticPathCurveTests {
    @Test func aStraightLineStaysStraightAndEndsOnTheLastPoint() {
        let samples = StaticPathCurve.samples(
            through: [.zero, SIMD3(256, 0, 0), SIMD3(512, 0, 0)], spacing: 128
        )
        #expect(samples.count == 4)
        #expect(samples.last == SIMD3(512, 0, 0))
        #expect(samples.allSatisfy { abs($0.y) < 0.001 && abs($0.z) < 0.001 })
        #expect(samples.first.map { abs($0.x - 128) < 0.001 } == true)
    }

    @Test func theCurvePassesThroughEveryMarker() {
        let markers: [SIMD3<Float>] = [.zero, SIMD3(300, 0, 0), SIMD3(300, 300, 0)]
        let samples = StaticPathCurve.samples(through: markers, spacing: 100)
        #expect(samples.contains(markers[1]))
        #expect(samples.last == markers[2])
        #expect(!samples.contains(markers[0]))
    }

    /// At an inner marker the direction is half of next minus previous, so the curve
    /// passes the corner on the diagonal and swings outwards before it.
    @Test func aCornerSwingsOutwardsBeforeIt() {
        let markers: [SIMD3<Float>] = [.zero, SIMD3(300, 0, 0), SIMD3(300, 300, 0)]
        let samples = StaticPathCurve.samples(through: markers, spacing: 100)
        // Two thirds along the first leg the end tangent (150, 150, 0) weighs -4/27.
        #expect(abs(samples[1].y - -150.0 * 4 / 27) < 0.01)
    }

    @Test func oneOrNoPointGivesNoWalk() {
        #expect(StaticPathCurve.samples(through: []).isEmpty)
        #expect(StaticPathCurve.samples(through: [SIMD3(1, 2, 3)]).isEmpty)
    }
}
