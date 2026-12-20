// Shadows of the shadow-casting lights: which lights get views, and the six cube face views. The
// scene shader repeats the face rule. See docs/skyrim/rendering/shadows.md.

import Foundation
public import simd

nonisolated public enum PointShadowMath {
    /// The game draws only a few shadow lights at once; 4 is OpenSky's value.
    public static let lightLimit = 4
    public static let faceCount = 6
    /// One cube face edge in texels.
    public static let resolution = 512
    /// World units; a caster closer to the light than this casts nothing.
    public static let nearPlane: Float = 8
    /// The receiver moves this far along its normal before the test, against acne.
    public static let receiverOffset: Float = 2

    /// +X, -X, +Y, -Y with Z up, then +Z, -Z with Y up.
    static let faces: [(forward: SIMD3<Float>, up: SIMD3<Float>)] = [
        (SIMD3(1, 0, 0), SIMD3(0, 0, 1)), (SIMD3(-1, 0, 0), SIMD3(0, 0, 1)),
        (SIMD3(0, 1, 0), SIMD3(0, 0, 1)), (SIMD3(0, -1, 0), SIMD3(0, 0, 1)),
        (SIMD3(0, 0, 1), SIMD3(0, 1, 0)), (SIMD3(0, 0, -1), SIMD3(0, 1, 0))
    ]

    /// The face whose axis is the largest component of `offset`, from the light.
    static func face(of offset: SIMD3<Float>) -> Int {
        let axis = abs(offset)
        if axis.x >= axis.y, axis.x >= axis.z {
            return offset.x > 0 ? 0 : 1
        }
        if axis.y >= axis.z {
            return offset.y > 0 ? 2 : 3
        }
        return offset.z > 0 ? 4 : 5
    }

    /// World to clip for one 90-degree face; depth runs 0 at the near plane to 1 at the far one.
    public static func viewProjection(light: SIMD3<Float>, face: Int, radius: Float) -> float4x4 {
        let (forward, up) = faces[min(max(face, 0), faceCount - 1)]
        let right = simd_cross(forward, up)
        let view = float4x4(rows: [
            SIMD4(right, -simd_dot(right, light)),
            SIMD4(up, -simd_dot(up, light)),
            SIMD4(-forward, simd_dot(forward, light)),
            SIMD4(0, 0, 0, 1)
        ])
        let near = nearPlane
        let far = farPlane(radius: radius)
        let projection = float4x4(rows: [
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, far / (near - far), near * far / (near - far)),
            SIMD4(0, 0, -1, 0)
        ])
        return projection * view
    }

    /// A perspective view needs a near plane above 0, so a stored near clip of 0 or less uses
    /// this; OpenSky's value.
    public static let smallestSpotNear: Float = 0.01

    /// The near plane a spot view uses for the record's `nearClip`.
    public static func spotNear(_ nearClip: Float) -> Float {
        nearClip.isFinite ? max(nearClip, smallestSpotNear) : smallestSpotNear
    }

    /// The far plane a light of `radius` draws to; the shader reads the same value.
    public static func farPlane(radius: Float, near: Float = nearPlane) -> Float {
        let least = near + PointShadowShape.smallestFar
        return radius.isFinite ? max(radius, least, nearPlane * 2) : max(least, nearPlane * 2)
    }

    /// The shadow distance settings, outdoors and indoors.
    public static let outdoorShadowDistance: Float = 8000
    public static let interiorShadowDistance: Float = 3000

    /// The share of a shadow light kept at `distance` from the camera: `1 - (d / D)^16`. A
    /// `shadowDistance` of 0 or less never fades.
    public static func fade(distance: Float, shadowDistance: Float) -> Float {
        guard shadowDistance > 0 else { return 1 }
        return 1 - pow(min(max(distance / shadowDistance, 0), 1), 16)
    }

    /// Up to `limit` light indices, nearest to the viewer first. A light whose sphere holds the
    /// viewer counts as distance 0. A light casts only when `sees` takes its sphere and
    /// `distance^2 - radius^2` is below `shadowDistance^2`; Never Fades skips the second test.
    public static func pick(
        _ lights: [PointShadowCandidate],
        viewer: SIMD3<Float>,
        limit: Int = lightLimit,
        shadowDistance: Float = outdoorShadowDistance,
        sees: (PointShadowCandidate) -> Bool = { _ in true }
    ) -> [Int] {
        let cast = lights.filter { light in
            let squared = simd_distance_squared(light.position, viewer) - light.radius * light
                .radius
            return sees(light) && (light.neverFades || squared < shadowDistance * shadowDistance)
        }
        let reached: [(index: Int, gap: Float)] = cast.map { light in
            let gap: Float = simd_distance(light.position, viewer) - light.radius
            return (index: light.index, gap: max(0, gap))
        }
        let ordered = reached.sorted { lhs, rhs in
            lhs.gap == rhs.gap ? lhs.index < rhs.index : lhs.gap < rhs.gap
        }
        return ordered.prefix(max(limit, 0)).map(\.index)
    }
}

/// A shadow-casting point light: its index in the scene's list and its sphere.
nonisolated public struct PointShadowCandidate: Equatable, Sendable {
    public let index: Int
    public let position: SIMD3<Float>
    public let radius: Float
    public let neverFades: Bool

    public init(index: Int, position: SIMD3<Float>, radius: Float, neverFades: Bool = false) {
        self.index = index
        self.position = position
        self.radius = radius
        self.neverFades = neverFades
    }
}
