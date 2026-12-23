// The direction a placed shape's surface faces at a point on it.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

/// A point on a surface and the unit direction that the surface faces there.
nonisolated public struct SurfaceHit: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let normal: SIMD3<Float>

    public init(position: SIMD3<Float>, normal: SIMD3<Float>) {
        self.position = position
        self.normal = normal
    }

    /// Record angles that lay an ash pile on this ground. It faces west, or north on a slope
    /// that leans mostly east or west, or down a very steep slope
    /// (docs/skyrim/scripting/papyrus-activation.md).
    public var ashPileRotation: SIMD3<Float> {
        let size = simd_abs(normal)
        let heading: Float = if size.x <= size.y, size.x <= size.z {
            -.pi / 2
        } else if size.y <= size.x, size.y <= size.z {
            atan2f(-normal.x * normal.y, normal.z)
        } else {
            atan2f(normal.x * normal.z, normal.y)
        }
        return SIMD3(
            atan2f(normal.y, normal.z), -asinf(simd_clamp(normal.x, -1, 1)), heading
        )
    }
}

nonisolated extension StaticCollisionShape {
    /// The unit normal at `point`, on the side a ray along `direction` comes from. Nil for a
    /// mesh without a flat triangle or a flat transform.
    public func surfaceNormal(
        at point: SIMD3<Float>, facing direction: SIMD3<Float>
    ) -> SIMD3<Float>? {
        let determinant = simd_determinant(transform)
        guard determinant.isFinite, abs(determinant) > Float.ulpOfOne else { return nil }
        let inverse = transform.inverse
        let local = DynamicCollisionMath.transform(point, by: inverse)
        guard let normal = Self.normal(of: geometry, at: local) else { return nil }
        let turned = inverse.transpose * SIMD4(normal, 0)
        let world = SIMD3(turned.x, turned.y, turned.z)
        guard simd_length_squared(world) > 0 else { return nil }
        let unit = simd_normalize(world)
        return simd_dot(unit, direction) > 0 ? -unit : unit
    }

    private static func normal(
        of geometry: NIFCollisionGeometry, at point: SIMD3<Float>
    ) -> SIMD3<Float>? {
        switch geometry {
        case let .triangleSoup(vertices, indices), let .convexVertices(vertices, indices):
            normal(vertices: vertices, indices: indices, at: point)
        case let .box(halfExtents):
            normal(ofBox: halfExtents, at: point)
        case .sphere:
            point
        case let .capsule(first, second, _):
            point - DynamicCollisionMath.closestPoint(onSegment: (first, second), to: point)
        }
    }

    private static func normal(
        ofBox halfExtents: SIMD3<Float>, at point: SIMD3<Float>
    ) -> SIMD3<Float> {
        let gaps = simd_abs(simd_abs(point) - halfExtents)
        var normal = SIMD3<Float>.zero
        let axis = (0 ..< 3).min { gaps[$0] < gaps[$1] } ?? 2
        normal[axis] = point[axis] < 0 ? -1 : 1
        return normal
    }

    /// The normal of the triangle nearest to `point`.
    private static func normal(
        vertices: [SIMD3<Float>], indices: [UInt32], at point: SIMD3<Float>
    ) -> SIMD3<Float>? {
        var best: (distance: Float, normal: SIMD3<Float>)?
        for offset in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let corners = (0 ..< 3).map { Int(indices[offset + $0]) }
            guard corners.allSatisfy(vertices.indices.contains) else { continue }
            let triangle = CollisionTriangle(
                first: vertices[corners[0]], second: vertices[corners[1]],
                third: vertices[corners[2]]
            )
            let normal = simd_cross(
                triangle.second - triangle.first, triangle.third - triangle.first
            )
            let distance = simd_distance(
                CapsuleWorldCollider.closestPoint(on: triangle, to: point), point
            )
            if simd_length_squared(normal) > 0, distance < best?.distance ?? .infinity {
                best = (distance, normal)
            }
        }
        return best?.normal
    }
}
