// Shadows of the shadow-casting lights: which lights get views, how they fade, and the planes of a
// spot view. See docs/skyrim/rendering/shadows.md.

import Foundation
import simd

nonisolated public enum PointShadowMath {
    /// The game draws only a few shadow lights at once; 4 is OpenSky's value.
    public static let lightLimit = 4
    /// A spot's receiver moves this far along its normal before the test, against acne.
    public static let receiverOffset: Float = 2

    /// A perspective view needs a near plane above 0, so a stored near clip of 0 or less uses
    /// this; OpenSky's value.
    public static let smallestSpotNear: Float = 0.01

    /// The near plane a spot view uses for the record's `nearClip`.
    public static func spotNear(_ nearClip: Float) -> Float {
        nearClip.isFinite ? max(nearClip, smallestSpotNear) : smallestSpotNear
    }

    /// The far plane a spot view draws to; the shader reads the same value.
    public static func farPlane(radius: Float, near: Float) -> Float {
        let least = near + PointShadowShape.smallestFar
        return radius.isFinite ? max(radius, least) : least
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
