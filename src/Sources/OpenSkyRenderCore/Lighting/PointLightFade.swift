// How a placed light fades out with the camera's distance (docs/skyrim/formats/lighting.md).

import simd

nonisolated public struct PointLightFade: Equatable, Sendable {
    /// Where lights start to fade and where they are off, when the cell gives none.
    public static let defaultDistances = SIMD2<Float>(3500, 4000)

    public let start: Float
    public let end: Float

    /// `distances`: the cell lighting's light fade begin and end; nil or zeros for the
    /// default.
    public init(distances: SIMD2<Float>?) {
        let chosen = distances.flatMap { $0.x > 0 || $0.y > 0 ? $0 : nil }
            ?? Self.defaultDistances
        start = max(chosen.x, 0)
        end = max(chosen.y, start + 1)
    }

    /// The share of a light's colour that shows: 1 up to the start, 0 past the end. The
    /// distance is measured to the light's sphere, as `distance^2 - radius^2`.
    public func share(light: SIMD3<Float>, radius: Float, camera: SIMD3<Float>) -> Float {
        let reach = simd_length_squared(light - camera) - radius * radius
        let span = end * end - start * start
        return simd_clamp(1 - (reach - start * start) / span, 0, 1)
    }
}
