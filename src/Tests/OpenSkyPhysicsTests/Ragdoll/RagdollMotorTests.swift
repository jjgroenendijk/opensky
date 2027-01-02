// The powered-ragdoll motor: it turns a joint towards the animated pose, keeps the spin of the
// pair, respects its torque limit, and is limp without one.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyPhysics
import simd
import Testing

struct RagdollMotorTests {
    private static let motor = RagdollMotor(
        tau: 0.5, damping: 0, maxForce: 1e9,
        proportionalRecoveryVelocity: 2, constantRecoveryVelocity: 1
    )
    private static let quarterTurn = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))

    @Test func turnsTowardsTheTarget() {
        let change = Self.motor.change(of: .zero, error: SIMD3(0, 0, 1), dt: 1 / 60)
        #expect(change.z > 0)
        #expect(change.x == 0 && change.y == 0)
    }

    @Test func isLimpWithoutAForce() {
        var motor = Self.motor
        motor.maxForce = 0
        #expect(motor.isLimp)
        #expect(motor.change(of: SIMD3(3, 0, 0), error: SIMD3(0, 0, 1), dt: 1 / 60) == .zero)
    }

    @Test func drivesTheTwoBodiesOfAJointApart() throws {
        let limb = RagdollFixture.limb(kick: 0)
        let joint = try #require(limb.definition.joints.first)
        var bodies = limb.bodies
        var targets = bodies.compactMap { RagdollPose(matrix: $0.worldMatrix) }
        let turned = MatrixMath.translation(.zero) * float4x4(Self.quarterTurn)
        targets[joint.bodyB] = try #require(RagdollPose(matrix: turned))
        Self.motor.drive(joint, bodies: &bodies, targets: targets, dt: 1 / 60)
        let first = bodies[joint.bodyA].angularVelocity
        let second = bodies[joint.bodyB].angularVelocity
        #expect(simd_dot(first, second) < 0)
        #expect(bodies.allSatisfy { $0.linearVelocity == .zero })
    }

    @Test func aBodyCarriesTheMotionOfItsClip() throws {
        var limb = RagdollFixture.limb()
        let count = try #require(limb.definition.bones.map(\.boneIndex).max()) + 1
        let start = [float4x4](repeating: matrix_identity_float4x4, count: count)
        let end = start.map { MatrixMath.translation(SIMD3(0, 5, 0)) * $0 }
        limb.carryMotion(from: start, to: end, seconds: 0.5)
        #expect(limb.bodies.allSatisfy { simd_distance($0.linearVelocity, SIMD3(0, 10, 0)) < 0.01 })
        #expect(limb.bodies.allSatisfy { simd_length($0.angularVelocity) < 0.01 })
    }

    @Test func measuresRotationTheShortWayRound() {
        let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let error = RagdollMotor.angularError(from: identity, to: Self.quarterTurn)
        #expect(abs(error.z - .pi / 2) < 1e-4)
        let flipped = simd_quatf(vector: -Self.quarterTurn.vector)
        #expect(simd_distance(error, RagdollMotor.angularError(from: identity, to: flipped)) < 1e-4)
    }

    @Test func replacesNonFiniteSettingsWithZero() {
        let motor = RagdollMotor(
            tau: .nan, damping: .infinity, maxForce: 1,
            proportionalRecoveryVelocity: 1, constantRecoveryVelocity: 1
        )
        #expect(motor.tau == 0)
        #expect(motor.damping == 0)
    }
}
