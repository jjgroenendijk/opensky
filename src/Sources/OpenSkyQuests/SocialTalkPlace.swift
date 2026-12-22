// Where a sandboxing actor finds a partner to talk to. docs/skyrim/ai/sandbox.md#conversation.

import simd

/// The place of a sandbox package, as the search for a talking partner reads it.
nonisolated public struct SocialTalkPlace: Equatable, Sendable {
    /// A smaller place still reaches this far in height, and flat unless its centre says else.
    public static let minimumReach: Float = 100
    /// The flat one round furniture, and round a plain marker.
    public static let furnitureReach: Float = 150
    public static let markerReach: Float = 50

    let center: SIMD3<Float>
    let radius: Float
    let minimumFlatReach: Float

    public init(
        center: SIMD3<Float>, radius: Float,
        minimumFlatReach: Float = SocialTalkPlace.minimumReach
    ) {
        self.minimumFlatReach = minimumFlatReach
        self.center = center
        self.radius = radius
    }

    func contains(_ point: SIMD3<Float>) -> Bool {
        let offset = point - center
        return simd_length(SIMD2(offset.x, offset.y)) <= max(radius, minimumFlatReach)
            && abs(offset.z) <= max(radius, Self.minimumReach)
    }
}
