// The iteration seam that lets DynamicBodySolver interleave ragdoll joints
// with contacts. Split from RagdollConstraintSolver for the type-length limit.

import simd

nonisolated extension RagdollConstraintSolver {
    /// The impulses each joint has taken so far. The limit impulses last one substep. The
    /// point impulses carry over to the next, or a chain of bones sinks in every step
    /// (docs/opensky/physics/ragdoll-solver.md#the-solver).
    struct VelocityState: Sendable {
        let joints: [RagdollJointDefinition]
        fileprivate var limits: [RagdollLimitImpulses]
        fileprivate var points: [SIMD3<Float>]

        init(joints: [RagdollJointDefinition]) {
            self.joints = joints
            limits = [RagdollLimitImpulses](
                repeating: RagdollLimitImpulses(), count: joints.count
            )
            points = [SIMD3<Float>](repeating: .zero, count: joints.count)
        }

        /// Starts a substep: each joint begins with a share of its last point impulse.
        mutating func warmStart(bodies: inout [DynamicBody]) {
            for (index, joint) in joints.enumerated() {
                limits[index] = RagdollLimitImpulses()
                guard joint.isResolvable(in: bodies) else {
                    points[index] = .zero
                    continue
                }
                points[index] *= ContactSet.warmShare
                applyPoint(points[index], of: joint, to: &bodies)
            }
        }
    }

    /// Runs one velocity iteration. Internal so the dynamic solver can place a
    /// contact iteration before or after it inside the same fixed-point solve.
    static func solveVelocityIteration(
        state: inout VelocityState,
        bodies: inout [DynamicBody],
        iterationTime: Float
    ) -> Int {
        var violations = 0
        for (index, joint) in state.joints.enumerated() {
            guard joint.isResolvable(in: bodies) else { continue }
            applyFriction(joint, bodies: &bodies, dt: iterationTime)
            state.points[index] += solvePoint(joint, bodies: &bodies)
            violations += solveLimits(
                joint, accumulated: &state.limits[index], bodies: &bodies
            )
        }
        return violations
    }

    /// Applies position and orientation recovery after every velocity
    /// constraint has converged for the substep.
    public static func correctPoses(
        joints: [RagdollJointDefinition],
        bodies: inout [DynamicBody],
        includeSleeping: Bool = false
    ) {
        correctLimits(joints: joints, bodies: &bodies, includeSleeping: includeSleeping)
        correctPositions(joints: joints, bodies: &bodies, includeSleeping: includeSleeping)
    }
}
