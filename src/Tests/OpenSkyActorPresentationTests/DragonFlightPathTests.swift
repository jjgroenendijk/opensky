// The flight path curve: its control points, its length, and where it starts and ends.

import OpenSkyWorldInterface
import simd
import Testing

struct DragonFlightPathTests {
    @Test func aCurveLeavesAlongTheHeadingAndEndsAtItsLastPoint() {
        let path = DragonFlightPath(
            from: .zero, forward: SIMD3(1, 0, 0), lead: 500,
            through: [SIMD3(1000, 1000, 0), SIMD3(1000, 3000, 300)]
        )
        #expect(path.controlPoints.count == 4)
        #expect(simd_distance(path.point(at: path.length), SIMD3(1000, 3000, 300)) < 0.01)
        let first = path.direction(at: 0) ?? .zero
        #expect(first.x > 0.99)
        #expect(path.length > simd_length(SIMD3<Float>(1000, 3000, 300)))
        #expect(!path.isUsedUp && path.remaining == path.length)
        var flown = path
        flown.travelled = path.length + 1
        #expect(flown.isUsedUp && flown.remaining == 0)
        let many = DragonFlightPath(
            from: .zero, forward: SIMD3(1, 0, 0), lead: 1,
            through: (1 ... 20).map { SIMD3(Float($0) * 100, 0, 0) }
        )
        #expect(many.controlPoints.count == 8)
    }
}
