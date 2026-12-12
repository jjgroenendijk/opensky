// The search over whole navmeshes: link costs, doors, and the navmesh a goal stands on.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyNavigation
import OpenSkyWorldInterface
import simd
import Testing

struct NavmeshRouteSearchTests {
    private static let world = FormID(0x3C)

    private static func node(
        _ id: UInt32, at centre: SIMD3<Float>, edit: (inout NavmeshRouteNode) -> Void = { _ in }
    ) -> NavmeshRouteNode {
        let cell = CellCoordinate(containing: centre)
        var node = NavmeshRouteNode(
            navmesh: FormID(id), location: .exterior(world: world, x: cell.x, y: cell.y)
        )
        node.centre = centre
        edit(&node)
        return node
    }

    private static func end(_ id: UInt32, _ map: NavmeshRouteMap) -> NavigationRouteEnd {
        NavigationRouteEnd(navmesh: FormID(id), point: map.nodes[FormID(id)]?.centre ?? .zero)
    }

    /// A plain link costs 3 times its length, a preferred one 1 time: the plain way is
    /// 6,000 long in cost, the preferred one about 2,828.
    @Test func aPreferredLinkCostsAThirdOfAPlainOne() {
        let map = NavmeshRouteMap(nodes: [
            Self.node(0xA, at: SIMD3(0, 0, 0)) {
                $0.edgeLinks = [FormID(0xB)]
                $0.preferredEdgeLinks = [FormID(0xC)]
            },
            Self.node(0xB, at: SIMD3(1000, 0, 0)) { $0.edgeLinks = [FormID(0xD)] },
            Self.node(0xC, at: SIMD3(1000, 1000, 0)) { $0.preferredEdgeLinks = [FormID(0xD)] },
            Self.node(0xD, at: SIMD3(2000, 0, 0))
        ], doors: [:])
        let route = map.route(from: Self.end(0xA, map), to: Self.end(0xD, map))
        #expect(route?.map(\.navmesh.rawValue) == [0xA, 0xC, 0xD])
        #expect(map.route(from: Self.end(0xD, map), to: Self.end(0xA, map)) == nil)
        #expect(map.route(from: Self.end(0xA, map), to: Self.end(0xE, map)) == nil)
    }

    @Test func aDoorLeadsToTheNavmeshThatHoldsItsPartner() {
        var inside = Self.node(0xB, at: SIMD3(0, 0, 0)) { $0.doors = [FormID(0x11)] }
        inside.location = .interior(cell: FormID(0x99))
        let map = NavmeshRouteMap(nodes: [
            Self.node(0xA, at: SIMD3(0, 0, 0)) { $0.doors = [FormID(0x10)] }, inside
        ], doors: [
            FormID(0x10): NavmeshRouteDoor(position: SIMD3(10, 0, 0), destination: FormID(0x11)),
            FormID(0x11): NavmeshRouteDoor(position: SIMD3(50, 0, 0), destination: FormID(0x10))
        ])
        let route = map.route(from: Self.end(0xA, map), to: Self.end(0xB, map))
        #expect(route == [
            NavigationRouteStep(navmesh: FormID(0xA)),
            NavigationRouteStep(navmesh: FormID(0xB), door: FormID(0x10))
        ])
        #expect(map.farSide(of: FormID(0x10))?.navmesh == FormID(0xB))
        #expect(map.route(
            from: Self.end(0xA, map), to: Self.end(0xB, map), refused: [FormID(0x10)]
        ) == nil)
    }

    @Test func theGoalNavmeshHasTheNearestCentreInTheGoalSquare() {
        let map = NavmeshRouteMap(nodes: [
            Self.node(0xA, at: SIMD3(4200, 100, 0)),
            Self.node(0xB, at: SIMD3(7000, 100, 0)),
            Self.node(0xC, at: SIMD3(100, 100, 0))
        ], doors: [:])
        #expect(map.navmesh(at: SIMD3(6500, 50, 0), world: Self.world) == FormID(0xB))
        #expect(map.navmesh(at: SIMD3(4100, 50, 0), world: Self.world) == FormID(0xA))
        #expect(map.navmesh(at: SIMD3(6500, 50, 0), world: FormID(0x3D)) == nil)
    }

    /// A door often stands in a wall, so a walker uses it from the marker in front of it,
    /// which the far door's `XTEL` names, and lands on the marker its own `XTEL` names.
    @Test func aWalkerUsesADoorFromTheMarkerInFrontOfIt() {
        var inside = Self.node(0xB, at: SIMD3(0, 0, 0)) { $0.doors = [FormID(0x11)] }
        inside.location = .interior(cell: FormID(0x99))
        let map = NavmeshRouteMap(nodes: [
            Self.node(0xA, at: SIMD3(0, 0, 0)) { $0.doors = [FormID(0x10)] }, inside
        ], doors: [
            FormID(0x10): NavmeshRouteDoor(
                position: SIMD3(10, 0, 0), destination: FormID(0x11), arrival: SIMD3(60, 0, 0)
            ),
            FormID(0x11): NavmeshRouteDoor(
                position: SIMD3(50, 0, 0), destination: FormID(0x10), arrival: SIMD3(0, 0, 0)
            )
        ])
        #expect(map.nearPoint(of: FormID(0x10)) == SIMD3(0, 0, 0))
        #expect(map.farSide(of: FormID(0x10))?.position == SIMD3(60, 0, 0))
        #expect(map.nearPoint(of: FormID(0x12)) == nil)
    }
}
