import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import simd

/// One actor a swing can connect with.
nonisolated public struct MeleeTarget: Equatable, Sendable {
    /// Which reference it is, which is also the identity the once-per-swing
    /// filter and the damage application key on.
    public let key: ReferenceKey
    /// Capsule bottom, world space.
    public let feet: SIMD3<Float>
    /// Its capsule dimensions. Actors share the player's in this milestone;
    /// per-race capsules are not resolved anywhere in the engine yet.
    public let capsule: PlayerCapsule
    /// The radius from the body's bounds, or nil to use the capsule's.
    public var bodyRadius: Float?
    public var isDead = false
    public var isSwimming = false

    public init(key: ReferenceKey, feet: SIMD3<Float>, capsule: PlayerCapsule = .standard) {
        self.key = key
        self.feet = feet
        self.capsule = capsule
    }

    public var radius: Float {
        bodyRadius ?? max(capsule.radius, 0)
    }

    /// The middle of the body, world space.
    public var centre: SIMD3<Float> {
        feet + SIMD3(0, 0, capsule.height / 2)
    }

    /// The capsule's core segment, bottom cap centre to top cap centre.
    public var segment: (first: SIMD3<Float>, second: SIMD3<Float>) {
        let radius = max(capsule.radius, 0)
        let height = max(capsule.height, radius * 2)
        return (
            feet + SIMD3(0, 0, radius),
            feet + SIMD3(0, 0, height - radius)
        )
    }

    /// The capsule as a collision shape of no reference.
    public var body: StaticCollisionShape {
        let (first, second) = segment
        let radius = max(capsule.radius, 0)
        return StaticCollisionShape(
            reference: FormID(0), transform: matrix_identity_float4x4,
            geometry: .capsule(first: first, second: second, radius: radius),
            bounds: ModelBounds(min: first - radius, max: second + radius)
        )
    }
}
