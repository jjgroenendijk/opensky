// The factors of the path cost: preferred triangles, edge width, and the link types
// the search crosses. See docs/engine/navigation.md#search.

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationCostTests {
    @Test func aWideEdgeCostsHalfOfANarrowOne() {
        #expect(NavigationCost.widthFactor(edgeLength: 0) == 1)
        #expect(NavigationCost.widthFactor(edgeLength: 256) == 0.75)
        #expect(NavigationCost.widthFactor(edgeLength: 512) == 0.5)
        #expect(NavigationCost.widthFactor(edgeLength: 4096) == 0.5)
    }

    /// The upper navmesh links to the lower one across its edge 1-2 with `type`.
    private func graph(linkType: UInt32) throws -> RuntimeNavigationGraph {
        let upper = try NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 0), SIMD3(0, 10, 0)],
            triangles: [NavmeshFixture.Triangle(
                vertices: SIMD3(0, 1, 2),
                neighbors: SIMD3(-1, 0, -1),
                flags: NavmeshGeometry.TriangleFlags.edge12Link.rawValue
            )],
            edgeLinks: [NavmeshFixture.EdgeLink(type: linkType, navmesh: 0x200, triangle: 0)]
        )
        let lower = try NavigationRuntimeFixture.navmesh(
            id: 0x200,
            vertices: [SIMD3(10, 0, 0), SIMD3(10, 10, 0), SIMD3(0, 10, 0)],
            triangles: [NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2))]
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [upper, lower]
        ))
        return graph
    }

    private func path(in graph: RuntimeNavigationGraph) -> NavigationPath? {
        var graph = graph
        return graph.findPath(NavigationPathQuery(
            start: SIMD3(1, 1, 0), target: SIMD3(9, 9, 0),
            capsuleRadius: 0, projectionRadius: 2
        )).found
    }

    @Test func theSearchCrossesAPortalAndALedgeDownOnly() throws {
        #expect(try path(in: graph(linkType: 0)) != nil)
        #expect(try path(in: graph(linkType: 2))?.ledgeCrossings.count == 1)
        #expect(try path(in: graph(linkType: 1)) == nil)
        #expect(try path(in: graph(linkType: 3)) == nil)
    }

    /// Six triangles in a ring round one vertex. From triangle 0 to triangle 2 the short way
    /// has 3 triangles and the long way 5. The long way is preferred, so the path takes it.
    @Test func aPathTakesPreferredTrianglesEvenWhenTheyAreLonger() throws {
        #expect(try ringCorridor(preferred: []) == 3)
        #expect(try ringCorridor(preferred: [3, 4, 5]) == 5)
    }

    /// The short way is a road. A mammoth's request avoids roads, so it goes the long way.
    @Test func aPathThatAvoidsRoadsGoesRoundThem() throws {
        #expect(try ringCorridor(preferred: [1]) == 3)
        #expect(try ringCorridor(preferred: [1], avoidsPreferred: true) == 5)
        #expect(NavigationCost.preferredFactor(from: false, to: true, avoids: false) == 0.01)
        #expect(NavigationCost.preferredFactor(from: false, to: true, avoids: true) == 30)
        #expect(NavigationCost.preferredFactor(from: true, to: true, avoids: true) == 3)
        #expect(NavigationCost.preferredFactor(from: true, to: false, avoids: true) == 10)
    }

    /// Both ways cross water. An actor that may not swim finds no path.
    @Test func aPathThatMayNotSwimStaysOutOfWater() throws {
        #expect(try ringCorridor(preferred: [], water: [1, 4]) != nil)
        #expect(try ringCorridor(preferred: [], water: [1, 4], entersWater: false) == nil)
        #expect(try ringCorridor(preferred: [], water: [1], entersWater: false) == 5)
    }

    private func ringCorridor(
        preferred: Set<Int>, avoidsPreferred: Bool = false, water: Set<Int> = [],
        entersWater: Bool = true
    ) throws -> Int? {
        let ring: [SIMD3<Float>] = (0 ..< 6).map {
            let angle = Float($0) * .pi / 3
            return SIMD3(100 * cos(angle), 100 * sin(angle), 0)
        }
        let triangles = (0 ..< 6).map { index in
            NavmeshFixture.Triangle(
                vertices: SIMD3(0, UInt16(index + 1), UInt16((index + 1) % 6 + 1)),
                neighbors: SIMD3(Int16((index + 5) % 6), -1, Int16((index + 1) % 6)),
                flags: (preferred.contains(index)
                    ? NavmeshGeometry.TriangleFlags.preferred.rawValue : 0)
                    | (water.contains(index) ? NavmeshGeometry.TriangleFlags.water.rawValue : 0)
            )
        }
        let mesh = try NavigationRuntimeFixture.navmesh(
            id: 0x100, vertices: [SIMD3(0, 0, 0)] + ring, triangles: triangles
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        var query = NavigationPathQuery(
            start: (ring[0] + ring[1]) / 3, target: (ring[2] + ring[3]) / 3,
            capsuleRadius: 0, projectionRadius: 2
        )
        query.avoidsPreferred = avoidsPreferred
        query.entersWater = entersWater
        return graph.findPath(query).found?.stats.corridorTriangleCount
    }
}

extension NavigationPathResult {
    fileprivate var found: NavigationPath? {
        guard case let .path(path) = self else { return nil }
        return path
    }
}
