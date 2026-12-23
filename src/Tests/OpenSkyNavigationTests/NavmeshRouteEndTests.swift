// Which navmesh the end of a route stands on, in a cell that is not loaded.
// Rules: docs/skyrim/formats/navmesh.md#the-navmesh-of-a-routes-end.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyWorldInterface
import simd
import Testing

struct NavmeshRouteEndTests {
    private static let cell = FormID(0x99)

    private static func node(
        _ id: UInt32, island: NavmeshIsland? = nil, neighbours: [UInt32] = []
    ) -> NavmeshRouteNode {
        var node = NavmeshRouteNode(navmesh: FormID(id), location: .interior(cell: cell))
        node.island = island
        node.edgeLinks = neighbours.map { FormID($0) }
        return node
    }

    private static func box(_ x: Float, triangle: Bool = false) -> NavmeshIsland {
        let corner = SIMD3(x, 0, 0)
        return NavmeshIsland(
            minimum: corner, maximum: corner + SIMD3(100, 100, 0),
            triangles: triangle
                ? [[corner, corner + SIMD3(100, 0, 0), corner + SIMD3(0, 100, 0)]] : []
        )
    }

    private static func pick(_ nodes: [NavmeshRouteNode], at point: SIMD3<Float>) -> UInt32? {
        NavmeshRouteMap(nodes: nodes, doors: [:])
            .navmesh(at: point, in: .interior(cell)) { _, _ in nil }?.rawValue
    }

    @Test func aSingleCandidateNeedsNoTest() {
        let far = SIMD3<Float>(9000, 0, 0)
        #expect(Self.pick([Self.node(0xA)], at: far) == 0xA)
        #expect(Self.pick([], at: far) == nil)
    }

    @Test func theIslandThatHoldsThePointWins() {
        let nodes = [
            Self.node(0xA, island: Self.box(0)), Self.node(0xB, island: Self.box(50)),
            Self.node(0xC, island: Self.box(200))
        ]
        #expect(Self.pick(nodes, at: SIMD3(75, 50, 180)) == 0xA, "the first of two")
        #expect(Self.pick(nodes, at: SIMD3(120, 50, -180)) == 0xB)
        #expect(Self.pick(nodes, at: SIMD3(250, 50, 181)) == nil, "too high to be near one")
    }

    /// The point is in the box of 0xA but beside its only triangle, and on 0xB.
    @Test func anIslandWithTrianglesHoldsOnlyWhatIsOnThem() {
        let nodes = [
            Self.node(0xA, island: Self.box(0, triangle: true)),
            Self.node(0xB, island: Self.box(0))
        ]
        #expect(Self.pick(nodes, at: SIMD3(90, 90, 0)) == 0xB)
        #expect(Self.pick(nodes, at: SIMD3(20, 20, 100)) == 0xA)
    }

    @Test func thenTheNearestIslandInReachThenAnEntryWithoutOne() {
        let nodes = [
            Self.node(0xA, island: Self.box(0, triangle: true)),
            Self.node(0xB, island: Self.box(300)),
            Self.node(0xC, neighbours: [0xA]), Self.node(0xD, neighbours: [0xB]), Self.node(0xE)
        ]
        #expect(Self.pick(nodes, at: SIMD3(180, 0, 0)) == 0xA)
        #expect(Self.pick(nodes, at: SIMD3(210, 0, 0)) == 0xB)
        #expect(Self.pick(nodes, at: SIMD3(600, 0, 0)) == 0xD, "the last that leads on")
        #expect(Self.pick(Array(nodes.prefix(2)), at: SIMD3(600, 0, 0)) == nil)
    }
}
