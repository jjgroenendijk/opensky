// The sliding joint: the second body's pivot moves along a line fixed in the first body,
// between two stops, and every turn is free (docs/skyrim/world/cart-tow-rig.md).

import simd

nonisolated extension RagdollConstraintSolver {
    /// Takes away the pivot's speed across the line, and along it at a stop. Returns the part
    /// of the impulse across the line, which the next substep may start from.
    static func solveSlide(
        _ joint: RagdollJointDefinition, reach: Float, bodies: inout [DynamicBody]
    ) -> SIMD3<Float> {
        let anchors = joint.anchors(in: bodies)
        let line = joint.worldFrames(in: bodies).a.primaryAxis
        let point = anchors.b
        let place = simd_dot(point - anchors.a, line)
        var relative = bodies[joint.bodyB].velocity(at: point)
            - bodies[joint.bodyA].velocity(at: point)
        let along = simd_dot(relative, line)
        let isStopped = (place >= reach && along > 0) || (place <= -reach && along < 0)
        var matrix = effectiveMass(
            bodies[joint.bodyA], bodies[joint.bodyB],
            leverA: point - bodies[joint.bodyA].position,
            leverB: point - bodies[joint.bodyB].position
        )
        if !isStopped {
            relative -= line * along
            let outer = float3x3(line * line.x, line * line.y, line * line.z)
            let across = matrix_identity_float3x3 - outer
            matrix = across * matrix * across + outer
        }
        guard let inverse = invert(matrix) else { return .zero }
        let impulse = inverse * -relative
        guard impulse.isFiniteVector else { return .zero }
        addVelocity(-impulse, to: &bodies[joint.bodyA], at: point)
        addVelocity(impulse, to: &bodies[joint.bodyB], at: point)
        return impulse - line * simd_dot(impulse, line)
    }

    /// The part of `error`, from the line's centre to the pivot, that the joint does not allow.
    static func slideError(
        _ error: SIMD3<Float>, of joint: RagdollJointDefinition, reach: Float,
        bodies: [DynamicBody]
    ) -> SIMD3<Float> {
        let line = joint.worldFrames(in: bodies).a.primaryAxis
        return error - line * min(max(simd_dot(error, line), -reach), reach)
    }
}
