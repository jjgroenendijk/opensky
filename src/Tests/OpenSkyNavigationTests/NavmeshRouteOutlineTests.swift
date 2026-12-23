// The path of an unloaded actor over whole navmeshes: centres, load doors, and no route.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyWorldInterface
import Testing

struct NavmeshRouteOutlineTests {
    private static let world = NavmeshLocation.exterior(world: FormID(0x3C), x: 0, y: 0)
    private static let house = NavmeshLocation.interior(cell: FormID(0x900))
    private static let front = FormID(0xD1)
    private static let inner = FormID(0xD2)

    /// Two fields, a house behind a door of the second, and an island that nothing joins.
    private static let map: NavmeshRouteMap = {
        func node(
            _ id: UInt32, _ location: NavmeshLocation, _ x: Float, links: [UInt32] = [],
            doors: [FormID] = []
        ) -> NavmeshRouteNode {
            var node = NavmeshRouteNode(navmesh: FormID(id), location: location)
            node.centre = SIMD3(x, 0, 0)
            node.edgeLinks = links.map { FormID($0) }
            node.doors = doors
            return node
        }
        return NavmeshRouteMap(nodes: [
            node(0xA, world, 0, links: [0xB]),
            node(0xB, world, 1000, links: [0xA], doors: [front]),
            node(0xC, house, 50, doors: [inner]),
            node(0xE, world, 9000)
        ], doors: [
            front: NavmeshRouteDoor(
                position: SIMD3(1500, 0, 0), destination: inner, arrival: SIMD3(10, 0, 0)
            ),
            inner: NavmeshRouteDoor(
                position: SIMD3(0, 0, 0), destination: front, arrival: SIMD3(1450, 0, 0)
            )
        ])
    }()

    private static func outline(
        from start: UInt32, to goal: UInt32, passes: (FormID) -> Bool = { _ in true }
    ) -> [NavmeshOutlinePoint]? {
        map.outline(
            from: NavigationRouteEnd(navmesh: FormID(start), point: SIMD3(-10, 0, 0)),
            to: NavigationRouteEnd(navmesh: FormID(goal), point: SIMD3(90, 5, 0)),
            passes: passes
        )
    }

    @Test func aRouteRunsOverCentresAndThroughTheDoorPoints() {
        #expect(Self.outline(from: 0xA, to: 0xC) == [
            NavmeshOutlinePoint(point: SIMD3(1000, 0, 0), location: Self.world),
            NavmeshOutlinePoint(point: SIMD3(1450, 0, 0), location: Self.world),
            NavmeshOutlinePoint(point: SIMD3(10, 0, 0), location: Self.house, isArrival: true),
            NavmeshOutlinePoint(point: SIMD3(90, 5, 0), location: Self.house)
        ])
        #expect(Self.outline(from: 0xC, to: 0xA)?.map(\.isArrival) == [false, true, false, false])
        #expect(Self.outline(from: 0xC, to: 0xC)?.map(\.point) == [SIMD3(90, 5, 0)])
    }

    @Test func aLockedHouseOrAnIslandHasNoRoute() {
        var asked: [FormID] = []
        #expect(Self.outline(from: 0xA, to: 0xC) { door in
            asked.append(door)
            return door != Self.front
        } == nil)
        #expect(asked == [Self.front], "no search over the world outside")
        #expect(Self.outline(from: 0xA, to: 0xE) == nil)
        #expect(Self.outline(from: 0xA, to: 0xF) == nil)
        #expect(Self.map.areas[FormID(0xA)] == Self.map.areas[FormID(0xC)])
        #expect(Self.map.areas[FormID(0xA)] != Self.map.areas[FormID(0xE)])
    }
}
