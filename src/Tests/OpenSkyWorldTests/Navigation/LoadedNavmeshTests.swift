// Which navmesh of a loaded cell the end of a route stands on.
// Rules: docs/skyrim/formats/navmesh.md#the-navmesh-of-a-routes-end.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct LoadedNavmeshTests {
    /// Two flat squares, 20 wide: 0x100 at height 0 and 0x200 at `height`, `x` to the side.
    private static func graph(x: Float, height: Float) throws -> RuntimeNavigationGraph {
        let cell = CellSceneLocation.interior(FormID(1))
        var graph = RuntimeNavigationGraph()
        try graph.setCell(cell, scene: NavigationRuntimeFixture.scene(
            location: cell, navmeshes: [
                NavigationRuntimeFixture.grid(id: 0x100, columns: 2, rows: 2),
                NavigationRuntimeFixture.grid(
                    id: 0x200, columns: 2, rows: 2, origin: SIMD3(x, 0, height)
                )
            ]
        ))
        return graph
    }

    private static let both = [FormID(0x100), FormID(0x200)]

    @Test func theTriangleThatHoldsThePointNearestInHeightWins() throws {
        let graph = try Self.graph(x: 0, height: 100)
        #expect(graph.loadedNavmesh(among: Self.both, at: SIMD3(5, 5, 45)) == FormID(0x100))
        #expect(graph.loadedNavmesh(among: Self.both, at: SIMD3(5, 5, 55)) == FormID(0x200))
        #expect(graph.loadedNavmesh(among: [FormID(0x300)], at: .zero) == nil)
    }

    /// Off both meshes, height counts more than width: 0x200 is nearer to the side, but the
    /// point lies 50 below it.
    @Test func thenTheNearestCentreWithHeightCountingMore() throws {
        let graph = try Self.graph(x: 60, height: 50)
        #expect(graph.loadedNavmesh(among: Self.both, at: SIMD3(50, 10, 0)) == FormID(0x100))
        #expect(graph.loadedNavmesh(among: Self.both, at: SIMD3(50, 10, 50)) == FormID(0x200))
    }
}
