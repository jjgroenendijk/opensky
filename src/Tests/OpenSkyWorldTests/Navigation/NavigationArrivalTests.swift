// Where an actor stands on the navmesh that comes into the loaded area.
// Rules: docs/skyrim/actors/unloaded-actors.md#arriving-in-the-loaded-area.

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
struct NavigationArrivalTests {
    private static let house = CellSceneLocation.interior(FormID(1))
    private static let middle = SIMD3<Float>(500, 500, 0)

    private static func graph(_ navmesh: Navmesh) -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        graph.setCell(house, scene: NavigationRuntimeFixture.scene(
            location: house, navmeshes: [navmesh]
        ))
        return graph
    }

    /// A square of navmesh from 0 to 1000 in X and Y, at height 0.
    private static func square() throws -> RuntimeNavigationGraph {
        try graph(NavigationRuntimeFixture.grid(id: 0x100, columns: 10, rows: 10, spacing: 100))
    }

    private static func query(
        at point: SIMD3<Float>, spread: NavigationSpread? = nil,
        blockers: [NavigationBlocker] = [], seed: UInt64 = 0
    ) -> NavigationArrivalQuery {
        var query = NavigationArrivalQuery(point: point, radius: 20)
        query.spread = spread
        query.blockers = blockers
        query.seed = seed
        return query
    }

    private static func flat(_ first: SIMD3<Float>, _ second: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(first.x, first.y), SIMD2(second.x, second.y))
    }

    @Test func anActorWithNoWidePlaceTakesTheNearestPoint() throws {
        let graph = try Self.square()
        #expect(graph.arrivalPoint(Self.query(at: SIMD3(-20, 550, 0))) == SIMD3(0, 550, 0))
        #expect(RuntimeNavigationGraph().arrivalPoint(Self.query(at: Self.middle)) == nil)
    }

    @Test func anActorStandsClearOfTheOthers() throws {
        let graph = try Self.square()
        let body = NavigationBlocker(point: Self.middle, radius: 30)
        let point = try #require(
            graph.arrivalPoint(Self.query(at: Self.middle, blockers: [body]))
        )
        #expect(Self.flat(point, Self.middle) >= 50)
        #expect(Self.flat(point, Self.middle) <= 512)

        let wide = NavigationBlocker(point: Self.middle, radius: 3000)
        #expect(graph.arrivalPoint(Self.query(at: Self.middle, blockers: [wide])) == nil)
        let far = NavigationBlocker(point: SIMD3(500, 0, 0), radius: 3000, reach: 256)
        #expect(graph.arrivalPoint(Self.query(at: Self.middle, blockers: [far])) == Self.middle)
    }

    @Test func aWidePlaceGivesARandomPointInItsRing() throws {
        let graph = try Self.square()
        let spread = NavigationSpread(center: Self.middle, radius: 400)
        let points = try (0 ..< 20).map { seed in
            try #require(graph.arrivalPoint(
                Self.query(at: Self.middle, spread: spread, seed: seed)
            ))
        }
        for point in points {
            #expect((200 ... 400).contains(Self.flat(point, Self.middle)))
        }
        #expect(Set(points.map(\.x)).count > 10)
        #expect(graph.arrivalPoint(Self.query(at: Self.middle, spread: spread)) == points[0])

        // No random point lies in a place of no width, so the centre is used.
        let narrow = NavigationSpread(center: Self.middle, radius: 0)
        #expect(graph.arrivalPoint(Self.query(at: .zero, spread: narrow)) == Self.middle)
    }

    /// Two triangles share an edge; the one away from the centre is preferred.
    @Test func aSandboxTriesThePreferredTrianglesFirst() throws {
        let preferred = UInt16(NavmeshGeometry.TriangleFlags.preferred.rawValue)
        let graph = try Self.graph(NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0), SIMD3(100, 100, 0)],
            triangles: [
                NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2), neighbors: SIMD3(-1, 1, -1)),
                NavmeshFixture.Triangle(
                    vertices: SIMD3(1, 3, 2), neighbors: SIMD3(-1, -1, 0), flags: preferred
                )
            ]
        ))
        let spread = NavigationSpread(
            center: SIMD3(10, 10, 0), radius: 100, triesPreferred: true
        )
        for seed in 0 ..< 10 {
            let point = try #require(graph.arrivalPoint(
                Self.query(at: .zero, spread: spread, seed: UInt64(seed))
            ))
            #expect(point.x + point.y >= 99.9)
        }
    }

    /// The middle of the triangle is far enough out, and any point on it may be taken.
    @Test func aNewGameStandsInTheOuterHalfOfThePlace() throws {
        let graph = try Self.square()
        var spread = NavigationSpread(center: Self.middle, radius: 400)
        spread.startsGame = true
        for seed in 0 ..< 10 {
            let point = try #require(graph.arrivalPoint(
                Self.query(at: Self.middle, spread: spread, seed: UInt64(seed))
            ))
            #expect(Self.flat(point, Self.middle) > 200 - 100)
        }
        var wide = NavigationSpread(center: Self.middle, radius: 9000)
        #expect(wide.radius == NavigationSpread.largestRadius)
        wide.startsGame = true
        #expect(graph.arrivalPoint(Self.query(at: Self.middle, spread: wide)) == nil)
        for seed in 0 ..< 10 {
            let point = wide.startPoint(seed: UInt64(seed))
            #expect((2499 ... 5001).contains(simd_distance(point, SIMD2(500, 500))))
        }
    }
}
