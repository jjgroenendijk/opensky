// Where a sandboxing actor finds a partner to talk to. docs/skyrim/ai/sandbox.md#conversation.

import simd

/// The place of a sandbox package, as the search for a talking partner reads it.
nonisolated public struct SocialTalkPlace: Equatable, Sendable {
    /// A smaller place still reaches this far, flat and in height.
    static let minimumReach: Float = 100

    let center: SIMD3<Float>
    let radius: Float

    public init(center: SIMD3<Float>, radius: Float) {
        self.center = center
        self.radius = radius
    }

    func contains(_ point: SIMD3<Float>) -> Bool {
        let reach = max(radius, Self.minimumReach)
        let offset = point - center
        return simd_length(SIMD2(offset.x, offset.y)) <= reach && abs(offset.z) <= reach
    }
}
