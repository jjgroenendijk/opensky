// The worked examples of docs/skyrim/ai/path-fitting.md on a flat synthetic navmesh.

import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationFitTests {
    private static let cell = CellSceneLocation.interior(FormID(1))
    private static let radius: Float = 22

    /// Squares of 100 units from (-200, -400) to (800, 400).
    private static func openGraph() throws -> RuntimeNavigationGraph {
        try graph(columns: 10, rows: 8, origin: SIMD3(-200, -400, 0))
    }

    private static func graph(
        columns: Int, rows: Int, origin: SIMD3<Float>, sequence: UInt64 = 0
    ) throws -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        try install(NavigationRuntimeFixture.grid(
            id: 0x100, columns: columns, rows: rows, spacing: 100, origin: origin
        ), sequence: sequence, in: &graph)
        return graph
    }

    private static func install(
        _ mesh: Navmesh, sequence: UInt64, in graph: inout RuntimeNavigationGraph
    ) {
        graph.setCell(cell, contents: NavigationCellContents(
            stateSequence: sequence, navmeshes: [mesh], interactionDoors: [], placedDoors: []
        ))
    }

    private static func query(
        from start: SIMD3<Float> = .zero, to goal: SIMD3<Float> = SIMD3(400, 0, 0),
        zones: [NavigationAvoidZone] = []
    ) -> NavigationPathQuery {
        var query = NavigationPathQuery(start: start, target: goal, capsuleRadius: radius)
        query.avoidZones = zones
        query.asksFacing = true
        return query
    }

    private static func zone(_ x: Float, _ y: Float = 0, isHard: Bool = true)
        -> NavigationAvoidZone
    {
        NavigationAvoidZone(center: SIMD3(x, y, 0), radius: 64, cost: 24, isHard: isHard)
    }

    private static func points(
        _ graph: RuntimeNavigationGraph, _ query: NavigationPathQuery
    ) throws -> [SIMD3<Float>] {
        var graph = graph
        guard case let .path(path) = graph.findPath(query) else {
            Issue.record("no path")
            return []
        }
        #expect(!path.isIncomplete)
        return path.waypoints
    }

    private static func isNear(_ points: [SIMD3<Float>], _ wanted: [SIMD3<Float>]) -> Bool {
        points.count == wanted.count
            && zip(points, wanted).allSatisfy { simd_distance($0, $1) < 0.2 }
    }

    @Test func aFreeWayIsOneLine() throws {
        let points = try Self.points(Self.openGraph(), Self.query())
        #expect(Self.isNear(points, [.zero, SIMD3(400, 0, 0)]))
    }

    @Test func aPathBendsRoundAnActorOnItsWay() throws {
        let points = try Self.points(Self.openGraph(), Self.query(zones: [Self.zone(200)]))
        let side: Float = (points.dropFirst().first?.y ?? 0) < 0 ? -1 : 1
        let wanted = [
            .zero, SIMD3(158.6, side * 81, 0), SIMD3(241.4, side * 81, 0), SIMD3(400, 0, 0)
        ]
        #expect(Self.isNear(points, wanted), "\(points)")
    }

    /// A short arc has one point, in its middle.
    @Test func aPathTakesTheShorterSideOfACircle() throws {
        let zones = [Self.zone(200, 60)]
        let points = try Self.points(Self.openGraph(), Self.query(zones: zones))
        #expect(points.count == 3 || points.count == 4)
        let isBelow = points.dropFirst().dropLast().allSatisfy { $0.y < -25 && $0.y > -32 }
        #expect(isBelow, "\(points)")
    }

    @Test func aWalkThatStartsInsideACircleLeavesItStraightOut() throws {
        let points = try Self.points(
            Self.openGraph(), Self.query(from: SIMD3(150, 0, 0), zones: [Self.zone(200)])
        )
        #expect(points.count > 3)
        let leaves = points.contains { simd_distance($0, SIMD3(109, 0, 0)) < 0.2 }
        #expect(leaves, "\(points)")
    }

    /// The zone fills a corridor of 100 units.
    @Test func onlyASoftZoneIsCrossed() throws {
        var graph = try Self.graph(columns: 6, rows: 1, origin: .zero)
        let (start, goal) = (SIMD3<Float>(50, 50, 0), SIMD3<Float>(550, 50, 0))
        let soft = [Self.zone(300, 50, isHard: false)]
        let points = try Self.points(graph, Self.query(from: start, to: goal, zones: soft))
        #expect(Self.isNear(points, [start, goal]))
        var hard = Self.query(from: start, to: goal, zones: [Self.zone(300, 50)])
        #expect(graph.findPath(hard) == .miss(.disconnected))
        hard.goalRadius = 300
        hard.allowsPartial = false
        #expect(graph.findPath(hard) == .miss(.disconnected))
    }

    @Test func aHardZoneRoundTheGoalBecomesSoft() throws {
        let points = try Self.points(Self.openGraph(), Self.query(zones: [Self.zone(400)]))
        #expect(points.last == SIMD3(400, 0, 0))
    }

    // MARK: Costs

    private static func extraCost(atHeight y: Float) -> Float {
        let point = FitCircle(kind: .point, center: .zero, radius: 0)
        return FitCrossing(
            start: SIMD3(0, y, 0), end: SIMD3(400, y, 0), startCircle: point, endCircle: point
        ).extraCost(of: FitCircle(kind: .soft, center: SIMD3(200, 0, 0), radius: 91))
    }

    @Test func aCrossingCostsTheLongerWayRound() {
        #expect(abs(Self.extraCost(atHeight: 0) - 103.9) < 0.1)
        #expect(abs(Self.extraCost(atHeight: 60) - 280.1) < 0.1)
    }

    @Test func aLineFarBelowACircleDoesNotMeetIt() {
        let point = FitCircle(kind: .point, center: .zero, radius: 0)
        func meets(_ height: Float) -> Bool {
            FitCrossing(
                start: .zero, end: SIMD3(400, 0, 0), startCircle: point, endCircle: point
            ).meets(FitCircle(kind: .hard, center: SIMD3(200, 0, height), radius: 91))
        }
        #expect(meets(90))
        #expect(!meets(92))
    }

    // MARK: Corners

    @Test func aSideIsACornerOnlyWhereItTurnsOutward() {
        func corners(last: SIMD3<Float>) -> [Int] {
            let sides = FitCorridorSides(edges: [
                (SIMD3(0, 0, 0), SIMD3(0, -100, 0)), (SIMD3(100, 0, 0), SIMD3(0, -100, 0)),
                (SIMD3(100, 0, 0), SIMD3(100, -100, 0)), (last, SIMD3(100, -100, 0))
            ], origin: SIMD3(-50, -50, 0))
            return sides.corners(
                .anticlockwise, from: SIMD3(-50, -50, 0), to: SIMD3(250, -50, 0), radius: 27
            ).map(\.order)
        }
        #expect(corners(last: SIMD3(200, 50, 0)).contains(2))
        #expect(!corners(last: SIMD3(200, -50, 0)).contains(2))
    }

    // MARK: Stuck spots

    @Test func everyPathBendsRoundAStuckSpot() throws {
        var graph = try Self.openGraph()
        graph.addStuckSpot(at: SIMD3(200, 0, 0))
        graph.addStuckSpot(at: SIMD3(5000, 0, 0))
        #expect(graph.stuckSpots.values.map(\.count) == [1])
        let points = try Self.points(graph, Self.query())
        #expect(points.count == 4)
        let isRound = points.dropFirst().dropLast().allSatisfy {
            abs(simd_distance($0, SIMD3(200, 0, 0)) - 59) < 0.2
        }
        #expect(isRound, "\(points)")
    }

    @Test func aSpotNearAnOldOneJoinsIt() throws {
        var graph = try Self.openGraph()
        graph.addStuckSpot(at: SIMD3(200, 0, 0))
        graph.addStuckSpot(at: SIMD3(220, 0, 0))
        #expect(graph.stuckSpots.values.flatMap { $0.map(\.radius) } == [52])
        graph.addStuckSpot(at: SIMD3(230, 0, 0))
        #expect(graph.stuckSpots.values.flatMap { $0.map(\.radius) } == [52, 32])
        #expect(graph.isInStuckSpot(SIMD3(150, 0, 0)))
        #expect(!graph.isInStuckSpot(SIMD3(140, 0, 0)))
    }

    @Test func aSpotGoesWithItsCellButNotWithARebuild() throws {
        var graph = try Self.openGraph()
        graph.addStuckSpot(at: SIMD3(200, 0, 0))
        try Self.install(NavigationRuntimeFixture.grid(
            id: 0x100, columns: 10, rows: 8, spacing: 100, origin: SIMD3(-200, -400, 0)
        ), sequence: 1, in: &graph)
        #expect(graph.stuckSpots.count == 1)
        graph.retainCells([])
        #expect(graph.stuckSpots.isEmpty)
    }

    /// Rounding may turn the two ends of an edge that points at the place a hair clockwise.
    @Test func anEdgeThatPointsAtThePlaceHasAThinAngle() throws {
        for step in 0 ..< 2000 {
            let heading = Float(step) * 0.0031
            let way = SIMD3(cos(heading), sin(heading), 0)
            let edge = NavigationOpenEdge(first: 0, last: 1, start: way * 20, end: way * 27.4)
            let angles = try #require(FitWall.angles(of: edge, from: .zero, reach: 64))
            #expect(angles.upperBound - angles.lowerBound < 0.001)
        }
    }
}
