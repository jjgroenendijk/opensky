public import OpenSkyPhysics

/// What the world adapters use of `WalkController`.
public protocol WalkPort {
    var capsule: PlayerCapsule { get }
    var feetPosition: SIMD3<Float> { get }
    var drawnFeetPosition: SIMD3<Float> { get }
    var isGrounded: Bool { get }
    var isSwimming: Bool { get }
    var verticalVelocity: Float { get }
    /// The velocity the last step planned, before an edge or a wall held it.
    var plannedVelocity: SIMD3<Float> { get }
    var groundNormal: SIMD3<Float>? { get }
    var activeStepSupport: CapsuleStepSupport? { get }
    var isHeldAtEdge: Bool { get }
    var hasUnresolvedPenetration: Bool { get }
    /// The push another character gives the player, in units per second, while it lasts.
    var characterPush: SIMD2<Float> { get }
    var characterPushSeconds: Float { get }
}
