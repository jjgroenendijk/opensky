// The obstacle cut over the navmesh when cells come and go together.
// See docs/skyrim/formats/navmesh.md#the-cut.

@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyNavigation
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct NavigationObstacleBatchTests {
    /// Cell changes inside one batch wait for its end to cut. A piece far outside the
    /// navmesh flags nothing.
    @Test func cellChangesInABatchCutOnceAtTheEnd() throws {
        let piece = NavigationObstaclePiece(
            reference: FormID(0xB02),
            bounds: ModelBounds(min: SIMD3(-10, -5, 0), max: SIMD3(10, 5, 100)),
            transform: NavigationCostTests.placed(at: SIMD3(0, 60, 0))
        )
        let far = NavigationObstaclePiece(
            reference: FormID(0xB03),
            bounds: piece.bounds, transform: NavigationCostTests.placed(at: SIMD3(5000, 60, 0))
        )
        var graph = try NavigationCostTests.ring(preferred: [], water: [])
        graph.setMovingObstacles([piece, far])
        #expect(graph.blockedTriangles(of: FormID(0xB02)).count == 1)
        #expect(graph.blockedTriangles(of: FormID(0xB03)).isEmpty)
        var cutInside: Int?
        graph.cuttingObstaclesOnce { graph in
            graph.retainCells([])
            cutInside = graph.blockedTriangles(of: FormID(0xB02)).count
        }
        #expect(cutInside == 1)
        #expect(graph.blockedTriangles(of: FormID(0xB02)).isEmpty)
    }
}
