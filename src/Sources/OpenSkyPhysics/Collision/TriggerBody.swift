// An actor's own character body for the trigger test: a human's upright capsule, or the
// three capsules of a long body such as a horse. See docs/skyrim/physics/trigger-volumes.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

nonisolated public struct TriggerBody: Sendable {
    public let parts: [TriggerCapsuleQuery]
    /// The world box round every part.
    public let bounds: ModelBounds

    public init(parts: [TriggerCapsuleQuery]) {
        self.parts = parts
        let empty = ModelBounds(min: .zero, max: .zero)
        bounds = parts.dropFirst().reduce(parts.first?.bounds ?? empty) { $0.union($1.bounds) }
    }

    /// An upright capsule standing at `feet`.
    public static func upright(_ capsule: PlayerCapsule, feet: SIMD3<Float>) -> TriggerBody {
        TriggerBody(parts: [TriggerCapsuleQuery(capsule: capsule, feetPosition: feet)])
    }

    /// The body capsule along the long axis and the two end capsules that reach the ground.
    /// `yaw` is counter-clockwise from +X.
    public static func long(_ shape: LongBodyShape, feet: SIMD3<Float>, yaw: Float) -> TriggerBody {
        let balls = shape.bodyBallFeet(at: feet, yaw: yaw)
        let lift = SIMD3<Float>(0, 0, shape.bodyRadius)
        var parts: [TriggerCapsuleQuery] = []
        if let first = balls.first, let last = balls.last {
            parts.append(TriggerCapsuleQuery(
                segment: (first + lift, last + lift), radius: shape.bodyRadius
            ))
        }
        for end in shape.endFeet(at: feet, yaw: yaw, lift: 0) {
            parts.append(TriggerCapsuleQuery(capsule: shape.endCapsule, feetPosition: end))
        }
        return TriggerBody(parts: parts)
    }

    /// How far the game grows an actor's box for a box with no rotation: about 0.2 Havok units.
    public static let boxMargin: Float = 14

    /// The box to look for volumes in: the body's box with the margin on every side.
    public var searchBounds: ModelBounds {
        let margin = SIMD3<Float>(repeating: Self.boxMargin)
        return ModelBounds(min: bounds.min - margin, max: bounds.max + margin)
    }

    /// True when the body meets `volume`. A box with no rotation only compares its world box
    /// with the body's box grown by `boxMargin`, as the game does.
    public func intersects(_ volume: TriggerVolume) -> Bool {
        if volume.isAxisAligned {
            return volume.bounds.overlaps(searchBounds)
        }
        guard volume.bounds.overlaps(bounds) else { return false }
        return parts.contains { $0.bounds.overlaps(volume.bounds) && $0.intersects(volume) }
    }
}

/// One loaded actor where the trigger test finds it this frame.
nonisolated public struct TriggerActorPose: Equatable, Sendable {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>
    /// Counter-clockwise from +X.
    public let yaw: Float
    public let scale: Float

    public init(key: ReferenceKey, feet: SIMD3<Float>, yaw: Float, scale: Float) {
        self.key = key
        self.feet = feet
        self.yaw = yaw
        self.scale = scale
    }
}
