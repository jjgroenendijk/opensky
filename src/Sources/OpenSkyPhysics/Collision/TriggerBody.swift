// An actor's own character body for the trigger test: a human's upright capsule, or the
// three capsules of a long body such as a horse. See docs/skyrim/physics/trigger-volumes.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

nonisolated public struct TriggerBody: Sendable {
    public let parts: [TriggerCapsuleQuery]
    /// The world box round every part.
    public let bounds: ModelBounds
    /// The way the body's controller plans to go in one physics step of the game.
    public var plannedMove = SIMD3<Float>()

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

    /// Seconds of one physics step of the game (docs/skyrim/world/cart-tow-rig.md).
    public static let gameStepSeconds: Float = 1.0 / 60

    /// The box to look for volumes in: the body's box with the margin on every side,
    /// stretched along the planned move.
    public var searchBounds: ModelBounds {
        let grown = bounds.grown(by: Self.boxMargin)
        return grown.union(ModelBounds(min: grown.min + plannedMove, max: grown.max + plannedMove))
    }

    /// This body with the move that `velocity`, in units per second, makes in one step.
    public func planning(_ velocity: SIMD3<Float>) -> TriggerBody {
        var body = self
        body.plannedMove = velocity * Self.gameStepSeconds
        return body
    }

    /// True when the body meets `volume`. A box with no rotation only compares its world box
    /// with `searchBounds`, as the game does. The exact test ignores the planned move.
    public func intersects(_ volume: TriggerVolume) -> Bool {
        if volume.isAxisAligned {
            return volume.bounds.overlaps(searchBounds)
        }
        let near = volume.bounds.grown(by: volume.margin)
        guard near.overlaps(bounds) else { return false }
        return parts.contains { $0.bounds.overlaps(near) && $0.intersects(volume) }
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

nonisolated extension ModelBounds {
    fileprivate func grown(by margin: Float) -> ModelBounds {
        let reach = SIMD3<Float>(repeating: margin)
        return ModelBounds(min: min - reach, max: max + reach)
    }
}
