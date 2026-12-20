// The open edges of the loaded navmeshes: triangle edges with no neighbour and no link to
// another navmesh, which a walker's velocity-obstacle steering must not cross.
// See docs/skyrim/ai/velocity-obstacles.md.

import OpenSkyFormatsESM
import simd

nonisolated extension RuntimeNavigationGraph {
    /// How far above or below the point a triangle may lie and still count.
    public static let openEdgeHeightReach: Float = 128

    /// Each open edge within `radius` of `point` on the ground plane, as start and end.
    public func openEdges(
        near point: SIMD3<Float>, within radius: Float
    ) -> [(start: SIMD2<Float>, end: SIMD2<Float>)] {
        let flat = SIMD2(point.x, point.y)
        var found: [(start: SIMD2<Float>, end: SIMD2<Float>)] = []
        for formID in navmeshes.keys.sorted() {
            guard let mesh = navmeshes[formID], mesh.covers(flat, margin: radius) else { continue }
            for triangle in mesh.triangles where !triangle.flags.contains(.deleted) {
                let corners = [
                    triangle.vertices.first,
                    triangle.vertices.second,
                    triangle.vertices.third
                ]
                guard
                    corners.contains(where: { abs($0.z - point.z) <= Self.openEdgeHeightReach })
                else { continue }
                for side in 0 ..< 3 where Self.isOpen(side, of: triangle) {
                    let start = SIMD2(corners[side].x, corners[side].y)
                    let end = SIMD2(corners[(side + 1) % 3].x, corners[(side + 1) % 3].y)
                    if Self.distance(from: flat, toSegment: (start, end)) <= radius {
                        found.append((start, end))
                    }
                }
            }
        }
        return found
    }

    /// An edge borders nothing and links to no other navmesh.
    static func isOpen(_ side: Int, of triangle: RuntimeNavigationTriangle) -> Bool {
        let links: [NavmeshGeometry.TriangleFlags] = [.edge01Link, .edge12Link, .edge20Link]
        return triangle.neighbors[side] < 0 && !triangle.flags.contains(links[side])
    }

    static func distance(
        from point: SIMD2<Float>, toSegment segment: (SIMD2<Float>, SIMD2<Float>)
    ) -> Float {
        let along = segment.1 - segment.0
        let length = simd_length_squared(along)
        let fraction = length > 0
            ? min(max(simd_dot(point - segment.0, along) / length, 0), 1) : 0
        return simd_distance(point, segment.0 + along * fraction)
    }
}

nonisolated extension RuntimeNavigationMesh {
    /// The point lies within the mesh's flat bounds grown by `margin`.
    func covers(_ point: SIMD2<Float>, margin: Float) -> Bool {
        all(point .>= flatBounds.minimum - margin) && all(point .<= flatBounds.maximum + margin)
    }
}
