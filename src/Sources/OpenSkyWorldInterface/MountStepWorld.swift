public import OpenSkyPhysics
public import OpenSkyRenderCore

/// The ground and collision one mount step runs against.
public struct MountStepWorld {
    public let sampleGround: (SIMD2<Float>) -> TerrainGroundSample?
    public let collisionQuery: CapsuleWorldCollider.CandidateQuery
    /// Asked after a mount on the ground moved: where a border region puts it back, given its
    /// feet and whether the ground supports it. Nil leaves it there.
    public var heldPlace: (_ feet: SIMD3<Float>, _ isSupported: Bool) -> SIMD3<Float>? = { _, _ in
        nil
    }

    /// The water at a point, or nil where there is none.
    public var sampleWater: (SIMD3<Float>) -> WaterReading? = { _ in nil }

    public init(
        sampleGround: @escaping (SIMD2<Float>) -> TerrainGroundSample?,
        collisionQuery: @escaping CapsuleWorldCollider.CandidateQuery
    ) {
        self.sampleGround = sampleGround
        self.collisionQuery = collisionQuery
    }
}
