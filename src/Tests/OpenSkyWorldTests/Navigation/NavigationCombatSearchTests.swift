// The path search of a fighter (docs/skyrim/ai/combat-path-search.md).

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationCombatSearchTests {
    /// The middle of triangles 0 and 2 of the ring.
    private static let start = SIMD3<Float>(50, 28.9, 0)
    private static let goal = SIMD3<Float>(-50, 28.9, 0)
    private static let shortWay = SIMD3<Float>(0, 50, 0)

    private func path(
        water: Set<Int> = [], preferred: Set<Int> = [],
        configure: (inout NavigationPathQuery) -> Void = { _ in }
    ) throws -> NavigationPath? {
        var graph = try NavigationCostTests.ring(preferred: preferred, water: water)
        var query = NavigationPathQuery(
            start: Self.start, target: Self.goal, capsuleRadius: 5
        )
        query.isCombat = true
        query.combat.skipsStraightLine = true
        query.combat.keepsPathPoints = true
        query.goalRadius = -.infinity
        configure(&query)
        guard case let .path(path) = graph.findPath(query) else { return nil }
        return path
    }

    private func triangles(
        water: Set<Int> = [], preferred: Set<Int> = [],
        configure: (inout NavigationPathQuery) -> Void = { _ in }
    ) throws -> Int? {
        try path(water: water, preferred: preferred, configure: configure)?.corridor.count
    }

    /// Roads and water change nothing for a fighter; the ends are exact.
    @Test func onlyTheLengthCounts() throws {
        #expect(try triangles() == 3)
        #expect(try triangles(preferred: [3, 4, 5]) == 3)
        #expect(try triangles(water: [1]) == 3)
        #expect(try triangles(water: [1]) { $0.water = .landOnly } == 5)
        let points = try #require(try path()).waypoints
        #expect(points.first == Self.start)
        #expect(points.last == Self.goal)
        #expect(points.count == 3)
    }

    /// The example of the page: the edge from (50,20) to (50,80), and the centre (80,50).
    @Test func thePathPointIsTheNearestOfTheEdgeMovedInwards() {
        let triangle = RuntimeNavigationTriangle(
            vertices: NavigationTriangleVertices(
                first: SIMD3(50, 20, 0), second: SIMD3(50, 80, 0), third: SIMD3(140, 50, 0)
            ),
            vertexNumbers: .zero, centroid: SIMD3(80, 50, 0), neighbors: SIMD3(-1, -1, -1),
            flags: [], isDegenerate: false
        )
        let point = NavigationCombatSearch.pathPoint(
            into: triangle, across: (SIMD3(50, 20, 0), SIMD3(50, 80, 0)), from: .zero
        )
        #expect(simd_distance(point, SIMD3(50.6, 20.6, 0)) < 0.001)
        #expect(abs(simd_length(point) - 54.6) < 0.05)
    }

    @Test func aClosedZoneRefusesTheShortWay() throws {
        var zone = NavigationAvoidZone(center: Self.shortWay, radius: 40, cost: 1)
        zone.isClosed = true
        #expect(try triangles { $0.avoidZones = [zone] } == 5)
        zone = NavigationAvoidZone(center: Self.start, radius: 60, cost: 1)
        zone.isClosed = true
        #expect(try triangles { $0.avoidZones = [zone] } != nil, "a fighter inside gets out")
    }

    @Test func theLimitAndTheAreaCloseGround() throws {
        #expect(try triangles { $0.combat.searchLimit = 101 } == 3)
        #expect(try triangles { $0.combat.searchLimit = 60 } == nil)
        #expect(try triangles { $0.combat.area = .init(centre: .zero, radius: 90) } == 3)
        #expect(try triangles { $0.combat.area = .init(centre: Self.start, radius: 90) } == nil)
        #expect(
            try triangles { $0.combat.area = .init(centre: Self.goal, radius: 90) } == 3,
            "a fighter outside its area has no such limit"
        )
    }

    /// The old way round is longer, but not by enough to leave it at 0.67 of the price.
    @Test func aWalkThatAsksAgainKeepsItsWay() throws {
        let old = [
            Self.start, SIMD3<Float>(50, -5, 0), SIMD3(5, -40, 0), SIMD3(-40, -5, 0), Self.goal
        ]
        let fresh = try #require(try path())
        #expect(fresh.corridor.count == 3)
        let zone = NavigationAvoidZone(center: Self.shortWay, radius: 40, cost: 0.5)
        let kept = try #require(try path {
            $0.combat.oldPath = old
            $0.avoidZones = [zone]
        })
        #expect(kept.waypoints.first == Self.start)
        let off = try triangles { $0.combat.oldPath = [Self.start, SIMD3(0, 900, 0)] }
        #expect(off == 3, "an old point off the navmesh drops the old path")
    }

    @Test func theOldPathStartsAtItsFirstNearPiece() {
        let path = [SIMD3<Float>(0, 0, 0), SIMD3(100, 0, 0), SIMD3(100, 5, 0), SIMD3(0, 5, 0)]
        #expect(NavigationCombatSearch.rest(of: path, from: SIMD3(40, 4, 0))
            == [SIMD3(40, 0, 0), SIMD3(100, 0, 0), SIMD3(100, 5, 0), SIMD3(0, 5, 0)])
        let far = NavigationCombatSearch.rest(of: path, from: SIMD3(40, 50, 0)) ?? []
        #expect(far.count == 2)
        #expect(simd_distance(far.first ?? .zero, SIMD3(40, 5, 0)) < 0.001)
        #expect(NavigationCombatSearch.rest(of: [.zero], from: .zero) == nil)
    }
}

struct NavigationZonePartTests {
    private static let zone = NavigationAvoidZone(center: .zero, radius: 100, cost: 1)

    private static func mean(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> Float? {
        NavigationZonePart(of: zone, from: from, to: to)?.meanDistance
    }

    /// The two examples of the page.
    @Test func theMeanDistanceIsAnEstimate() {
        #expect(Self.mean([-100, 0, 0], [100, 0, 0]) == 50)
        #expect(Self.mean([-100, 0, 0], [0, 0, 0]) == 50)
        #expect(Self.mean([0, 200, 0], [100, 200, 0]) == nil)
        #expect(Self.mean([200, 0, 0], [300, 0, 0]) == nil)
        #expect(Self.mean([0, 30, 0], [0, 30, 0]) == 30)
    }

    @Test func aStepCostsByItsShareInside() throws {
        let half = try #require(Self.zone.combatFactor(from: [-200, 0, 0], to: [0, 0, 0]))
        #expect(abs(half - (0.5 + 0.5 * .pi)) < 0.001)
        #expect(Self.zone.combatFactor(from: [0, 200, 0], to: [100, 200, 0]) == 1)
        var closed = Self.zone
        closed.isClosed = true
        #expect(closed.combatFactor(from: [-200, 0, 0], to: [200, 0, 0]) == nil)
        #expect(closed.combatFactor(from: [-50, 0, 0], to: [-20, 0, 0]) == nil, "it goes inwards")
        #expect(closed.combatFactor(from: [-50, 0, 0], to: [10, 0, 0]) != nil)
        #expect(closed.combatFactor(from: [50, 0, 0], to: [150, 0, 0]) != nil)
    }

    @Test func aZoneLeavesRoomForItsWalker() {
        var zone = Self.zone
        #expect(zone.fitted(to: 30) == zone)
        zone.leavesRoomForWalker = true
        #expect(zone.fitted(to: 30).radius == 70)
        #expect(zone.fitted(to: 200).radius == 0)
    }
}
