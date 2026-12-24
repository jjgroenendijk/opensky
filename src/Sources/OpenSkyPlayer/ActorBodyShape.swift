// The body an actor collides with, and how high it steps.
// See docs/skyrim/physics/character-shapes.md#size-and-scale.

public import OpenSkyGameData
public import OpenSkyPhysics

/// The upright capsule or the long body of one actor, and its step height.
nonisolated public struct ActorBodyShape: Equatable, Sendable {
    /// The upright capsule, or the measures of the long body.
    public let capsule: PlayerCapsule
    public let longBody: LongBodyShape?
    public let stepHeight: Float
    /// The actor's full scale, which its jump height follows for every sizing.
    public let scale: Float

    /// `halfExtents` is the skeleton's `BBX` half size; nil uses the human capsule.
    public init(halfExtents: SIMD3<Float>?, sizing: ActorBodySizing, scale: Float) {
        let full: Float = scale > 0 && scale.isFinite ? scale : 1
        let size = halfExtents.map { sizing.halfExtents($0, scale: full) }
        let step = sizing.stepScale(full)
        longBody = size.flatMap { LongBodyShape(halfExtents: $0, stepScale: step) }
        capsule = longBody?.measures ?? size.flatMap { .upright(halfExtents: $0) } ?? .standard
        stepHeight = longBody?.stepProbeHeight
            ?? PlayerMovementConfiguration.uprightStepHeight(scale: step, radius: capsule.radius)
        self.scale = full
    }

    /// `base` with this body's step height and jump.
    public func configuration(
        from base: PlayerMovementConfiguration
    ) -> PlayerMovementConfiguration {
        var stepping = base.stepping(
            MovementSetting(
                value: stepHeight,
                source: longBody == nil
                    ? "the game's upright step height" : "long body step probe height"
            ),
            scale: scale
        )
        if let longBody {
            stepping.stepReach = longBody.stepReach
        }
        return stepping
    }
}
