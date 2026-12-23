// The navmesh a route starts or ends on. A loaded cell answers with its triangles, any other
// cell with the island data of its navmeshes
// (docs/skyrim/formats/navmesh.md#the-navmesh-of-a-routes-end).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated extension NavmeshRouteMap {
    /// The navmesh of `point`. `loaded` picks among the candidates by their triangles, and
    /// answers nil while their cell is not loaded.
    public func navmesh(
        at point: SIMD3<Float>, in space: NavigationTargetSpace,
        loaded: (_ candidates: [FormID], _ point: SIMD3<Float>) -> FormID?
    ) -> FormID? {
        let candidates = candidates(at: point, in: space)
        guard candidates.count > 1 else { return candidates.first }
        return loaded(candidates, point) ?? unloadedNavmesh(among: candidates, at: point)
    }

    private func unloadedNavmesh(among candidates: [FormID], at point: SIMD3<Float>) -> FormID? {
        let nodes = candidates.compactMap { nodes[$0] }
        if let holder = nodes.first(where: { $0.island?.holds(point) == true }) {
            return holder.navmesh
        }
        var nearest: (navmesh: FormID, distance: Float)?
        for node in nodes {
            guard
                let distance = node.island?.distance(to: point), distance < NavmeshIsland.reach,
                distance < nearest?.distance ?? .infinity
            else { continue }
            nearest = (node.navmesh, distance)
        }
        return nearest?.navmesh ?? nodes.last { $0.island == nil && $0.leadsOn }?.navmesh
    }
}

nonisolated extension NavmeshRouteNode {
    var leadsOn: Bool {
        !doors.isEmpty || !edgeLinks.isEmpty || !preferredEdgeLinks.isEmpty
    }
}

nonisolated extension NavmeshIsland {
    /// How far above or below an island a point may lie and still count as on it.
    static let heightMargin: Float = 180
    /// A point this far from every island is on none of them.
    static let reach: Float = 128

    func holds(_ point: SIMD3<Float>) -> Bool {
        guard
            point.x >= minimum.x, point.x <= maximum.x,
            point.y >= minimum.y, point.y <= maximum.y,
            point.z >= minimum.z - Self.heightMargin, point.z <= maximum.z + Self.heightMargin
        else { return false }
        guard !triangles.isEmpty else { return true }
        let flat = SIMD2(point.x, point.y)
        return triangles.contains { corners in
            let triangle = NavigationTriangleVertices(corners)
            guard triangle.holds(flat), let height = triangle.height(at: flat) else { return false }
            return abs(height - point.z) <= Self.heightMargin
        }
    }

    /// To the nearest triangle, or to the box of an island without one.
    func distance(to point: SIMD3<Float>) -> Float {
        guard !triangles.isEmpty else {
            return simd_distance(simd_clamp(point, minimum, maximum), point)
        }
        return triangles.reduce(.infinity) { nearest, corners in
            let triangle = CollisionTriangle(
                first: corners[0], second: corners[1], third: corners[2]
            )
            return min(
                nearest,
                simd_distance(CapsuleWorldCollider.closestPoint(on: triangle, to: point), point)
            )
        }
    }
}

nonisolated extension NavigationTriangleVertices {
    init(_ corners: [SIMD3<Float>]) {
        self.init(first: corners[0], second: corners[1], third: corners[2])
    }

    /// The height of the triangle's plane; nil for a triangle seen edge-on from above.
    func height(at point: SIMD2<Float>) -> Float? {
        let normal = simd_cross(second - first, third - first)
        guard abs(normal.z) > NavigationGeometry.epsilon else { return nil }
        let offset = point - SIMD2(first.x, first.y)
        return first.z - (normal.x * offset.x + normal.y * offset.y) / normal.z
    }
}

nonisolated extension RuntimeNavigationGraph {
    /// Height counts more than width, and more still below a triangle's centre.
    private static let heightWeights = (above: Float(5), below: Float(10))

    /// The candidate whose triangle holds the point, else the one with the nearest triangle
    /// centre; nil when none of them is loaded.
    public func loadedNavmesh(among candidates: [FormID], at point: SIMD3<Float>) -> FormID? {
        let meshes = candidates.compactMap { navmeshes[$0.rawValue] }
        if let holder = triangle(holding: point, in: meshes) {
            return holder.navmesh
        }
        var nearest: (navmesh: FormID, measure: Float)?
        for mesh in meshes {
            for triangle in mesh.triangles {
                let offset = point - triangle.centroid
                let weight = offset.z >= 0 ? Self.heightWeights.above : Self.heightWeights.below
                let measure = offset.x * offset.x + offset.y * offset.y
                    + weight * offset.z * offset.z
                if measure < nearest?.measure ?? .infinity {
                    nearest = (mesh.formID, measure)
                }
            }
        }
        return nearest?.navmesh
    }
}
