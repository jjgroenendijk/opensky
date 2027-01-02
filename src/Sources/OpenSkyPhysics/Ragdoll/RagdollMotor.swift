// The motor of a powered ragdoll: it turns the two bodies of each joint until they stand to
// each other as in the animated pose. See docs/skyrim/physics/ragdoll.md#ragdoll-modifiers.

public import OpenSkyFormatsAnimation
import OpenSkyFormatsMesh
import simd

/// The motor settings of one `hkbPoweredRagdollControlsModifier`, in engine units.
nonisolated public struct RagdollMotor: Equatable, Sendable {
    /// How much of the gap to the target velocity one step closes, `0 ... 1`.
    public var tau: Float
    /// How much of the joint's own spin one second removes.
    public var damping: Float
    /// The largest torque on one joint. Zero leaves the joint limp.
    public var maxForce: Float
    /// Target spin per radian from the target pose, per second.
    public var proportionalRecoveryVelocity: Float
    /// Target spin added to the proportional part, in radians per second.
    public var constantRecoveryVelocity: Float

    public init(
        tau: Float,
        damping: Float,
        maxForce: Float,
        proportionalRecoveryVelocity: Float,
        constantRecoveryVelocity: Float
    ) {
        self.tau = Self.finite(tau)
        self.damping = Self.finite(damping)
        self.maxForce = Self.finite(maxForce)
        self.proportionalRecoveryVelocity = Self.finite(proportionalRecoveryVelocity)
        self.constantRecoveryVelocity = Self.finite(constantRecoveryVelocity)
    }

    /// Havok measures a torque in metres squared, so it is scaled twice to game units.
    public init(_ controls: HKBPoweredRagdollControlsModifier) {
        let scale = NIFCollisionModel.havokToEngineScale
        self.init(
            tau: controls.tau,
            damping: controls.damping,
            maxForce: controls.maxForce * scale * scale,
            proportionalRecoveryVelocity: controls.proportionalRecoveryVelocity,
            constantRecoveryVelocity: controls.constantRecoveryVelocity
        )
    }

    public var isLimp: Bool {
        maxForce <= 0
    }

    /// How one step changes the spin of a joint that is `error` away from its target.
    func change(of spin: SIMD3<Float>, error: SIMD3<Float>, dt: Float) -> SIMD3<Float> {
        guard !isLimp, dt > 0, dt.isFinite else { return .zero }
        let angle = simd_length(error)
        var target = SIMD3<Float>.zero
        if angle > .ulpOfOne {
            let speed = angle * proportionalRecoveryVelocity + constantRecoveryVelocity
            target = error / angle * min(speed, angle / dt)
        }
        return (target - spin) * min(max(tau, 0), 1) - spin * min(max(damping, 0) * dt, 1)
    }

    /// Turns the two bodies of `joint` against each other, with equal and opposite impulses,
    /// toward the turn that `targets` have to each other.
    func drive(
        _ joint: RagdollJointDefinition, bodies: inout [DynamicBody],
        targets: [RagdollPose], dt: Float
    ) {
        let first = bodies[joint.bodyA]
        let second = bodies[joint.bodyB]
        guard !isLimp, !first.isSleeping || !second.isSleeping else { return }
        let turn = targets[joint.bodyA].orientation.inverse * targets[joint.bodyB].orientation
        let change = change(
            of: second.angularVelocity - first.angularVelocity,
            error: Self.angularError(
                from: second.orientation, to: (first.orientation * turn).normalized
            ),
            dt: dt
        )
        let inertia = first.worldInverseInertia + second.worldInverseInertia
        guard inertia.determinant.isFinite, abs(inertia.determinant) > .leastNormalMagnitude
        else { return }
        let impulse = (inertia.inverse * change).clampedLength(maxForce * dt)
        guard impulse.isFiniteVector else { return }
        RagdollConstraintSolver.addAngularVelocity(-impulse, to: &bodies[joint.bodyA])
        RagdollConstraintSolver.addAngularVelocity(impulse, to: &bodies[joint.bodyB])
    }

    /// The rotation that turns `current` into `target`, as axis times angle, along
    /// the shorter way round.
    static func angularError(
        from current: simd_quatf,
        to target: simd_quatf
    ) -> SIMD3<Float> {
        var delta = target * current.inverse
        if delta.real < 0 {
            delta = simd_quatf(vector: -delta.vector)
        }
        let angle = delta.angle
        guard angle.isFinite, angle > .ulpOfOne else { return .zero }
        return delta.axis * angle
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? value : 0
    }
}
