// The land height under a point of one terrain LOD block.

import OpenSkyFormatsCore
@testable import OpenSkyTerrain
import simd
import Testing

struct LODLandBlockTests {
    /// A slope from 0 in the west to 100 in the east, under a small shelf at 300.
    private static let slope = LODLandBlock.Surface(corners: [
        SIMD3(0, 0, 0), SIMD3(10, 0, 100), SIMD3(10, 10, 100), SIMD3(0, 10, 0),
        SIMD3(0, 0, 300), SIMD3(2, 0, 300), SIMD3(0, 2, 300)
    ], indices: [0, 1, 2, 0, 2, 3, 4, 6, 5, 0, 0, 1])

    @Test func theHighestSurfaceUnderThePointCounts() throws {
        let block = LODLandBlock(bounds: nil, surfaces: [Self.slope])
        let middle = try #require(block.height(at: SIMD2(5, 2)))
        #expect(abs(middle - 50) < 1e-3)
        #expect(block.height(at: SIMD2(0.5, 0.5)) == 300)
        #expect(block.height(at: SIMD2(11, 5)) == nil)
    }

    @Test func aPointOutsideTheBoundsHasNoLand() {
        let bounds = ModelBounds(min: SIMD3(0, 0, 0), max: SIMD3(4, 4, 300))
        let block = LODLandBlock(bounds: bounds, surfaces: [Self.slope])
        #expect(block.height(at: SIMD2(8, 2)) == nil)
        #expect(block.height(at: SIMD2(3, 1)) != nil)
    }
}
