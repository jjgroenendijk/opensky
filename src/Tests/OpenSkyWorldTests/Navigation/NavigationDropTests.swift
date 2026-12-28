// A path start or target above the navmesh lands on the triangle straight below it.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationDropTests {
    @Test
    func aStartHighAboveTheNavmeshPathsFromTheTriangleBelow() throws {
        let mesh = try NavigationRuntimeFixture.grid(
            id: 0x100, columns: 2, rows: 2, spacing: 100
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        let query = NavigationPathQuery(start: SIMD3(40, 40, 3000), target: SIMD3(160, 160, 2))

        let firstWaypoint = try #require(Self.waypoints(graph.findPath(query)).first)
        #expect(simd_distance(firstWaypoint, SIMD3(40, 40, 0)) < 0.001)
        #expect(graph.dropProjection(of: SIMD3(1, 1, -5)) == nil)
        #expect(graph.dropProjection(of: SIMD3(2000, 2000, 10)) == nil)
        let high = NavigationPathQuery(start: SIMD3(40, 40, 2), target: SIMD3(160, 160, 3000))
        let lastWaypoint = try #require(Self.waypoints(graph.findPath(high)).last)
        #expect(simd_distance(lastWaypoint, SIMD3(160, 160, 0)) < 0.001)
        let miss = NavigationPathQuery(start: SIMD3(2000, 2000, 3000), target: SIMD3(160, 160, 2))
        #expect(graph.findPath(miss) == .miss(.startProjection))
        let away = NavigationPathQuery(start: SIMD3(40, 40, 2), target: SIMD3(2000, 2000, 3000))
        #expect(graph.findPath(away) == .miss(.targetProjection))
    }

    /// The flat grid's normal points up, under a point above it or just beside it.
    @Test
    func theGroundNormalUnderAPointIsTheTrianglesUpwardNormal() throws {
        let mesh = try NavigationRuntimeFixture.grid(
            id: 0x100, columns: 2, rows: 2, spacing: 100
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        let normal = try #require(graph.groundNormal(under: SIMD3(1, 1, 10)))
        #expect(simd_distance(normal, SIMD3(0, 0, 1)) < 1e-5)
        #expect(graph.groundNormal(under: SIMD3(1, 1, -40)) != nil)
        #expect(graph.groundNormal(under: SIMD3(5000, 5000, 0)) == nil)
    }

    private static func waypoints(_ result: NavigationPathResult) -> [SIMD3<Float>] {
        guard case let .path(path) = result else { return [] }
        return path.waypoints
    }
}
