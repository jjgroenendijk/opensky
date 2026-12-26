// The way out of a convex shape for a body whose core is inside it. Its surface triangles
// alone would push the body back in from every side
// (docs/skyrim/physics/character-contacts.md#contact-with-other-moving-bodies).

import simd

nonisolated enum ConvexExit {
    /// A hull thinner than this has no inside.
    private static let leastThickness: Float = 0.01

    /// The contact along the shortest way out, or nil while the core of `part` is outside.
    static func contact(
        of part: BodyCapsule, in mesh: (vertices: [SIMD3<Float>], indices: [UInt32]),
        at transform: float4x4
    ) -> CapsuleCollisionContact? {
        guard !mesh.vertices.isEmpty else { return nil }
        let points = mesh.vertices.map { DynamicCollisionMath.transform($0, by: transform) }
        let middle = points.reduce(.zero, +) / Float(points.count)
        let direction = part.second - part.first
        var inside: ClosedRange<Float> = 0 ... 1
        var best: (normal: SIMD3<Float>, depth: Float)?
        for offset in stride(from: 0, to: mesh.indices.count - mesh.indices.count % 3, by: 3) {
            let corner = points[Int(mesh.indices[offset])]
            let raw = simd_cross(
                points[Int(mesh.indices[offset + 1])] - corner,
                points[Int(mesh.indices[offset + 2])] - corner
            )
            guard simd_length_squared(raw) > Float.ulpOfOne else { continue }
            var normal = simd_normalize(raw)
            let inward = simd_dot(normal, corner - middle)
            guard abs(inward) > leastThickness else { return nil }
            normal = inward < 0 ? -normal : normal
            let start = simd_dot(normal, part.first - corner)
            guard let clipped = clip(inside, start: start, slope: simd_dot(normal, direction))
            else { return nil }
            inside = clipped
            let depth = part.radius - min(start, simd_dot(normal, part.second - corner))
            if depth < best?.depth ?? .infinity {
                best = (normal, depth)
            }
        }
        return best.map { best in
            let deepest = simd_dot(best.normal, part.first) < simd_dot(best.normal, part.second)
                ? part.first : part.second
            return CapsuleCollisionContact(normal: best.normal, depth: best.depth)
                .touching(deepest + best.normal * (best.depth - part.radius))
        }
    }

    /// The part of the core that is also behind one face, or nil when none is.
    private static func clip(
        _ range: ClosedRange<Float>, start: Float, slope: Float
    ) -> ClosedRange<Float>? {
        guard abs(slope) > Float.ulpOfOne else { return start < 0 ? range : nil }
        let crossing = -start / slope
        let lower = slope < 0 ? max(range.lowerBound, crossing) : range.lowerBound
        let upper = slope > 0 ? min(range.upperBound, crossing) : range.upperBound
        return lower < upper ? lower ... upper : nil
    }
}
