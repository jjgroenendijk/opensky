// Who an observer that runs an Ambush package waits for. See
// docs/skyrim/ai/detection.md#ambush-packages.

public import OpenSkyFormatsESM
import simd

/// Where the ambush target of an observer's running Ambush package (`PKDT` type 9) stands.
nonisolated public enum DetectionAmbushArea: Equatable, Sendable {
    /// Every target is the ambush target.
    case everyone
    /// A point and a radius round it.
    case within(center: SIMD3<Float>, radius: Float)
    /// The actors that stand in a trigger volume.
    case holding(Set<ReferenceKey>)
    /// No target is the ambush target.
    case unmatched

    /// The height counts only for a point farther than this below the feet or above the head.
    static let heightSlack: Float = 30

    public func contains(_ target: PerceptionTarget) -> Bool {
        switch self {
        case .everyone: true
        case let .within(center, radius): Self.isNear(target, center: center, radius: radius)
        case let .holding(actors): actors.contains(target.key)
        case .unmatched: false
        }
    }

    private static func isNear(
        _ target: PerceptionTarget, center: SIMD3<Float>, radius: Float
    ) -> Bool {
        var offset = center - target.feet
        if offset.z >= -heightSlack, offset.z <= target.bodyHeight + heightSlack {
            offset.z = 0
        }
        return simd_length(offset) <= max(0, radius) + target.bodyRadius
    }
}

/// What an ambush package makes of one target.
nonisolated public enum DetectionAmbushRole: Equatable, Sendable {
    case target
    case other
}
