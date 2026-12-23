// A walk beside the navmesh, tested with physics rays, and the points where a place beside
// the navmesh joins it. See docs/skyrim/ai/navigation-off-mesh.md#joining-the-navmesh.

import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// Where a ray from the first point to the second first hits something on the path picking
/// layer; nil when nothing is in the way.
public typealias NavigationGroundRay = (_ start: SIMD3<Float>, _ end: SIMD3<Float>)
    -> SIMD3<Float>?

nonisolated enum NavigationGroundWalk {
    /// The level ray lies this far above the ground.
    static let rise: Float = 32
    /// The ray down ends this far below the ground.
    static let fall: Float = 256
    /// The ground at the end lies nearer than this to the goal's height.
    static let tolerance: Float = 64
    static let leastStep: Float = 32

    static func reaches(
        _ goal: SIMD3<Float>, from start: SIMD3<Float>, radius: Float, ray: NavigationGroundRay
    ) -> Bool {
        let offset = SIMD2(goal.x - start.x, goal.y - start.y)
        let length = simd_length(offset)
        let step = max(radius, leastStep)
        let count = max(Int((length / step).rounded(.up)), 1)
        var ground = start
        for index in 1 ... count {
            let share = length > 0 ? min(Float(index) * step / length, 1) : 1
            let place = SIMD2(start.x, start.y) + offset * share
            let raised = SIMD3(place, ground.z + rise)
            guard
                ray(ground + SIMD3(0, 0, rise), raised) == nil,
                let hit = ray(raised, SIMD3(place, ground.z - fall))
            else { return false }
            ground = hit
        }
        return abs(ground.z - goal.z) < tolerance
    }
}

/// A point on an open edge where a place beside the navmesh can join it.
nonisolated struct NavigationEdgePoint: Equatable {
    let triangle: NavigationTriangleID
    /// Moved a little from the edge towards the centre of its triangle.
    let position: SIMD3<Float>
    /// The nearest point on the edge itself.
    let edge: SIMD3<Float>
    /// From the place, seen from above.
    let distance: Float
    /// The edge lies at most a little above the place, and not far below it.
    let hasGoodHeight: Bool

    var projection: NavigationProjection {
        NavigationProjection(triangle: triangle, position: position, distance: distance)
    }

    /// Good heights first, then the nearest.
    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.hasGoodHeight != rhs.hasGoodHeight {
            return lhs.hasGoodHeight
        }
        return lhs.distance != rhs.distance
            ? lhs.distance < rhs.distance : lhs.triangle < rhs.triangle
    }

    /// The place at `point` stands at a height that fits an edge at `edge`.
    static func fits(_ point: SIMD3<Float>, edge: SIMD3<Float>) -> Bool {
        let height = point.z - edge.z
        return height > -NavigationGroundWalk.tolerance
            && height < NavigationPartialPath.heightReach
    }
}

nonisolated extension RuntimeNavigationGraph {
    /// How far the edge search looks, seen from above.
    static let edgeReach: Float = 512
    /// The share of the way from an edge to its triangle's centre.
    static let edgeInset: Float = 0.1
    static let edgePointLimit = 10

    /// The first open-edge points round `point` in the order the game tries them. With
    /// `connectedTo` only the navmeshes that edge links join to that one count.
    func edgePoints(
        round point: SIMD3<Float>, connectedTo start: FormID? = nil
    ) -> [NavigationEdgePoint] {
        let flat = SIMD2(point.x, point.y)
        let home = homeCell(of: point)
        let allowed = start.map(navmeshes(connectedTo:))
        var found: [NavigationEdgePoint] = []
        for mesh in navmeshes.values where mesh.covers(flat, margin: Self.edgeReach) {
            if case .interior = home, mesh.cell != home { continue }
            if let allowed, !allowed.contains(mesh.formID) { continue }
            for edge in mesh.openEdges(withDeleted: true) {
                guard let triangle = mesh.triangle(edge.triangle) else { continue }
                let near = edge.nearestPoint(to: point)
                let position = near + (triangle.centroid - near) * Self.edgeInset
                let distance = simd_distance(SIMD2(position.x, position.y), flat)
                guard distance < Self.edgeReach else { continue }
                found.append(NavigationEdgePoint(
                    triangle: NavigationTriangleID(navmesh: mesh.formID, triangle: edge.triangle),
                    position: position, edge: near, distance: distance,
                    hasGoodHeight: NavigationEdgePoint.fits(point, edge: near)
                ))
            }
        }
        return Array(found.sorted(by: NavigationEdgePoint.precedes).prefix(Self.edgePointLimit))
    }

    /// Where a walk that reached `point` joins the path: once more a tenth of the way to the
    /// triangle's centre.
    func joined(at point: NavigationEdgePoint) -> NavigationProjection {
        let centre = triangle(point.triangle)?.centroid ?? point.position
        return NavigationProjection(
            triangle: point.triangle,
            position: point.position + (centre - point.position) * Self.edgeInset,
            distance: point.distance
        )
    }

    /// The loaded navmeshes that edge links join to `navmesh`, itself included.
    func navmeshes(connectedTo navmesh: FormID) -> Set<FormID> {
        var found: Set<FormID> = [navmesh]
        var open = [navmesh]
        while let next = open.popLast() {
            for link in navmeshes[next.rawValue]?.edgeLinks ?? []
                where isLoaded(link.navmesh) && found.insert(link.navmesh).inserted
            {
                open.append(link.navmesh)
            }
        }
        return found
    }

    /// The point on the triangle that holds `point`; nil beside the navmesh.
    func landing(of point: SIMD3<Float>) -> NavigationProjection? {
        guard let node = triangle(holding: point), let triangle = triangle(node) else { return nil }
        let position = NavigationGeometry.closestPoint(on: triangle, to: point)
        return NavigationProjection(
            triangle: node, position: position, distance: simd_distance(position, point)
        )
    }
}
