// The navmesh route map: every navmesh of the load order as one node, its neighbours, and
// the teleport doors it holds. A path plans over it before the triangle search, and it
// reaches navmeshes that are not loaded (docs/formats/navmesh.md#how-the-game-uses-an-entry).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

/// One navmesh as its `NVMI` entry describes it.
nonisolated public struct NavmeshRouteNode: Equatable, Sendable {
    public var navmesh: FormID
    public var location: NavmeshLocation
    public var centre = SIMD3<Float>.zero
    /// The share of preferred triangles, from 0 to 1.
    public var preferredShare: Float = 0
    public var edgeLinks: [FormID] = []
    public var preferredEdgeLinks: [FormID] = []
    /// Teleport doors reachable from this navmesh.
    public var doors: [FormID] = []

    public init(navmesh: FormID, location: NavmeshLocation) {
        self.navmesh = navmesh
        self.location = location
    }

    public init(info: NavmeshInfo) {
        self.init(navmesh: info.navmesh, location: info.location)
        centre = info.approximateLocation
        preferredShare = info.preferredPercent
        edgeLinks = info.edgeLinks
        preferredEdgeLinks = info.preferredEdgeLinks
        doors = info.doors
    }
}

/// A teleport door of the route map: where it stands, and the door on the other side.
nonisolated public struct NavmeshRouteDoor: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let destination: FormID

    public init(position: SIMD3<Float>, destination: FormID) {
        self.position = position
        self.destination = destination
    }
}

nonisolated public struct NavmeshRouteMap: Sendable {
    private struct GridSquare: Hashable {
        let world: FormID
        let x: Int32
        let y: Int32
    }

    public let nodes: [FormID: NavmeshRouteNode]
    public let doors: [FormID: NavmeshRouteDoor]
    /// The navmesh whose door list holds each door.
    public let doorNavmeshes: [FormID: FormID]
    private let squares: [GridSquare: [FormID]]

    public init(nodes: [NavmeshRouteNode], doors: [FormID: NavmeshRouteDoor]) {
        self.nodes = Dictionary(nodes.map { ($0.navmesh, $0) }) { _, last in last }
        self.doors = doors
        var holders: [FormID: FormID] = [:]
        var squares: [GridSquare: [FormID]] = [:]
        for node in nodes.sorted(by: { $0.navmesh.rawValue < $1.navmesh.rawValue }) {
            for door in node.doors where holders[door] == nil {
                holders[door] = node.navmesh
            }
            if case let .exterior(world, x, y) = node.location {
                squares[GridSquare(world: world, x: x, y: y), default: []].append(node.navmesh)
            }
        }
        doorNavmeshes = holders
        self.squares = squares
    }

    /// The navmesh of `world` whose centre lies nearest `point`, among those of the grid
    /// square that holds it. Nil when the square has none.
    public func navmesh(at point: SIMD3<Float>, world: FormID) -> FormID? {
        let cell = CellCoordinate(containing: point)
        let square = GridSquare(world: world, x: cell.x, y: cell.y)
        return squares[square]?.min { first, second in
            let one = nodes[first].map { simd_distance_squared($0.centre, point) } ?? .infinity
            let two = nodes[second].map { simd_distance_squared($0.centre, point) } ?? .infinity
            return one < two
        }
    }
}
