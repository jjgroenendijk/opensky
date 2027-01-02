// One-sided welding: how far the normal of a contact on the edge of a mesh triangle may lean,
// so a body does not catch on the edge between two flat triangles.
// See docs/skyrim/formats/nif-collision.md#welding.

import OpenSkyFormatsMesh
import simd

nonisolated enum EdgeWelding: Sendable {
    /// A touch outside the face of a triangle, before its edge is asked.
    struct Touch: Sendable {
        /// The nearest point of the triangle.
        let surface: SIMD3<Float>
        /// The nearest point of the body's core, and its radius.
        let core: SIMD3<Float>
        let radius: Float
        /// From the surface to the core.
        let normal: SIMD3<Float>
        /// The middle of the whole body.
        let centre: SIMD3<Float>
    }

    enum Answer: Equatable, Sendable {
        case unchanged
        case turned(normal: SIMD3<Float>, depth: Float)
        case dropped
    }

    /// The contact as the nearest edge of `triangle` allows it. `face` is the normal of the
    /// triangle by its winding.
    static func answer(
        to touch: Touch, on triangle: CollisionTriangle, face: SIMD3<Float>,
        welding: NIFTriangleWelding
    ) -> Answer {
        let edge = nearestEdge(of: triangle, to: touch.surface)
        guard let limit = welding.angle(ofEdge: edge.number) else { return .unchanged }
        let lean = acosf(min(max(simd_dot(touch.normal, face), -1), 1))
        guard lean > max(limit, 0) + Self.leanSlack else { return .unchanged }
        var normal = face
        if limit > 0, let outward = RagdollMath.unit(simd_cross(edge.along, face)) {
            normal = face * cosf(limit) + outward * sinf(limit)
        }
        guard simd_dot(normal, touch.centre - touch.surface) >= 0 else { return .dropped }
        return .turned(
            normal: normal,
            depth: touch.radius - simd_dot(normal, touch.core - touch.surface)
        )
    }

    /// Radians of rounding that still count as no lean.
    private static let leanSlack: Float = 1e-3

    private static func nearestEdge(
        of triangle: CollisionTriangle, to point: SIMD3<Float>
    ) -> (number: Int, along: SIMD3<Float>) {
        let corners = [triangle.first, triangle.second, triangle.third]
        var best = (number: 0, along: SIMD3<Float>.zero, distance: Float.infinity)
        for number in 0 ..< 3 {
            let ends = (corners[number], corners[(number + 1) % 3])
            let closest = DynamicCollisionMath.closestPoint(onSegment: ends, to: point)
            let distance = simd_distance_squared(closest, point)
            if distance < best.distance {
                best = (number, ends.1 - ends.0, distance)
            }
        }
        return (best.number, best.along)
    }
}
