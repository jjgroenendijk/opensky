// The seam between the locomotion bridge and the character controller. The state is the
// question (capsule, fall speed, ground, camera facing); the plan is the answer (horizontal
// move, takeoff, water). The plan carries displacement, not velocity, so nothing after it
// can integrate horizontal motion twice. Only the jump impulse writes vertical velocity.
// See docs/skyrim/world/walk-mode.md.

public import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

/// What the controller shows the planner before a fixed step runs.
nonisolated public struct LocomotionStepState: Equatable, Sendable {
    /// Capsule bottom, world units.
    public var feetPosition: SIMD3<Float>
    /// Signed vertical speed, units per second, positive up.
    public var verticalVelocity: Float
    /// Whether the previous step resolved onto walkable ground.
    public var isGrounded: Bool
    /// Level camera yaw, radians. Horizontal input is expressed against this.
    public var yaw: Float
    /// Length of the step about to run, seconds.
    public var dt: Float
    /// Bounding box height times scale, for the swim rule.
    public var bodyHeight: Float = PlayerCapsule.standard.height
    /// The front to back lean with the ground, radians, positive with the nose up.
    public var noseUp: Float = 0

    public init(
        feetPosition: SIMD3<Float>, verticalVelocity: Float, isGrounded: Bool, yaw: Float,
        dt: Float, bodyHeight: Float = PlayerCapsule.standard.height, noseUp: Float = 0
    ) {
        self.feetPosition = feetPosition
        self.verticalVelocity = verticalVelocity
        self.isGrounded = isGrounded
        self.yaw = yaw
        self.dt = dt
        self.bodyHeight = bodyHeight
        self.noseUp = noseUp
    }
}
