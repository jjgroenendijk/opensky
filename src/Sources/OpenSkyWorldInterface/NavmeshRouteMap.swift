// The navmesh route map: every navmesh of the load order as one node, its neighbours, and
// the teleport doors it holds. A path plans over it before the triangle search, and it
// reaches navmeshes that are not loaded
// (docs/skyrim/formats/navmesh.md#how-the-game-uses-an-entry).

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
    /// `NVMI` flag 0x40: a navmesh search stops here and joins the precomputed paths.
    public var isRoadMarker = false
    public var island: NavmeshIsland?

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
        isRoadMarker = info.flags.contains(.roadMarker)
        island = info.island
    }
}

/// A teleport door of the route map: where it stands, the door on the other side, and the
/// `XTEL` arrival marker in front of that other door.
nonisolated public struct NavmeshRouteDoor: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let destination: FormID
    public let arrival: SIMD3<Float>?

    public init(position: SIMD3<Float>, destination: FormID, arrival: SIMD3<Float>? = nil) {
        self.position = position
        self.destination = destination
        self.arrival = arrival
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
    /// The `NVPP` paths between road-marker navmeshes.
    public let pathing: NavmeshPreferredPathing
    /// The number of the joined area each navmesh is in. No route runs between two areas.
    public let areas: [FormID: Int]
    private let squares: [GridSquare: [FormID]]
    private let interiors: [FormID: [FormID]]

    public init(
        nodes: [NavmeshRouteNode],
        doors: [FormID: NavmeshRouteDoor],
        pathing: NavmeshPreferredPathing = NavmeshPreferredPathing(paths: [], roadMarkers: [:])
    ) {
        self.nodes = Dictionary(nodes.map { ($0.navmesh, $0) }) { _, last in last }
        self.doors = doors
        self.pathing = pathing
        var holders: [FormID: FormID] = [:]
        var squares: [GridSquare: [FormID]] = [:]
        var interiors: [FormID: [FormID]] = [:]
        for node in nodes.sorted(by: { $0.navmesh.rawValue < $1.navmesh.rawValue }) {
            for door in node.doors where holders[door] == nil {
                holders[door] = node.navmesh
            }
            switch node.location {
            case let .exterior(world, x, y):
                squares[GridSquare(world: world, x: x, y: y), default: []].append(node.navmesh)
            case let .interior(cell):
                interiors[cell, default: []].append(node.navmesh)
            }
        }
        doorNavmeshes = holders
        areas = NavmeshAreas(nodes: self.nodes, doors: doors, holders: holders, pathing: pathing)
            .numbers()
        self.squares = squares
        self.interiors = interiors
    }

    /// The navmeshes a point of `space` may stand on: those of the interior, or of the grid
    /// square that holds it. By FormID, which stands in for the game's own order.
    public func candidates(at point: SIMD3<Float>, in space: NavigationTargetSpace) -> [FormID] {
        switch space {
        case let .interior(cell):
            return interiors[cell] ?? []
        case let .world(world):
            let cell = CellCoordinate(containing: point)
            return squares[GridSquare(world: world, x: cell.x, y: cell.y)] ?? []
        }
    }
}
