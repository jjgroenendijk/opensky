// A start or a goal beside the navmesh. Rules: docs/skyrim/ai/navigation-off-mesh.md.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NavigationOffMeshTests {
    private static let house = CellSceneLocation.interior(FormID(1))

    /// A square of navmesh from 0 to 400 in X and Y, at height 0.
    private static func graph() throws -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        try graph.setCell(house, scene: NavigationRuntimeFixture.scene(
            location: house,
            navmeshes: [NavigationRuntimeFixture.grid(id: 0x100, columns: 2, rows: 2, spacing: 200)]
        ))
        return graph
    }

    /// Flat ground at height 0, with a wall that fills the level ray at one X.
    private static func ground(wallAt wall: Float? = nil) -> NavigationGroundRay {
        { start, end in
            if let wall, (min(start.x, end.x) ... max(start.x, end.x)).contains(wall) {
                return SIMD3(wall, start.y, start.z)
            }
            return start.z > 0 && end.z <= 0 ? SIMD3(start.x, start.y, 0) : nil
        }
    }

    private static func path(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, ground: NavigationGroundRay? = ground(),
        in graph: RuntimeNavigationGraph? = nil,
        configure: (inout NavigationPathQuery) -> Void = { _ in }
    ) throws -> NavigationPath? {
        var graph = try graph ?? Self.graph()
        var query = NavigationPathQuery(start: start, target: goal, capsuleRadius: 16)
        query.goalRadius = NavigationPathQuery.actorGoalRadius
        configure(&query)
        guard case let .path(path) = graph.findPath(query, ground: ground) else { return nil }
        return path
    }

    @Test func aGroundWalkNeedsAFreeLevelRayAndGround() {
        func reaches(_ goal: SIMD3<Float>, _ ray: NavigationGroundRay) -> Bool {
            NavigationGroundWalk.reaches(goal, from: .zero, radius: 16, ray: ray)
        }
        #expect(reaches(SIMD3(100, 0, 0), Self.ground()))
        #expect(!reaches(SIMD3(100, 0, 0), Self.ground(wallAt: 50)))
        #expect(!reaches(SIMD3(100, 0, 0)) { _, _ in nil }, "no ground")
        #expect(reaches(SIMD3(100, 0, 63), Self.ground()))
        #expect(!reaches(SIMD3(100, 0, 64), Self.ground()))
        #expect(reaches(.zero, Self.ground()))
    }

    /// The nearest edge point lies a tenth of the way to its triangle's centre.
    @Test func theEdgeSearchGivesTheNearestPointsFirst() throws {
        let graph = try Self.graph()
        let points = graph.edgePoints(round: SIMD3(-50, 100, 0))
        #expect(points.count == 8)
        #expect(points.map(\.distance) == points.map(\.distance).sorted())
        let first = try #require(points.first)
        #expect(first.edge == SIMD3(0, 100, 0))
        #expect(first.position.x > 0)
        #expect(first.position.x < 20)
        #expect(graph.edgePoints(round: SIMD3(-600, 100, 0)).isEmpty)
    }

    /// An actor on a rock beside the navmesh walks onto it and on to its goal.
    @Test func aStartBesideTheNavmeshJoinsIt() throws {
        let start = SIMD3<Float>(-100, 100, 0)
        let goal = SIMD3<Float>(300, 100, 0)
        let path = try #require(try Self.path(from: start, to: goal))
        #expect(path.waypoints.first == start)
        #expect(path.waypoints[1].x > 0)
        #expect(path.waypoints.last == goal)
        #expect(try Self.path(from: start, to: goal, ground: nil) == nil)
        #expect(try Self.path(from: start, to: goal, ground: Self.ground(wallAt: -50)) == nil)
    }

    /// The way to the edge and back is longer than the direct walk.
    @Test func twoNearPointsBesideTheNavmeshAreJoinedDirectly() throws {
        let start = SIMD3<Float>(-100, 100, 0)
        let goal = SIMD3<Float>(-100, 160, 0)
        #expect(try Self.path(from: start, to: goal)?.waypoints == [start, goal])
    }

    @Test func aGoalBesideTheNavmeshEndsNearItOrIsWalkedTo() throws {
        let start = SIMD3<Float>(300, 100, 0)
        let near = try #require(try Self.path(from: start, to: SIMD3(-10, 100, 0)))
        #expect(near.target.x > 0, "within the goal radius the goal moves to the edge point")
        #expect(near.waypoints.last == near.target)
        #expect(!near.isIncomplete)

        let far = SIMD3<Float>(-100, 100, 0)
        let walked = try #require(try Self.path(from: start, to: far))
        #expect(walked.waypoints.last == far)
        #expect(!walked.isIncomplete)

        let walled = try #require(
            try Self.path(from: start, to: far, ground: Self.ground(wallAt: -50))
        )
        #expect(walled.isIncomplete)
        #expect(walled.target == far)
        #expect(try #require(walled.waypoints.last).x > 0)

        let none = SIMD3<Float>(-700, 100, 0)
        #expect(try Self.path(from: start, to: none) == nil, "no edge within 512 units")
    }

    /// Without navmesh data only a goal less than 512 units away can be reached.
    @Test func aCellWithoutNavmeshAllowsOnlyTheDirectWalk() throws {
        var bare = RuntimeNavigationGraph()
        bare.setCell(Self.house, scene: NavigationRuntimeFixture.scene(
            location: Self.house, navmeshes: []
        ))
        let goal = SIMD3<Float>(500, 0, 0)
        #expect(try Self.path(from: .zero, to: goal, in: bare)?.waypoints == [.zero, goal])
        #expect(try Self.path(from: .zero, to: SIMD3(512, 0, 0), in: bare) == nil)
        let fighter = try Self.path(
            from: .zero, to: goal, in: bare, configure: { $0.isCombat = true }
        )
        #expect(fighter == nil)
    }

    /// A fighter off the triangles tries the direct walk up to 1,024 units first.
    @Test func aFighterBesideTheNavmeshWalksStraightAtItsTarget() throws {
        let start = SIMD3<Float>(-300, 100, 0)
        let goal = SIMD3<Float>(300, 100, 0)
        let path = try Self.path(from: start, to: goal, configure: { $0.isCombat = true })
        #expect(path?.waypoints == [start, goal])
    }

    /// Two squares with a gap: the search fails, the line is blocked at the gap, and the ground
    /// between them is free.
    @Test func aBlockedSearchFallsBackToTheGroundWalk() throws {
        var graph = RuntimeNavigationGraph()
        try graph.setCell(Self.house, scene: NavigationRuntimeFixture.scene(
            location: Self.house,
            navmeshes: [
                NavigationRuntimeFixture.grid(id: 0x100, columns: 1, rows: 1, spacing: 100),
                NavigationRuntimeFixture.grid(
                    id: 0x200, columns: 1, rows: 1, spacing: 100, origin: SIMD3(400, 0, 0)
                )
            ]
        ))
        let start = SIMD3<Float>(50, 50, 0)
        let goal = SIMD3<Float>(450, 50, 0)
        let small = try Self.path(from: start, to: goal, in: graph) {
            $0.goalRadius = -.infinity
        }
        #expect(small?.waypoints == [start, goal])
        #expect(try Self.path(from: start, to: goal, in: graph) {
            $0.goalRadius = -.infinity
            $0.setBody(radius: 90, height: 128)
        } == nil)
    }

    /// An edge far below the place comes after one with a good height, though it is nearer.
    @Test func theEdgeSearchPrefersAGoodHeight() throws {
        var graph = RuntimeNavigationGraph()
        try graph.setCell(Self.house, scene: NavigationRuntimeFixture.scene(
            location: Self.house,
            navmeshes: [
                NavigationRuntimeFixture.grid(
                    id: 0x100, columns: 1, rows: 1, spacing: 100, origin: SIMD3(50, 0, -200)
                ),
                NavigationRuntimeFixture.grid(
                    id: 0x200, columns: 1, rows: 1, spacing: 100, origin: SIMD3(200, 0, 0)
                )
            ]
        ))
        let points = graph.edgePoints(round: SIMD3(0, 50, 0))
        #expect(points.first?.triangle.navmesh == FormID(0x200))
        #expect(points.last?.triangle.navmesh == FormID(0x100))
        #expect(graph.navmeshes(connectedTo: FormID(0x100)) == [FormID(0x100)])
        let own = graph.edgePoints(round: SIMD3(0, 50, 0), connectedTo: FormID(0x100))
        #expect(own.allSatisfy { $0.triangle.navmesh == FormID(0x100) })
        #expect(own.count == 4)
    }

    /// A joined edge point ends 19% of the way to the centre of its triangle.
    @Test func aJoinedPointMovesOnceMore() throws {
        let graph = try Self.graph()
        let point = try #require(graph.edgePoints(round: SIMD3(-50, 100, 0)).first)
        let centre = try #require(graph.triangle(point.triangle)).centroid
        let wanted = point.edge + (centre - point.edge) * 0.19
        #expect(simd_distance(graph.joined(at: point).position, wanted) < 0.01)
    }
}
