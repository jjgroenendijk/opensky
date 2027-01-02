// The contact of a character's capsule with a triangle of a welded mesh.
// See docs/skyrim/formats/nif-collision.md#welding.

import OpenSkyFormatsMesh
import simd

nonisolated extension CapsuleWorldCollider {
    /// How far the nearest point may be from the plane's foot point and still touch the face.
    private static let faceSlack: Float = 1e-3

    static func weldedContact(
        part: BodyCapsule, closest: (segment: SIMD3<Float>, surface: SIMD3<Float>),
        triangle: CollisionTriangle, welding: NIFTriangleWelding
    ) -> CapsuleCollisionContact? {
        let delta = closest.segment - closest.surface
        let distance = simd_length(delta)
        let free = CapsuleCollisionContact(normal: delta / distance, depth: part.radius - distance)
            .touching(closest.surface, triangle: triangle)
        let raw = simd_cross(triangle.second - triangle.first, triangle.third - triangle.first)
        guard
            let face = RagdollMath.unit(raw),
            distance - abs(simd_dot(delta, face)) > faceSlack
        else { return free }
        let touch = EdgeWelding.Touch(
            surface: closest.surface, core: closest.segment, radius: part.radius,
            normal: free.normal, centre: (part.first + part.second) / 2
        )
        switch EdgeWelding.answer(
            to: touch, on: triangle, face: face, welding: welding
        ) {
        case .unchanged: return free
        case .dropped: return nil
        case let .turned(normal, depth):
            guard depth >= -contactTolerance else { return nil }
            return CapsuleCollisionContact(normal: normal, depth: depth)
                .touching(closest.surface, triangle: triangle)
        }
    }
}
