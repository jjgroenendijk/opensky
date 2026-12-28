// The factors of the path cost: preferred triangles, edge width, and the link types
// the search crosses. See docs/skyrim/ai/navigation.md#search.

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyPhysics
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
            vertices: [SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0)],
            triangles: [NavmeshFixture.Triangle(
                vertices: SIMD3(0, 1, 2),
                neighbors: SIMD3(-1, 0, -1),
                flags: NavmeshGeometry.TriangleFlags.edge12Link.rawValue
            )],
            edgeLinks: [NavmeshFixture.EdgeLink(type: linkType, navmesh: 0x200, triangle: 0)]
        )
        let lower = try NavigationRuntimeFixture.navmesh(
            id: 0x200,
            vertices: [SIMD3(100, 0, 0), SIMD3(100, 100, 0), SIMD3(0, 100, 0)],
            triangles: [NavmeshFixture.Triangle(
                vertices: SIMD3(0, 1, 2),
                neighbors: SIMD3(-1, -1, 0),
                flags: NavmeshGeometry.TriangleFlags.edge20Link.rawValue
            )],
            edgeLinks: [NavmeshFixture.EdgeLink(
                type: linkType == 2 ? 1 : 2,
                navmesh: 0x100,
                triangle: 0
            )]
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [upper, lower]
        ))
        return graph
    }

    private func path(
        in graph: RuntimeNavigationGraph, target: SIMD3<Float> = SIMD3(80, 80, 0),
        goalRadius: Float = -.infinity
    ) -> NavigationPath? {
        var graph = graph
        var query = NavigationPathQuery(
            start: SIMD3(20, 20, 0), target: target, capsuleRadius: 0
        )
        query.goalRadius = goalRadius
        return graph.findPath(query).path
    }

    /// A ledge up is never crossed, so the search ends on the upper triangle. Its point
    /// nearest the goal is (50, 50), about 42 units across from (80, 80).
    @Test func aMissedGoalNearbyStillGetsAPath() throws {
        let graph = try graph(linkType: 1)
        let stays = try #require(path(in: graph, goalRadius: 0))
        #expect(stays.target == SIMD3(80, 80, 0))
        let moves = try #require(path(in: graph, goalRadius: 60))
        #expect(simd_distance(moves.target, SIMD3(50, 50, 0)) < 0.01)
        #expect(path(in: graph, target: SIMD3(80, 80, 200), goalRadius: 60) == nil)
        #expect(NavigationPartialPath.use(end: .zero, goal: [300, 0, 0], radius: 0) == .unused)
        #expect(NavigationPartialPath.use(end: .zero, goal: [200, 0, 0], radius: 64) == .goalStays)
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

    @Test
    func enteringTheWaterCostsTwentyTimesAndLeavingItFive() {
        #expect(NavigationCost.waterFactor(from: false, to: false) == 1)
        #expect(NavigationCost.waterFactor(from: false, to: true) == 20)
        #expect(NavigationCost.waterFactor(from: true, to: true) == 4)
        #expect(NavigationCost.waterFactor(from: true, to: false) == 5)
    }

    /// Both ways cross water. An actor that may not swim finds no path, but it may walk out
    /// of the water it starts in.
    @Test func aPathThatMayNotSwimStaysOutOfWater() throws {
        #expect(try ringCorridor(preferred: [], water: [1, 4]) != nil)
        #expect(try ringCorridor(preferred: [], water: [1, 4], access: .landOnly) == nil)
        #expect(try ringCorridor(preferred: [], water: [1], access: .landOnly) == 5)
        #expect(try ringCorridor(preferred: [], water: [0], access: .landOnly) == 3)
    }

    /// An actor that cannot walk enters only water, from wherever it starts.
    @Test func aPathThatCannotWalkStaysInWater() throws {
        #expect(try ringCorridor(preferred: [], water: [1, 2], access: .waterOnly) == 3)
        #expect(try ringCorridor(preferred: [], water: [0, 2, 3, 4, 5], access: .waterOnly) == 5)
        #expect(try ringCorridor(preferred: [], water: [2], access: .waterOnly) == nil)
    }

    /// A door stands open over the short way. It costs 1, unless the request refuses it, the
    /// race never opens doors, or it has Minimal Use.
    @Test func anOpenDoorCostsOrRefusesTheStepsUnderIt() throws {
        func door(minimalUse: Bool = false) -> NavigationDoorObstacle {
            NavigationDoorObstacle(
                door: FormID(0xD00),
                bounds: ObjectBounds(minimum: SIMD3(-10, -5, 0), maximum: SIMD3(10, 5, 100)),
                transform: Self.placed(at: SIMD3(0, 60, 0)), isMinimalUse: minimalUse
            )
        }
        #expect(try ringCorridor(preferred: [], doors: [door()]) == 3)
        #expect(try ringCorridor(preferred: [], doors: [door()]) { $0.opensDoors = false } == 5)
        #expect(
            try ringCorridor(preferred: [], doors: [door()]) {
                $0.doors.refused = [FormID(0xD00)]
            } == 5
        )
        #expect(try ringCorridor(preferred: [], doors: [door(minimalUse: true)]) == 5)
        #expect(
            try ringCorridor(preferred: [], doors: [door(minimalUse: true)]) {
                $0.doors.ignoresMinimalUse = true
            } == 3
        )
    }

    /// The door's thin middle covers one triangle of the ring, and closing it clears it.
    @Test func anOpenDoorFlagsOnlyTheTrianglesUnderItsMiddle() throws {
        var graph = try Self.ring(preferred: [], water: [])
        let door = NavigationDoorObstacle(
            door: FormID(0xD00),
            bounds: ObjectBounds(minimum: SIMD3(-10, -5, 0), maximum: SIMD3(10, 5, 100)),
            transform: Self.placed(at: SIMD3(0, 60, 0)), isMinimalUse: false
        )
        graph.setDoorObstacles([door])
        #expect(graph.obstacleTriangles(of: FormID(0xD00)) == [
            NavigationTriangleID(navmesh: FormID(0x100), triangle: 1)
        ])
        let high = NavigationDoorObstacle(
            door: FormID(0xD01),
            bounds: ObjectBounds(minimum: SIMD3(-10, -5, 0), maximum: SIMD3(10, 5, 100)),
            transform: Self.placed(at: SIMD3(0, 60, 200)), isMinimalUse: false
        )
        graph.setDoorObstacles([high])
        #expect(graph.obstacleTriangles(of: FormID(0xD00)).isEmpty)
        #expect(graph.obstacleTriangles(of: FormID(0xD01)).isEmpty)
        graph.setDoorObstacles([])
        #expect(graph.pathDoors.isEmpty)
    }

    /// An obstacle reference's body flags the triangles under its middle. A step onto them
    /// runs the door check on the reference and costs 1; a refused reference, or a race
    /// that opens no doors, goes round.
    @Test func anObstacleBodyFlagsTheTrianglesUnderIt() throws {
        let piece = NavigationObstaclePiece(
            reference: FormID(0xB00),
            bounds: ModelBounds(min: SIMD3(-10, -5, 0), max: SIMD3(10, 5, 100)),
            transform: Self.placed(at: SIMD3(0, 60, 0))
        )
        var graph = try Self.ring(preferred: [], water: [])
        graph.setMovingObstacles([piece])
        #expect(graph.blockedTriangles(of: FormID(0xB00)) == [
            NavigationTriangleID(navmesh: FormID(0x100), triangle: 1)
        ])
        #expect(try ringCorridor(preferred: [], obstacles: [piece]) == ringCorridor(preferred: []))
        #expect(graph.pathDoors == [FormID(0xB00)])
        #expect(try ringCorridor(preferred: [], obstacles: [piece]) {
            $0.doors.refused = [FormID(0xB00)]
        } == 5)
        #expect(try ringCorridor(preferred: [], obstacles: [piece]) { $0.opensDoors = false } == 5)
        #expect(graph.obstacleCuts(near: SIMD3(0, 60, 0), radius: 128) == [
            NavigationObstacleCut(reference: FormID(0xB00), triangles: 1, isMoving: true)
        ])
        #expect(graph.obstacleCuts(near: SIMD3(0, 600, 0), radius: 128).isEmpty)
        graph.setMovingObstacles([])
        #expect(graph.blockedTriangles(of: FormID(0xB00)).isEmpty)
    }

    /// A sleeping loose body keeps its cut where it went to sleep, as a fixed piece.
    @Test func aSleepingBodyCutsWhereItSettled() throws {
        let piece = NavigationObstaclePiece(
            reference: FormID(0xB01),
            bounds: ModelBounds(min: SIMD3(-10, -5, 0), max: SIMD3(10, 5, 100)),
            transform: Self.placed(at: SIMD3(0, 60, 0))
        )
        var graph = try Self.ring(preferred: [], water: [])
        graph.setMovingObstacles([], settled: [piece])
        #expect(graph.blockedTriangles(of: FormID(0xB01)).count == 1)
        #expect(graph.obstacleCuts(near: SIMD3(0, 60, 0), radius: 128) == [
            NavigationObstacleCut(reference: FormID(0xB01), triangles: 1, isMoving: false)
        ])
    }

    /// A zone on the short way makes it cost more than the long way round.
    @Test func aPathGoesRoundAnAvoidZone() throws {
        let centre = SIMD3<Float>(50 * cos(.pi / 2), 50 * sin(.pi / 2), 0)
        let zone = NavigationAvoidZone(center: centre, radius: 60, cost: 24)
        #expect(try ringCorridor(preferred: [], zones: [zone]) == 5)
        #expect(try ringCorridor(preferred: [], zones: [
            NavigationAvoidZone(center: centre, radius: 0, cost: 24)
        ]) == 3)
    }

    /// An actor of radius 30 gives a zone of radius 41 and cost 24: a step to a point 20
    /// units from its centre costs 19.3 times as much.
    @Test func anAvoidZoneCostsLessTowardItsEdge() {
        let zone = NavigationAvoidZone(center: .zero, radius: 41, cost: 24)
        #expect(abs(NavigationCost.avoidFactor(at: [20, 0, 0], zones: [zone]) - 19.29) < 0.01)
        #expect(NavigationCost.avoidFactor(at: [41, 0, 0], zones: [zone]) == 1)
        let capsule = NavigationAvoidZone(from: .zero, to: [100, 0, 0], radius: 10, cost: 2)
        #expect(capsule.extra(at: [50, 5, 0]) == 1.5)
        #expect(capsule.extra(at: [-5, 0, 0]) == 1.5)
    }

    private func ringCorridor(
        preferred: Set<Int>, avoidsPreferred: Bool = false, water: Set<Int> = [],
        access: NavigationWaterAccess = .walksAndSwims, zones: [NavigationAvoidZone] = [],
        doors: [NavigationDoorObstacle] = [], obstacles: [NavigationObstaclePiece] = [],
        configure: (inout NavigationPathQuery) -> Void = { _ in }
    ) throws -> Int? {
        var graph = try Self.ring(preferred: preferred, water: water)
        graph.setDoorObstacles(doors)
        graph.setMovingObstacles(obstacles)
        var query = NavigationPathQuery(
            start: (Self.ringPoints[0] + Self.ringPoints[1]) / 3,
            target: (Self.ringPoints[2] + Self.ringPoints[3]) / 3,
            capsuleRadius: 10
        )
        // A goal with a facing skips the straight line, so the search picks the way.
        query.asksFacing = true
        query.avoidsPreferred = avoidsPreferred
        query.water = access
        query.avoidZones = zones
        // No partial path: a missed goal reads as no corridor.
        query.goalRadius = -.infinity
        configure(&query)
        return graph.findPath(query).path?.stats.corridorTriangleCount
    }

    static func placed(at point: SIMD3<Float>) -> simd_float4x4 {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(point, 1)
        return transform
    }

    private static let ringPoints: [SIMD3<Float>] = (0 ..< 6).map {
        let angle = Float($0) * .pi / 3
        return SIMD3(100 * cos(angle), 100 * sin(angle), 0)
    }

    /// Six triangles round the origin: the short way from triangle 0 to 2 crosses 1, the
    /// long way crosses 5, 4, and 3.
    static func ring(
        preferred: Set<Int>,
        water: Set<Int>
    ) throws -> RuntimeNavigationGraph {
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
            id: 0x100, vertices: [SIMD3(0, 0, 0)] + ringPoints, triangles: triangles
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        return graph
    }
}

extension NavigationPathResult {
    fileprivate var path: NavigationPath? {
        guard case let .path(path) = self else { return nil }
        return path
    }
}
