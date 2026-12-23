// A character capsule against a hull or a triangle mesh of a trigger volume. A hull is
// solid; a triangle mesh is only its surface (docs/skyrim/physics/trigger-volumes.md).

import simd

nonisolated extension TriggerCapsuleQuery {
    typealias MeshShape = (vertices: [SIMD3<Float>], indices: [UInt32])

    func meetsHull(_ hull: MeshShape, transform: float4x4, reach: Float) -> Bool {
        let triangles = Self.triangles(of: hull, transform: transform)
        return meetsSurface(triangles, reach: reach) || Self.isInside(segment.first, triangles)
    }

    func meetsSurface(_ mesh: MeshShape, transform: float4x4, reach: Float) -> Bool {
        meetsSurface(Self.triangles(of: mesh, transform: transform), reach: reach)
    }

    private func meetsSurface(_ triangles: [CollisionTriangle], reach: Float) -> Bool {
        triangles.contains { triangle in
            let closest = CapsuleWorldCollider.closestSegmentTriangle(segment, triangle)
            return simd_distance(closest.segment, closest.surface) <= reach
        }
    }

    private static func triangles(of mesh: MeshShape, transform: float4x4) -> [CollisionTriangle] {
        let corners = mesh.vertices.map { DynamicCollisionMath.transform($0, by: transform) }
        let indices = mesh.indices.map(Int.init)
        return stride(from: 0, to: indices.count - indices.count % 3, by: 3).compactMap {
            let corner = indices[$0 ..< $0 + 3]
            guard corner.allSatisfy(corners.indices.contains) else { return nil }
            return CollisionTriangle(
                first: corners[indices[$0]],
                second: corners[indices[$0 + 1]],
                third: corners[indices[$0 + 2]]
            )
        }
    }

    /// Whether `point` lies on the inner side of every face. The hull's middle says which
    /// side that is, so the winding of a face does not count. A flat hull has no inside.
    private static func isInside(_ point: SIMD3<Float>, _ faces: [CollisionTriangle]) -> Bool {
        guard !faces.isEmpty else { return false }
        let middle = faces.reduce(SIMD3<Float>()) { $0 + $1.first + $1.second + $1.third }
            / Float(3 * faces.count)
        return faces.allSatisfy { face in
            let normal = simd_cross(face.second - face.first, face.third - face.first)
            let area = simd_length(normal)
            guard area > Float.ulpOfOne else { return true }
            let inner = simd_dot(normal, middle - face.first)
            return abs(inner) > area * 0.001 && simd_dot(normal, point - face.first) * inner >= 0
        }
    }
}
