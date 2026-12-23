// The triangle search over the navmesh route: pass 1 keeps to the route, and a goal on a
// navmesh that is not loaded is reached in straight lines.

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationRouteTests {
    private static let world = FormID(0x3C)

    /// A chain of navmeshes, one per exterior cell along x, each linked to the next.
    private static func chain(_ ids: [UInt32]) -> NavmeshRouteMap {
        NavmeshRouteMap(nodes: ids.enumerated().map { offset, id in
            var node = NavmeshRouteNode(
                navmesh: FormID(id), location: .exterior(world: world, x: Int32(offset), y: 0)
            )
            node.centre = SIMD3(Float(offset) * 4096 + 10, 10, 0)
            node.edgeLinks = [ids[max(offset - 1, 0)], ids[min(offset + 1, ids.count - 1)]]
                .filter { $0 != id }.map { FormID($0) }
            return node
        }, doors: [:])
    }

    private static func load(_ ids: [UInt32], into graph: inout RuntimeNavigationGraph) throws {
        for (offset, id) in ids.enumerated() {
            let location = CellSceneLocation.exterior(CellCoordinate(x: Int32(offset), y: 0))
            try graph.setCell(location, scene: NavigationRuntimeFixture.scene(
                location: location,
                navmeshes: [NavigationRuntimeFixture.grid(id: id, columns: 2, rows: 2)]
            ))
        }
    }

    private static func ends(
        _ start: UInt32, _ goal: UInt32
    ) -> NavigationProjectedEndpoints {
        func point(_ id: UInt32) -> NavigationProjection {
            NavigationProjection(
                triangle: NavigationTriangleID(navmesh: FormID(id), triangle: 0),
                position: SIMD3(1, 1, 0), distance: 0
            )
        }
        return NavigationProjectedEndpoints(start: point(start), target: point(goal))
    }

    @Test
    func passOneKeepsToTheRouteAndAddsTheEndsOfAShortOne() throws {
        let ids: [UInt32] = [0x100, 0x101, 0x102, 0x103, 0x104]
        var graph = RuntimeNavigationGraph()
        try Self.load(ids, into: &graph)
        let query = NavigationPathQuery(start: .zero, target: .zero)
        #expect(graph.firstPassNavmeshes(between: Self.ends(0x100, 0x103), query: query) == nil)
        graph.routes = Self.chain(ids)
        let long = graph.firstPassNavmeshes(between: Self.ends(0x100, 0x103), query: query)
        #expect(long == Set([0x100, 0x101, 0x102, 0x103].map { FormID($0) }))
        let short = graph.firstPassNavmeshes(between: Self.ends(0x100, 0x101), query: query)
        #expect(short == Set([0x100, 0x101, 0x102].map { FormID($0) }))
    }

    @Test
    func aLoadedGoalIsFoundInPassOne() throws {
        var graph = RuntimeNavigationGraph()
        try Self.load([0x100], into: &graph)
        graph.routes = Self.chain([0x100])
        let query = NavigationPathQuery(
            start: SIMD3(1, 1, 0), target: SIMD3(19, 19, 0), capsuleRadius: 0, projectionRadius: 2
        )
        guard case let .path(path) = graph.findPath(query) else {
            Issue.record("no path")
            return
        }
        #expect(path.waypoints.last == SIMD3(19, 19, 0))
        #expect(path.pendingNavmeshes.isEmpty)
    }

    @Test
    func aGoalOnANavmeshNotLoadedIsReachedInStraightLines() throws {
        var graph = RuntimeNavigationGraph()
        try Self.load([0x100], into: &graph)
        var query = NavigationPathQuery(
            start: SIMD3(1, 1, 0), target: SIMD3(8200, 10, 0), capsuleRadius: 0,
            projectionRadius: 2
        )
        query.goalRadius = 64
        #expect(graph.findPath(query) == .miss(.targetProjection))

        graph.routes = Self.chain([0x100, 0x101, 0x102])
        guard case let .path(path) = graph.findPath(query) else {
            Issue.record("no path")
            return
        }
        #expect(path.waypoints.suffix(2) == [SIMD3(4106, 10, 0), SIMD3(8200, 10, 0)])
        #expect(path.pendingNavmeshes == [FormID(0x101), FormID(0x102)])
        #expect(graph.pathIsCurrent(path, target: query.target))
        // Once a navmesh of the straight stretch loads, the path is planned again.
        try Self.load([0x100, 0x101], into: &graph)
        #expect(!graph.pathIsCurrent(path, target: query.target))
    }

    @Test
    func aStraightStretchCrossesADoorToItsPartner() throws {
        var graph = RuntimeNavigationGraph()
        try Self.load([0x100], into: &graph)
        var start = NavmeshRouteNode(
            navmesh: FormID(0x100), location: .exterior(world: Self.world, x: 0, y: 0)
        )
        start.doors = [FormID(0x10)]
        var far = NavmeshRouteNode(
            navmesh: FormID(0x101), location: .exterior(world: Self.world, x: 3, y: 0)
        )
        far.centre = SIMD3(12300, 10, 0)
        far.doors = [FormID(0x11)]
        graph.routes = NavmeshRouteMap(nodes: [start, far], doors: [
            FormID(0x10): NavmeshRouteDoor(position: SIMD3(20, 20, 0), destination: FormID(0x11)),
            FormID(0x11): NavmeshRouteDoor(position: SIMD3(12290, 0, 0), destination: FormID(0x10))
        ])
        let query = NavigationPathQuery(
            start: SIMD3(1, 1, 0), target: SIMD3(12350, 10, 0), capsuleRadius: 0,
            projectionRadius: 2
        )
        guard case let .path(path) = graph.findPath(query) else {
            Issue.record("no path")
            return
        }
        let crossing = try #require(path.doorCrossings.last)
        #expect(crossing.door == FormID(0x10))
        #expect(path.waypoints[crossing.waypointIndex] == SIMD3(20, 20, 0))
        #expect(path.waypoints.suffix(2) == [SIMD3(12290, 0, 0), SIMD3(12350, 10, 0)])
    }

    /// The goal point also lies on the loaded exterior navmesh, but the query names the
    /// interior, so the path goes through the door to the interior navmesh.
    @Test
    func aGoalInANamedInteriorIsReachedThroughItsDoor() throws {
        var graph = RuntimeNavigationGraph()
        try Self.load([0x100], into: &graph)
        var start = NavmeshRouteNode(
            navmesh: FormID(0x100), location: .exterior(world: Self.world, x: 0, y: 0)
        )
        start.doors = [FormID(0x10)]
        var house = NavmeshRouteNode(
            navmesh: FormID(0x101),
            location: .interior(cell: FormID(0x99))
        )
        house.centre = SIMD3(300, 300, 0)
        house.doors = [FormID(0x11)]
        graph.routes = NavmeshRouteMap(nodes: [start, house], doors: [
            FormID(0x10): NavmeshRouteDoor(position: SIMD3(20, 20, 0), destination: FormID(0x11)),
            FormID(0x11): NavmeshRouteDoor(position: SIMD3(280, 300, 0), destination: FormID(0x10))
        ])
        var query = NavigationPathQuery(
            start: SIMD3(1, 1, 0), target: SIMD3(5, 5, 0), capsuleRadius: 0,
            projectionRadius: 2
        )
        query.targetSpace = .interior(FormID(0x99))
        guard case let .path(path) = graph.findPath(query) else {
            Issue.record("no path")
            return
        }
        #expect(path.doorCrossings.last?.door == FormID(0x10))
        #expect(path.waypoints.last == SIMD3(5, 5, 0))
    }

    /// A walker in a house with a goal outdoors leaves through the load door.
    @Test
    func aGoalInANamedWorldspaceIsReachedFromAHouse() throws {
        var graph = RuntimeNavigationGraph()
        try Self.load([0x100], into: &graph)
        var house = NavmeshRouteNode(
            navmesh: FormID(0x100), location: .interior(cell: FormID(0x99))
        )
        house.doors = [FormID(0x10)]
        var outside = NavmeshRouteNode(
            navmesh: FormID(0x101), location: .exterior(world: Self.world, x: 0, y: 0)
        )
        outside.centre = SIMD3(300, 300, 0)
        outside.doors = [FormID(0x11)]
        graph.routes = NavmeshRouteMap(nodes: [house, outside], doors: [
            FormID(0x10): NavmeshRouteDoor(position: SIMD3(20, 20, 0), destination: FormID(0x11)),
            FormID(0x11): NavmeshRouteDoor(position: SIMD3(280, 300, 0), destination: FormID(0x10))
        ])
        var query = NavigationPathQuery(
            start: SIMD3(1, 1, 0), target: SIMD3(320, 310, 0), capsuleRadius: 0,
            projectionRadius: 2
        )
        query.targetSpace = .world(Self.world)
        guard case let .path(path) = graph.findPath(query) else {
            Issue.record("no path")
            return
        }
        #expect(path.doorCrossings.last?.door == FormID(0x10))
        #expect(path.waypoints.last == SIMD3(320, 310, 0))
    }
}
