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

    /// The four sides are eight edges in one closed ring, which is left out as a whole.
    @Test func aClosedRingIsLeftOut() throws {
        let graph = try Self.square()
        #expect(graph.navmeshes[0x100]?.openEdges().count == 8)
        #expect(graph.openEdgeChains(near: SIMD3(10, 10, 0), reach: 30, inset: 2).isEmpty)
    }

    /// Near the left side only its two edges are kept: one chain, moved to the inside, with
    /// three points at each end and one in the straight middle.
    @Test func theKeptEdgesFormAChainOnTheWalkableSide() throws {
        let graph = try Self.square()
        let chains = graph.openEdgeChains(near: SIMD3(2, 10, 0), reach: 3, inset: 2)
        let chain = try #require(chains.first)
        #expect(chains.count == 1)
        #expect(chain.count == 7)
        #expect(simd_distance(chain[0], SIMD2(0, 22)) < 0.001, "straight back along the edge")
        #expect(simd_distance(chain[3], SIMD2(2, 10)) < 0.001)
        #expect(simd_distance(chain[6], SIMD2(0, -2)) < 0.001)
        #expect(chain.allSatisfy { $0.x >= -0.001 })
        #expect(graph.openEdgeChains(near: SIMD3(2, 10, 9), reach: 3, inset: 2).isEmpty)
        #expect(graph.openEdgeChains(near: SIMD3(-2, 10, 0), reach: 3, inset: 2).isEmpty)
        #expect(graph.openEdgeChains(near: SIMD3(2, 10, 0), reach: 0, inset: 2).isEmpty)
    }

    /// The points of one corner: an edge along +X, then a turn.
    @Test(arguments: [
        (SIMD2<Float>(0, 1), [SIMD2<Float>(-1, 1)]),
        (SIMD2(0, -1), [SIMD2(0, 1), SIMD2(0.7071, 0.7071), SIMD2(1, 0)]),
        (SIMD2(0.9063, -0.4226), [SIMD2(0.2217, 1)]),
        (SIMD2(0.9988, 0.05), [SIMD2(0, 1)]),
        (SIMD2(0.05, 0), [SIMD2(0, 1), SIMD2(0.7071, 0.7071), SIMD2(1, 0)])
    ])
    func eachCornerHasItsOwnPoints(next: SIMD2<Float>, points: [SIMD2<Float>]) {
        let corner = SIMD3<Float>(100, 0, 0)
        let chain = [
            NavigationOpenEdge(first: 0, last: 1, start: .zero, end: corner),
            NavigationOpenEdge(
                first: 1, last: 2, start: corner, end: corner + SIMD3(next.x, next.y, 0)
            )
        ]
        let moved = NavigationEdgeChain.moved(chain, by: 1)
        let middle = Array(moved.dropFirst(3).prefix(points.count))
        #expect(middle.count == points.count)
        for (found, wanted) in zip(middle, points) {
            #expect(simd_distance(found - SIMD2(100, 0), wanted) < 0.01, "\(found)")
        }
    }

    /// Edges join by vertex number, not by place.
    @Test func edgesJoinByVertexNumber() {
        func edge(_ first: UInt16, _ last: UInt16) -> NavigationOpenEdge {
            NavigationOpenEdge(first: first, last: last, start: .zero, end: SIMD3(1, 0, 0))
        }
        #expect(NavigationEdgeChain.chains(of: [edge(2, 3), edge(1, 2), edge(7, 8)])
            .map { $0.map(\.first) } == [[1, 2], [7]])
    }
}
