// Searches without one fixed goal, the straight walk of a wide body, and the map of a searched
// area, over a ring of six triangles (docs/skyrim/combat/movement.md, search.md).

@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationSpotsTests {
    /// The middle of each triangle of the ring, 57.7 units from the origin and 60 degrees apart.
    private static let middles: [SIMD3<Float>] = (0 ..< 6).map {
        let angle = (Float($0) * 60 + 30) * .pi / 180
        return SIMD3(cos(angle), sin(angle), 0) * 57.735
    }

    private static let offMesh = SIMD3<Float>(0, 5000, 0)

    private static func query(to target: SIMD3<Float> = middles[2]) -> NavigationPathQuery {
        var query = NavigationPathQuery(start: middles[0], target: target, capsuleRadius: 5)
        query.isCombat = true
        query.combat.keepsPathPoints = true
        query.goalRadius = -.infinity
        return query
    }

    private static func triangle(_ index: Int) -> NavigationTriangleID {
        NavigationTriangleID(navmesh: FormID(0x100), triangle: index)
    }

    private func ring(water: Set<Int> = []) throws -> RuntimeNavigationGraph {
        try NavigationCostTests.ring(preferred: [], water: water)
    }

    // MARK: - Spots

    @Test func theNearestGoalByPathIsReachedFirst() throws {
        let graph = try ring()
        let goals = [Self.middles[3], Self.offMesh, Self.middles[1]]
        #expect(graph.firstReached(Self.query(), among: goals) == 2)
        #expect(graph.firstReached(Self.query(), among: [Self.offMesh]) == nil)
        let far = Self.middles[1] + SIMD3(-10, 5, 0)
        #expect(graph.firstReached(Self.query(), among: [far, Self.middles[1]]) == 1)
    }

    @Test func theFirstSpotThatFitsHasTheShortestWay() throws {
        let graph = try ring()
        let left = try #require(graph.firstSpot(Self.query()) { $0.x < -40 })
        #expect(simd_distance(left, Self.middles[2]) < 0.1)
        #expect(graph.firstSpot(Self.query()) { _ in false } == nil)
    }

    /// No spot fits, so the search ends at the triangle nearest the place it looks for.
    @Test func withoutASpotTheNearestTriangleMayServe() throws {
        let graph = try ring()
        var search = NavigationSpotSearch(zones: [], rules: NavigationCombatRules())
        search.estimate = .toward(Self.middles[3])
        #expect(graph.firstSpot(Self.query(), search: search) { _ in false } == nil)
        search.takesNearest = true
        let spot = try #require(graph.firstSpot(Self.query(), search: search) { _ in false })
        #expect(simd_distance(spot, Self.middles[3]) < 0.1)
    }

    // MARK: - The straight walk

    /// The upper side of the body leaves the ring first, at x -80.4, so the body stops its
    /// radius of 5 before that.
    @Test func aWideBodyStopsBeforeTheEdge() throws {
        let graph = try ring()
        let start = Self.middles[0]
        #expect(graph.straightWay(from: start, to: Self.middles[2], radius: 5) == .free)
        #expect(graph.straightWay(from: start, to: start, radius: 5) == .free)
        #expect(graph.straightWay(from: Self.offMesh, to: start, radius: 5) == .free)
        let way = graph.straightWay(from: start, to: start - SIMD3(400, 0, 0), radius: 5)
        guard case let .stopped(place) = way else {
            Issue.record("the body leaves the navmesh")
            return
        }
        #expect(abs(place.x + 75.4) < 1)
        #expect(abs(place.y - start.y) < 0.01)
    }

    @Test func aWalkThatStartsInWaterIsRefused() throws {
        let graph = try ring(water: [0])
        #expect(graph.straightWay(from: Self.middles[0], to: Self.middles[2], radius: 5)
            == .refused)
    }

    /// The body stops its radius before water on its way, and stays where it is in water.
    @Test func theStraightPlaceEndsAtTheWater() throws {
        let (start, goal) = (Self.middles[0], Self.middles[2])
        let free = try #require(ring().straightPlace(from: start, to: goal, radius: 5))
        #expect(simd_distance(free, goal) < 0.1)
        let held = try #require(
            ring(water: [1]).straightPlace(from: start, to: goal, radius: 5)
        )
        #expect(held.x > 15 && held.x < 35)
        #expect(try ring(water: [1]).straightWay(from: start, to: goal, radius: 5) == .free)
        #expect(try ring(water: [0]).straightPlace(from: start, to: goal, radius: 5) == start)
        #expect(try ring().straightPlace(from: start, to: start, radius: 5) == start)
        #expect(try ring().straightPlace(from: Self.offMesh, to: goal, radius: 5) == nil)
    }

    // MARK: - A path through points

    @Test func aPathGoesThroughEachOfItsPoints() throws {
        var graph = try ring()
        let via = Self.middles[4]
        let result = graph.findPath(Self.query(), through: [via])
        guard case let .path(path) = result else {
            Issue.record("no path: \(result)")
            return
        }
        let points = path.waypoints
        #expect(points.first == Self.middles[0])
        #expect(points.last == Self.middles[2])
        #expect(points.contains { simd_distance($0, via) < 0.1 })
        guard case .miss = graph.findPath(Self.query(), through: [Self.offMesh]) else {
            Issue.record("a point off the mesh has no path")
            return
        }
    }

    // MARK: - The searched area

    @Test func anAreaHoldsTheTrianglesWithTheirMiddleInIt() throws {
        let graph = try ring()
        let all = graph.searchTiles(in: NavigationSearchArea(centre: .zero, radius: 200))
        #expect(all.map(\.id) == (0 ..< 6).map(Self.triangle))
        #expect(all.allSatisfy { $0.openEdges == 2 })
        let one = graph.searchTiles(in: NavigationSearchArea(centre: Self.middles[1], radius: 40))
        #expect(one.map(\.id) == [Self.triangle(1)])
        // A height difference of 100 counts as 300.
        let above = NavigationSearchArea(centre: SIMD3(0, 0, 100), radius: 200)
        #expect(graph.searchTiles(in: above).isEmpty)
    }

    /// The member stands on triangle 0 and looks along the ring's short way.
    @Test func aMemberSeesWhatLiesInFrontOfItAndInReach() throws {
        let graph = try ring()
        let tiles = graph.searchTiles(in: NavigationSearchArea(centre: .zero, radius: 200))
        func seen(_ degrees: Float, within reach: Float) -> Set<NavigationTriangleID> {
            graph.seenTiles(
                of: tiles,
                by: NavigationSearchEye(feet: Self.middles[0], facing: degrees * .pi / 180),
                within: reach
            )
        }
        #expect(seen(150, within: 70) == [Self.triangle(0), Self.triangle(1)])
        #expect(seen(150, within: 110) == Set((0 ..< 3).map(Self.triangle)))
        #expect(seen(-30, within: 70) == [Self.triangle(0), Self.triangle(5)])
        let away = NavigationSearchEye(feet: Self.offMesh, facing: 0)
        #expect(graph.seenTiles(of: tiles, by: away, within: 10000).isEmpty)
    }
}
