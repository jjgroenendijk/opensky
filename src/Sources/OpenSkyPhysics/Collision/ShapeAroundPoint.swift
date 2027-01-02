// A solid that holds the camera point, as the use key's pick treats it
// (docs/skyrim/world/activation-pick.md#a-shape-around-the-start-point).

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

nonisolated extension StaticCollisionShape {
    /// Whether `point` lies inside this box, sphere, or convex hull. A triangle mesh has no inside.
    public func holds(_ point: SIMD3<Float>) -> Bool {
        guard
            simd_clamp(point, bounds.min, bounds.max) == point, let local = localPoint(point)
        else { return false }
        return switch geometry {
        case let .box(halfExtents): simd_reduce_min(simd_abs(halfExtents) - simd_abs(local)) >= 0
        case let .sphere(radius): simd_length(local) <= radius
        case let .convexVertices(vertices, indices):
            Self.hull(vertices, indices, holds: local)
        case .triangleSoup, .capsule: false
        }
    }

    /// Where the pick's sphere meets this shape when its centre starts inside: the nearest point
    /// of the surface of a box or a sphere. Nil for a hull, which it does not meet.
    public func surfacePoint(around point: SIMD3<Float>) -> SIMD3<Float>? {
        guard let local = localPoint(point) else { return nil }
        let surface: SIMD3<Float>? = switch geometry {
        case let .box(halfExtents): Self.nearestFace(of: simd_abs(halfExtents), to: local)
        // At the exact centre every direction is equally near.
        case let .sphere(radius):
            simd_length(local) > 0 ? simd_normalize(local) * radius : SIMD3(0, 0, radius)
        case .triangleSoup, .convexVertices, .capsule: nil
        }
        return surface.map { DynamicCollisionMath.transform($0, by: transform) }
    }

    private func localPoint(_ point: SIMD3<Float>) -> SIMD3<Float>? {
        let determinant = simd_determinant(transform)
        guard determinant.isFinite, abs(determinant) > Float.ulpOfOne else { return nil }
        return DynamicCollisionMath.transform(point, by: transform.inverse)
    }

    private static func nearestFace(
        of half: SIMD3<Float>, to point: SIMD3<Float>
    ) -> SIMD3<Float> {
        let gap = half - simd_abs(point)
        let axis = gap.x <= gap.y && gap.x <= gap.z ? 0 : (gap.y <= gap.z ? 1 : 2)
        var surface = point
        surface[axis] = point[axis] < 0 ? -half[axis] : half[axis]
        return surface
    }

    /// Every face has the point on the side of the hull's centre. A flat hull holds nothing.
    private static func hull(
        _ vertices: [SIMD3<Float>], _ indices: [UInt32], holds point: SIMD3<Float>
    ) -> Bool {
        let centre = vertices.reduce(.zero, +) / Float(max(vertices.count, 1))
        var hasFace = false
        for offset in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let corners = (0 ..< 3).map { Int(indices[offset + $0]) }
            guard corners.allSatisfy(vertices.indices.contains) else { continue }
            let corner = vertices[corners[0]]
            let cross = simd_cross(vertices[corners[1]] - corner, vertices[corners[2]] - corner)
            guard simd_length(cross) > Float.ulpOfOne else { continue }
            let normal = simd_normalize(cross)
            let inner = simd_dot(normal, centre - corner)
            guard
                abs(inner) > flatHullDepth,
                simd_dot(normal, point - corner) * inner >= 0 else { return false }
            hasFace = true
        }
        return hasFace
    }

    /// Less depth than this is rounding of the vertices, and not a solid.
    private static let flatHullDepth: Float = 1e-3
}
