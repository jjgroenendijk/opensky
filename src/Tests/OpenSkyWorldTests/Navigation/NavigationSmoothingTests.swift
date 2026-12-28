// The tangents of a path's curve (docs/skyrim/ai/following-a-path.md#the-curve).

import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationSmoothingTests {
    /// Squares of 100 units from (0, 0).
    private static func graph(columns: Int, rows: Int) throws -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        let house = CellSceneLocation.interior(FormID(1))
        try graph.setCell(house, scene: NavigationRuntimeFixture.scene(
            location: house, navmeshes: [NavigationRuntimeFixture.grid(
                id: 0x100, columns: columns, rows: rows, spacing: 100
            )]
        ))
        return graph
    }

    private static func query(
        to goal: SIMD3<Float>, from start: SIMD3<Float> = SIMD3(100, 200, 0)
    ) -> NavigationPathQuery {
        NavigationPathQuery(start: start, target: goal, capsuleRadius: 22)
    }

    private static func flat(_ slope: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2(slope.x, slope.y)
    }

    /// The path of the docs page, 100 units further east and 200 further north.
    private static let points = [
        SIMD3<Float>(100, 200, 0), SIMD3(258.6, 281, 0), SIMD3(341.4, 281, 0), SIMD3(500, 200, 0)
    ]

    @Test func theTangentsAreAsLongAsTheShortestStretch() throws {
        let slopes = try NavigationPathSmoothing.slopes(
            of: Self.points,
            known: [nil, SIMD2(0.891, 0.455), SIMD2(0.891, -0.455), nil],
            query: Self.query(to: SIMD3(500, 200, 0)), graph: Self.graph(columns: 6, rows: 5)
        )
        #expect(slopes.count == 3)
        #expect(simd_distance(Self.flat(slopes[1].start), SIMD2(0.891, 0.455) * 82.8) < 0.1)
        #expect(simd_distance(Self.flat(slopes[0].start), SIMD2(0.891, 0.455) * 82.8) < 0.1)
        #expect(simd_distance(Self.flat(slopes[2].end), SIMD2(0.891, -0.455) * 82.8) < 0.1)
        #expect(slopes[0].end == slopes[1].start)
    }

    /// The path turns by 90 degrees beside the edge of the navmesh, so its curve may not
    /// swing out.
    @Test func aTangentIsShorterAtTheEdgeOfTheNavmesh() throws {
        let points = [SIMD3<Float>(50, 50, 0), SIMD3(195, 50, 0), SIMD3(195, 190, 0)]
        func length(columns: Int) throws -> Float {
            let slopes = try NavigationPathSmoothing.slopes(
                of: points, query: Self.query(to: points[2], from: points[0]),
                graph: Self.graph(columns: columns, rows: 3)
            )
            return try simd_length(#require(slopes.last).start)
        }
        let atEdge = try length(columns: 2)
        #expect(try length(columns: 4) > 100)
        #expect(atEdge < 25)
    }

    @Test func aPointBesideTheNavmeshMakesTheLegStraight() throws {
        let slopes = try NavigationPathSmoothing.slopes(
            of: [SIMD3(100, 200, 0), SIMD3(5000, 200, 0)],
            query: Self.query(to: SIMD3(5000, 200, 0)), graph: Self.graph(columns: 6, rows: 5)
        )
        #expect(slopes.isEmpty)
    }

    /// A walker that already moves north-east starts its new eastward path along its heading.
    @Test func aNewPathDuringAWalkStartsAlongTheHeading() throws {
        var graph = try Self.graph(columns: 6, rows: 6)
        var query = Self.query(to: SIMD3(500, 200, 0))
        query.startHeading = simd_normalize(SIMD2(1, 1))
        func start() throws -> SIMD2<Float> {
            guard case let .path(path) = graph.findPath(query) else { return .zero }
            return try Self.flat(#require(path.slopes.first).start)
        }
        #expect(try start().y > 50)
        query.turningRadius = 400
        #expect(try abs(start().y) < 0.1, "the goal lies inside the turning circle")
        query.turningRadius = 0
        query.startHeading = SIMD2(-1, 0)
        #expect(try start().x >= 0, "the heading points away")
        query.startHeading = nil
        query.goalFacing = simd_normalize(SIMD2(1, 1))
        guard case let .path(path) = graph.findPath(query) else { return }
        #expect(try #require(path.slopes.last).end.y > 50)
    }
}
