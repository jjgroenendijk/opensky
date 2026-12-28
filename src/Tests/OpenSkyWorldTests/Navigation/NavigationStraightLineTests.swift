// The straight line tried before the triangle search.
// Rules: docs/skyrim/ai/navigation-off-mesh.md#the-straight-line-check.

@testable import OpenSkyCells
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
struct NavigationStraightLineTests {
    private static let house = CellSceneLocation.interior(FormID(1))

    private static func graph(_ navmesh: Navmesh) -> RuntimeNavigationGraph {
        var graph = RuntimeNavigationGraph()
        graph.setCell(house, scene: NavigationRuntimeFixture.scene(
            location: house, navmeshes: [navmesh]
        ))
        return graph
    }

    private static func path(
        _ graph: RuntimeNavigationGraph, from start: SIMD3<Float>, to goal: SIMD3<Float>,
        radius: Float = 16, configure: (inout NavigationPathQuery) -> Void = { _ in }
    ) -> NavigationPath? {
        var graph = graph
        var query = NavigationPathQuery(start: start, target: goal, capsuleRadius: radius)
        configure(&query)
        guard case let .path(path) = graph.findPath(query) else { return nil }
        return path
    }

    @Test func aClearLineIsThePath() throws {
        let graph = try Self.graph(NavigationRuntimeFixture.grid(
            id: 0x100, columns: 4, rows: 4, spacing: 100
        ))
        let start = SIMD3<Float>(50, 60, 0)
        let goal = SIMD3<Float>(350, 310, 0)
        let path = try #require(Self.path(graph, from: start, to: goal))
        #expect(path.waypoints == [start, goal])
        #expect(path.stats.nodesExpanded == 0)
        #expect(path.corridor.first == graph.triangle(holding: start))
        #expect(path.corridor.last == graph.triangle(holding: goal))
        #expect(path.cellSequences.keys.contains(Self.house))

        let searched = Self.path(graph, from: start, to: goal) {
            $0.avoidZones = [NavigationAvoidZone(center: .zero, radius: 1, cost: 1)]
        }
        #expect(try #require(searched).stats.nodesExpanded > 0, "avoid zones skip the check")
        let facing = Self.path(graph, from: start, to: goal) { $0.asksFacing = true }
        #expect(try #require(facing).stats.nodesExpanded > 0, "so does a goal with a facing")
    }

    /// The middle line is free, and the line beside a wide walker leaves the navmesh.
    @Test func aSideLineOffTheNavmeshStartsTheSearch() throws {
        let graph = try Self.graph(NavigationRuntimeFixture.grid(
            id: 0x100, columns: 4, rows: 1, spacing: 100
        ))
        let start = SIMD3<Float>(50, 20, 0)
        let goal = SIMD3<Float>(350, 20, 0)
        #expect(Self.path(graph, from: start, to: goal)?.stats.nodesExpanded == 0)
        let wide = try #require(Self.path(graph, from: start, to: goal, radius: 30))
        #expect(wide.stats.nodesExpanded > 0)
    }

    /// Two arms of an L: the line between their ends leaves the navmesh at an open edge.
    @Test func anOpenEdgeBlocksTheLine() throws {
        let mesh = try NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [
                SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0),
                SIMD3(500, 0, 0), SIMD3(0, 500, 0)
            ],
            triangles: [
                NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2), neighbors: SIMD3(-1, -1, -1))
            ]
        )
        let graph = Self.graph(mesh)
        let node = try #require(graph.triangle(holding: SIMD3(10, 10, 0)))
        #expect(graph.line(from: SIMD3(10, 10, 0), on: node, to: SIMD3(80, 80, 0)) == nil)
        #expect(graph.line(from: SIMD3(10, 10, 0), on: node, to: SIMD3(20, 60, 0)) != nil)
    }

    /// A walker 128 high crosses a ridge: 32 units off the line gives a point, 31 none.
    @Test func aRidgeAddsAPoint() {
        func points(_ height: Float) -> [SIMD3<Float>] {
            NavigationStraightLine.thinned(
                [SIMD3(0, 0, 0), SIMD3(500, 0, height), SIMD3(1000, 0, 0)], height: 128
            )
        }
        #expect(points(31).count == 2)
        #expect(points(32) == [SIMD3(0, 0, 0), SIMD3(500, 0, 32), SIMD3(1000, 0, 0)])
        #expect(NavigationStraightLine.thinned([.zero], height: 128) == [.zero])
    }

    /// Two triangles with an edge between them from (100, 0) to (0, 100).
    private static func pair(second: NavmeshGeometry.TriangleFlags) throws
        -> RuntimeNavigationGraph
    {
        try graph(NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0), SIMD3(100, 100, 0)],
            triangles: [
                NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2), neighbors: SIMD3(-1, 1, -1)),
                NavmeshFixture.Triangle(
                    vertices: SIMD3(1, 3, 2), neighbors: SIMD3(-1, -1, 0), flags: second.rawValue
                )
            ]
        ))
    }

    private static let near = SIMD3<Float>(20, 20, 0)
    private static let far = SIMD3<Float>(80, 80, 0)

    private static func isStraight(_ path: NavigationPath?) -> Bool? {
        path.map { $0.stats.nodesExpanded == 0 }
    }

    /// The shore stops the line of a swimmer too. A fighter follows the search's water rule.
    @Test func theShoreStopsTheLine() throws {
        let graph = try Self.pair(second: .water)
        #expect(Self.isStraight(Self.path(graph, from: Self.near, to: Self.far)) == false)
        #expect(Self.path(graph, from: Self.near, to: Self.far) {
            $0.water = .landOnly
            $0.goalRadius = -.infinity
        } == nil)
        #expect(Self.isStraight(
            Self.path(graph, from: Self.near, to: Self.far) { $0.isCombat = true }
        ) == true)
    }

    /// The line and the fitted path close "no large creatures" triangles from a radius of 80.
    @Test func aLargeActorStaysOffTheLine() throws {
        let graph = try Self.graph(NavigationRuntimeFixture.navmesh(
            id: 0x100,
            vertices: [
                SIMD3(0, 0, 0), SIMD3(1000, 0, 0), SIMD3(0, 1000, 0), SIMD3(1000, 1000, 0)
            ],
            triangles: [
                NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2), neighbors: SIMD3(-1, 1, -1)),
                NavmeshFixture.Triangle(
                    vertices: SIMD3(1, 3, 2), neighbors: SIMD3(-1, -1, 0),
                    flags: NavmeshGeometry.TriangleFlags.noLargeCreatures.rawValue
                )
            ]
        ))
        func straight(_ radius: Float) -> Bool? {
            Self.isStraight(Self.path(
                graph, from: SIMD3(300, 300, 0), to: SIMD3(700, 700, 0), radius: radius
            ))
        }
        #expect(straight(79) == true)
        #expect(straight(80) == nil)
    }

    /// An ordinary line runs through a refused obstacle. A fighter's line asks the door check.
    @Test func onlyAFighterAsksTheDoorCheck() throws {
        var graph = try Self.pair(second: [])
        graph.setDoorObstacles([NavigationDoorObstacle(
            door: FormID(0xD00),
            bounds: ObjectBounds(minimum: SIMD3(-10, -5, 0), maximum: SIMD3(10, 5, 100)),
            transform: simd_float4x4(
                SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(80, 80, 0, 1)
            ),
            isMinimalUse: false
        )])
        #expect(Self.isStraight(Self.path(graph, from: Self.near, to: Self.far) {
            $0.opensDoors = false
        }) == true)
        let fight = Self.path(graph, from: Self.near, to: Self.far) {
            $0.isCombat = true
            $0.opensDoors = false
        }
        #expect(Self.isStraight(fight) != true)
        #expect(Self.isStraight(Self.path(graph, from: Self.near, to: Self.far) {
            $0.isCombat = true
        }) == true)
    }

    /// The ordinary line stops at a ledge down, so the search can jump there. A fighter's line
    /// crosses it. No line climbs a ledge.
    @Test(arguments: [(UInt32(0), true, true), (2, false, true), (1, nil, nil)])
    func ledgesAndLines(link: UInt32, plain: Bool?, fighter: Bool?) throws {
        var graph = RuntimeNavigationGraph()
        try graph.setCell(Self.house, scene: NavigationRuntimeFixture.scene(
            location: Self.house,
            navmeshes: [
                NavigationRuntimeFixture.navmesh(
                    id: 0x100,
                    vertices: [SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0)],
                    triangles: [NavmeshFixture.Triangle(
                        vertices: SIMD3(0, 1, 2), neighbors: SIMD3(-1, 0, -1),
                        flags: NavmeshGeometry.TriangleFlags.edge12Link.rawValue
                    )],
                    edgeLinks: [NavmeshFixture.EdgeLink(type: link, navmesh: 0x200, triangle: 0)]
                ),
                NavigationRuntimeFixture.navmesh(
                    id: 0x200,
                    vertices: [SIMD3(100, 0, 0), SIMD3(100, 100, 0), SIMD3(0, 100, 0)],
                    triangles: [NavmeshFixture.Triangle(vertices: SIMD3(0, 1, 2))]
                )
            ]
        ))
        func straight(_ isCombat: Bool) -> Bool? {
            Self.isStraight(Self.path(graph, from: Self.near, to: Self.far) {
                $0.isCombat = isCombat
                $0.goalRadius = -.infinity
            })
        }
        #expect(straight(false) == plain)
        #expect(straight(true) == fighter)
    }

    /// A fighter goes round a zone it stands outside of, and through one it stands in.
    @Test func aFightersLineStopsAtAnAvoidZone() throws {
        let graph = try Self.graph(NavigationRuntimeFixture.grid(
            id: 0x100, columns: 4, rows: 4, spacing: 100
        ))
        func straight(zoneAt centre: SIMD3<Float>) -> Bool? {
            Self.isStraight(Self.path(
                graph, from: SIMD3(50, 200, 0), to: SIMD3(350, 200, 0)
            ) {
                $0.isCombat = true
                $0.avoidZones = [NavigationAvoidZone(center: centre, radius: 40, cost: 5)]
            })
        }
        #expect(straight(zoneAt: SIMD3(200, 200, 0)) == false)
        #expect(straight(zoneAt: SIMD3(60, 200, 0)) == true)
        #expect(straight(zoneAt: SIMD3(200, 350, 0)) == true)
    }

    @Test func theSideLinesLieBesideTheWalker() {
        let plain = NavigationStraightLine.sides(
            from: .zero, to: SIMD3(100, 0, 0), offset: 18, pull: 9
        )
        #expect(plain.map(\.start) == [SIMD3(9, 18, 0), SIMD3(9, -18, 0)])
        #expect(plain.map(\.end) == [SIMD3(91, 18, 0), SIMD3(91, -18, 0)])
        let short = NavigationStraightLine.sides(
            from: .zero, to: SIMD3(10, 0, 0), offset: 18, pull: 9
        )
        #expect(short.first?.start == SIMD3(4.5, 18, 0))
        #expect(NavigationStraightLine.sides(from: .zero, to: .zero, offset: 18, pull: 9).isEmpty)
    }
}
