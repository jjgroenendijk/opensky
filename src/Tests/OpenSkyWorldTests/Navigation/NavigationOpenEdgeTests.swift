// The open navmesh edges a walker's velocity-obstacle steering must not cross.
// Rules: docs/skyrim/ai/velocity-obstacles.md.

import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationOpenEdgeTests {
    /// A 20 by 20 square of eight triangles: its eight border edges are open.
    private static func square() throws -> RuntimeNavigationGraph {
        let mesh = try NavigationRuntimeFixture.grid(id: 0x100, columns: 2, rows: 2)
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        return graph
    }

    @Test func onlyTheBorderEdgesAreOpen() throws {
        let graph = try Self.square()
        let all = graph.openEdges(near: SIMD3(10, 10, 0), within: 30)
        #expect(all.count == 8)
        func isOnBorder(_ point: SIMD2<Float>) -> Bool {
            point.x == 0 || point.x == 20 || point.y == 0 || point.y == 20
        }
        #expect(all.allSatisfy { isOnBorder($0.start) && isOnBorder($0.end) })
    }

    @Test func theQueryKeepsToItsReachAndHeight() throws {
        let graph = try Self.square()
        let left = graph.openEdges(near: SIMD3(2, 10, 0), within: 3)
        #expect(left.count == 2)
        #expect(left.allSatisfy { $0.start.x == 0 && $0.end.x == 0 })
        #expect(graph.openEdges(near: SIMD3(10, 10, 500), within: 30).isEmpty)
        #expect(graph.openEdges(near: SIMD3(500, 500, 0), within: 30).isEmpty)
    }
}
