// The capsules of one character's shape, placed from its feet. An upright body has one, and a
// long body has three that turn and tilt as one rigid shape.
// See docs/skyrim/physics/character-shapes.md.

import OpenSkyFormatsCore
import simd

nonisolated public struct BodyCapsule: Equatable, Sendable {
    /// The ends of the segment, from the feet. A sphere has the same point twice.
    public let first: SIMD3<Float>
    public let second: SIMD3<Float>
    public let radius: Float

    public init(first: SIMD3<Float>, second: SIMD3<Float>, radius: Float) {
        self.first = first
        self.second = second
        self.radius = radius
    }

    public init(_ capsule: PlayerCapsule) {
        self.init(
            first: SIMD3(0, 0, capsule.radius),
            second: SIMD3(0, 0, capsule.height - capsule.radius), radius: capsule.radius
        )
    }

    /// The capsule in the world, for a body whose feet stand at `feet`.
    func placed(at feet: SIMD3<Float>) -> BodyCapsule {
        BodyCapsule(first: feet + first, second: feet + second, radius: radius)
    }

    var bounds: ModelBounds {
        let room = SIMD3<Float>(repeating: radius)
        return ModelBounds(
            min: simd_min(first, second) - room, max: simd_max(first, second) + room
        )
    }

    var segment: (first: SIMD3<Float>, second: SIMD3<Float>) {
        (first, second)
    }
}

/// The unit axes of a turned and tilted body.
nonisolated public struct BodyAxes: Equatable, Sendable {
    public let forward: SIMD3<Float>
    public let right: SIMD3<Float>

    public init(forward: SIMD3<Float>, right: SIMD3<Float>) {
        self.forward = forward
        self.right = right
    }

    /// The axes of a body with no tilt. `yaw` is counter-clockwise from +X.
    public init(yaw: Float) {
        self.init(forward: SIMD3(cosf(yaw), sinf(yaw), 0), right: SIMD3(sinf(yaw), -cosf(yaw), 0))
    }

    public var up: SIMD3<Float> {
        simd_cross(right, forward)
    }
}
