// Runtime navmesh graph, projection, deterministic A*, door traversal and
// bounded repathing over synthetic in-code geometry.

@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct NavigationRuntimeTests {
    @Test
    func projectsFeetOntoTrianglePlaneAndReportsBoundedMisses() throws {
        let slope = try NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [SIMD3(0, 0, 0), SIMD3(10, 0, 10), SIMD3(0, 10, 0)],
            triangles: [NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2))]
        )
        let degenerate = try NavigationRuntimeFixture.navmesh(
            id: 0x101,
            vertices: [SIMD3(50, 0, 0), SIMD3(51, 0, 0), SIMD3(52, 0, 0)],
            triangles: [NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2))]
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [slope, degenerate]
        ))

        let projection = try #require(graph.projection(
            of: SIMD3(5, 2, 20), searchRadius: 20
        ).hit)
        #expect(abs(projection.position.x - 5) < 0.001)
        #expect(abs(projection.position.y - 2) < 0.001)
        #expect(abs(projection.position.z - 5) < 0.001)
        #expect(graph.projection(of: SIMD3(51, 0, 0), searchRadius: 1) == .miss)
        #expect(graph.projection(of: SIMD3(500, 500, 0), searchRadius: 5) == .miss)
    }

    @Test
    func gridPathIsDeterministicAndCarriesQueryStats() throws {
        let mesh = try NavigationRuntimeFixture.grid(
            id: 0x100, columns: 2, rows: 2, spacing: 100
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        var query = NavigationPathQuery(
            start: SIMD3(40, 40, 2),
            target: SIMD3(160, 160, 2),
            capsuleRadius: 5
        )
        // A goal with a facing skips the straight line.
        query.asksFacing = true
        #expect(graph.triangleCount == 8)
        #expect(graph.projection(of: query.start, searchRadius: 5) != .miss)

        let first = graph.findPath(query)
        let second = graph.findPath(query)
        #expect(first == second)
        let path = try #require(first.path)
        let firstWaypoint = try #require(path.waypoints.first)
        let lastWaypoint = try #require(path.waypoints.last)
        #expect(simd_distance(firstWaypoint, SIMD3(40, 40, 0)) < 0.001)
        #expect(simd_distance(lastWaypoint, SIMD3(160, 160, 0)) < 0.001)
        #expect(path.stats.nodesExpanded > 0)
        #expect(path.stats.corridorTriangleCount >= 3)
        #expect(path.doorCrossings.isEmpty)
    }

    @Test
    func crossCellLinkExistsOnlyWhileBothCellsAreResident() throws {
        let fixture = try Self.crossCellFixture()
        var graph = RuntimeNavigationGraph()
        graph.setCell(fixture.firstLocation, scene: fixture.firstScene)
        graph.setCell(fixture.secondLocation, scene: fixture.secondScene)
        let query = Self.crossCellQuery
        #expect(graph.triangleCount == 2)
        #expect(graph.projection(of: query.start, searchRadius: 2) != .miss)

        let path = try #require(graph.findPath(query).path)
        #expect(path.stats.corridorTriangleCount == 2)
        #expect(graph.pathIsCurrent(path, target: query.target))
        #expect(!graph.pathIsCurrent(
            path,
            target: query.target + SIMD3(10, 0, 0),
            targetMoveTolerance: 5
        ))

        graph.removeCell(fixture.secondLocation)
        #expect(!graph.pathIsCurrent(path, target: query.target))
        #expect(graph.findPath(query) == .miss(.targetProjection))
    }

    /// Two navmeshes of one house, joined only by a pair of doors. The route map plans the
    /// door, and the triangle search runs up to it and on from its other side.
    @Test
    func aLoadDoorIsPlannedByTheRouteAndSplitsThePath() throws {
        let house = CellSceneLocation.interior(FormID(1))
        let near = SIMD3<Float>(80, 50, 0)
        let far = SIMD3<Float>(280, 50, 0)
        var graph = RuntimeNavigationGraph()
        try graph.setCell(house, scene: NavigationRuntimeFixture.scene(
            location: house,
            navmeshes: [
                Self.doorMesh(id: 0x100, offset: 0, door: 0xA00),
                Self.doorMesh(id: 0x200, offset: 200, door: 0xB00)
            ],
            doors: [
                NavigationRuntimeFixture.placedDoor(
                    reference: 0xA00, destination: 0xB00, position: near
                ),
                NavigationRuntimeFixture.placedDoor(
                    reference: 0xB00, destination: 0xA00, position: far
                )
            ]
        ))
        var query = NavigationPathQuery(
            start: SIMD3(60, 50, 0), target: SIMD3(260, 50, 0), capsuleRadius: 0
        )
        query.goalRadius = -.infinity
        #expect(graph.findPath(query).path == nil, "the triangle search crosses no load door")

        var nodes = [0x100, 0x200].map {
            NavmeshRouteNode(navmesh: FormID($0), location: .interior(cell: FormID(1)))
        }
        nodes[0].doors = [FormID(0xA00)]
        nodes[1].doors = [FormID(0xB00)]
        graph.routes = NavmeshRouteMap(nodes: nodes, doors: [
            FormID(0xA00): NavmeshRouteDoor(position: near, destination: FormID(0xB00)),
            FormID(0xB00): NavmeshRouteDoor(position: far, destination: FormID(0xA00))
        ])
        let path = try #require(graph.findPath(query).path)
        #expect(path.waypoints == [query.start, near, far, query.target])
        #expect(path.doorCrossings == [
            NavigationDoorCrossing(door: FormID(0xA00), waypointIndex: 1)
        ])
        #expect(path.corridor.map(\.navmesh) == [FormID(0x100), FormID(0x200)])

        // A race that never opens doors finds no way through. The goal is near, so it
        // keeps the partial path to this side of the door.
        var doorless = query
        doorless.opensDoors = false
        #expect(graph.findPath(doorless).path == nil)
        doorless.goalRadius = 0
        #expect(graph.findPath(doorless).path?.doorCrossings.isEmpty == true)

        // A locked door the actor has no key for is refused the same way.
        var locked = query
        locked.doors.refused = [FormID(0xA00)]
        #expect(graph.findPath(locked).path == nil)
    }

    @Test
    func unloadInvalidationQueuesOnlyBoundedRepaths() throws {
        let fixture = try Self.crossCellFixture()
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 1)
        streamer.composition.setCell(fixture.firstScene, at: CellCoordinate(x: 0, y: 0))
        streamer.composition.setCell(fixture.secondScene, at: CellCoordinate(x: 1, y: 0))
        let path = try #require(streamer.navigation.findPath(Self.crossCellQuery).path)
        streamer.composition.removeCell(at: CellCoordinate(x: 1, y: 0))
        #expect(!streamer.navigation.navigationPathIsCurrent(
            path,
            target: Self.crossCellQuery.target
        ))

        var responses: [NavigationRepathResponse] = []
        streamer.navigationState.onRepath = { responses.append($0) }
        for identifier in 1 ... 3 {
            streamer.navigation.requestNavigationRepath(NavigationRepathRequest(
                identifier: UInt64(identifier), query: Self.crossCellQuery
            ))
        }
        streamer.navigation.advanceNavigation()

        #expect(responses.map(\.identifier) == [1, 2])
        // The target cell is gone, so no repath can reach it.
        #expect(responses.allSatisfy { $0.result.path == nil })
        #expect(streamer.navigationState.repathRequests.map(\.identifier) == [3])
    }

    @Test
    func ledgeLinkBecomesALedgeCrossing() throws {
        let upper = try NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0)],
            triangles: [NavmeshFixture.Triangle(
                vertices: SIMD3(0, 1, 2),
                neighbors: SIMD3(-1, 0, -1),
                flags: NavmeshGeometry.TriangleFlags.edge12Link.rawValue
            )],
            edgeLinks: [NavmeshFixture.EdgeLink(type: 2, navmesh: 0x200, triangle: 0)]
        )
        let lower = try NavigationRuntimeFixture.navmesh(
            id: 0x200,
            vertices: [SIMD3(100, 0, -100), SIMD3(100, 100, -100), SIMD3(0, 100, -100)],
            triangles: [NavmeshFixture.Triangle(
                vertices: SIMD3(0, 1, 2),
                neighbors: SIMD3(-1, -1, 0),
                flags: NavmeshGeometry.TriangleFlags.edge20Link.rawValue
            )],
            edgeLinks: [NavmeshFixture.EdgeLink(type: 1, navmesh: 0x100, triangle: 0)]
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [upper, lower]
        ))
        let path = try #require(graph.findPath(NavigationPathQuery(
            start: SIMD3(20, 20, 0), target: SIMD3(80, 80, -100),
            capsuleRadius: 0
        )).path)

        let crossing = try #require(path.ledgeCrossings.first)
        #expect(path.ledgeCrossings.count == 1)
        #expect(path.waypoints[crossing.waypointIndex].z == 0)
        #expect(path.waypoints[crossing.waypointIndex + 1].z == -100)
    }

    private static let crossCellQuery = NavigationPathQuery(
        start: SIMD3(4094, 1, 0),
        target: SIMD3(4097, 1, 0),
        capsuleRadius: 0
    )

    private static func crossCellFixture() throws -> NavigationCrossCellFixture {
        let first = try NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [SIMD3(4086, 0, 0), SIMD3(4096, 0, 0), SIMD3(4096, 10, 0)],
            triangles: [NavmeshFixture.Triangle(
                vertices: SIMD3(0, 1, 2),
                neighbors: SIMD3(-1, 0, -1),
                flags: NavmeshGeometry.TriangleFlags.edge12Link.rawValue
            )],
            edgeLinks: [NavmeshFixture.EdgeLink(navmesh: 0x200, triangle: 0)]
        )
        let second = try NavigationRuntimeFixture.navmesh(
            id: 0x200,
            vertices: [SIMD3(4096, 0, 0), SIMD3(4106, 0, 0), SIMD3(4096, 10, 0)],
            triangles: [NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2))]
        )
        let firstLocation = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        let secondLocation = CellSceneLocation.exterior(CellCoordinate(x: 1, y: 0))
        return NavigationCrossCellFixture(
            firstLocation: firstLocation,
            firstScene: NavigationRuntimeFixture.scene(
                location: firstLocation, navmeshes: [first]
            ),
            secondLocation: secondLocation,
            secondScene: NavigationRuntimeFixture.scene(
                location: secondLocation, navmeshes: [second]
            )
        )
    }

    private static func doorMesh(id: UInt32, offset: Float, door: UInt32) throws -> Navmesh {
        try NavigationRuntimeFixture.navmesh(
            id: id,
            vertices: [
                SIMD3(offset, 50, 0), SIMD3(offset + 100, 0, 0), SIMD3(offset + 100, 100, 0)
            ],
            triangles: [NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2))],
            doorLinks: [NavmeshFixture.DoorLink(triangle: 0, door: door)]
        )
    }
}

extension NavigationRuntimeTests {
    /// Three squares in an L. The path keeps the radius and 5 more from the inner corner.
    @Test
    func aPathKeepsItsRadiusFromACorner() throws {
        let mesh = try NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [
                SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(200, 0, 0), SIMD3(0, 100, 0),
                SIMD3(100, 100, 0), SIMD3(200, 100, 0), SIMD3(100, 200, 0), SIMD3(200, 200, 0)
            ],
            triangles: [
                NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 4), neighbors: SIMD3(-1, 3, 1)),
                NavmeshFixture.Triangle(vertices: SIMD3(0, 4, 3), neighbors: SIMD3(0, -1, -1)),
                NavmeshFixture.Triangle(vertices: SIMD3(1, 2, 5), neighbors: SIMD3(-1, -1, 3)),
                NavmeshFixture.Triangle(vertices: SIMD3(1, 5, 4), neighbors: SIMD3(2, 4, 0)),
                NavmeshFixture.Triangle(vertices: SIMD3(4, 5, 7), neighbors: SIMD3(3, -1, 5)),
                NavmeshFixture.Triangle(vertices: SIMD3(4, 7, 6), neighbors: SIMD3(4, -1, -1))
            ]
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.interior(FormID(1)), scene: NavigationRuntimeFixture.scene(
            location: .interior(FormID(1)), navmeshes: [mesh]
        ))
        let start = SIMD3<Float>(20, 50, 0)
        let target = SIMD3<Float>(150, 180, 0)
        let path = try #require(graph.findPath(NavigationPathQuery(
            start: start, target: target, capsuleRadius: 10
        )).path)

        #expect(path.waypoints.count == 3)
        #expect(path.waypoints.first == start)
        #expect(path.waypoints.last == target)
        let bend = try #require(path.waypoints.dropFirst().first)
        #expect(abs(simd_distance(bend, SIMD3(100, 100, 0)) - 15) < 0.01)
    }

    /// A straight walk stops where the navmesh ends.
    @Test
    func aClearLineEndsAtItsGoalOrAtTheEdge() throws {
        var graph = RuntimeNavigationGraph()
        let house = CellSceneLocation.interior(FormID(1))
        try graph.setCell(house, scene: NavigationRuntimeFixture.scene(
            location: house, navmeshes: [Self.doorMesh(id: 0x100, offset: 0, door: 0xA00)],
            doors: []
        ))
        let start = SIMD3<Float>(60, 50, 0)
        let clear = try #require(graph.clearLine(from: start, to: SIMD3(61, 50, 0)))
        #expect(clear.isClear)
        #expect(clear.end == SIMD3(61, 50, 0))
        let blocked = try #require(graph.clearLine(from: start, to: SIMD3(250, 50, 0)))
        #expect(!blocked.isClear)
        #expect(abs(blocked.end.x - 100) < 0.01)
        #expect(graph.clearLine(from: SIMD3(-50, 50, 0), to: start) == nil)
    }
}

private struct NavigationCrossCellFixture {
    let firstLocation: CellSceneLocation
    let firstScene: CellScene
    let secondLocation: CellSceneLocation
    let secondScene: CellScene
}

extension NavigationProjectionResult {
    fileprivate var hit: NavigationProjection? {
        guard case let .hit(projection) = self else { return nil }
        return projection
    }
}

extension NavigationPathResult {
    fileprivate var path: NavigationPath? {
        guard case let .path(path) = self else { return nil }
        return path
    }
}
