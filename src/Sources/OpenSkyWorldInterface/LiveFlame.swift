public import OpenSkyFormatsESM
public import simd

/// One flame projectile that a held spell or a breath keeps alive: its model stands at the
/// casting node, +Y along the aim (docs/skyrim/magic/flame-spells.md#the-model).
nonisolated public struct LiveFlame: Equatable, Sendable {
    /// Above the ids of effects, projectiles, and beams, so a flame keeps its own particles.
    private static let instanceBase = (1 << 30) + (1 << 29)

    /// Its instance id among the drawn effect models.
    public let instanceID: Int
    public let model: String
    public let transform: simd_float4x4
    public let light: ReferenceKey?
    /// The shortest ray's length over the range at the last launch; 1 when nothing was hit.
    public let lengthShare: Float

    public init(
        number: Int, model: String, transform: simd_float4x4, light: ReferenceKey?,
        lengthShare: Float
    ) {
        instanceID = Self.instanceBase + number
        self.model = model
        self.transform = transform
        self.light = light
        self.lengthShare = lengthShare
    }

    public var position: SIMD3<Float> {
        SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
    }

    /// The model's +Y in the world, along which the fire goes.
    public var direction: SIMD3<Float> {
        let forward = SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z)
        let length = simd_length(forward)
        return length > 0 ? forward / length : forward
    }
}
