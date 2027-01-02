// A synthetic hanging sign: a fixed bracket and a board that turns on a hinge below it.

import OpenSkyFormatsCore
@testable public import OpenSkyFormatsMesh
import simd

public enum JointedPropFixture {
    /// How far the middle of the board hangs below the hinge.
    public static let drop: Float = 30

    /// The bracket is at the origin. `breakable` wraps the hinge.
    public static func sign(
        breakable threshold: Float? = nil, mass: Float = 10, bracketMoves: Bool = false
    ) -> NIFCollisionModel {
        let hinge = NIFConstraintData.hinge(NIFHingeConstraint(
            frameA: frame(at: SIMD3(0, 0, drop)), frameB: frame(at: .zero)
        ))
        let joint = NIFCollisionConstraint(
            block: 9, entityA: 2, entityB: 1, priority: 1,
            data: threshold.map {
                .breakable(threshold: $0, removedWhenBroken: true, wrapped: hinge)
            } ?? hinge
        )
        return NIFCollisionModel(
            bodies: [
                body(
                    Node(name: "Board", target: 3, block: 2), at: SIMD3(0, 0, -drop), mass: mass,
                    constraints: [joint]
                ),
                body(
                    Node(name: "Sign", target: 0, block: 1), at: .zero,
                    mass: bracketMoves ? mass : 0, constraints: []
                )
            ],
            unsupportedReachableBlocks: [:], decodeFailures: []
        )
    }

    private static func frame(at pivot: SIMD3<Float>) -> NIFConstraintHingeFrame {
        NIFConstraintHingeFrame(
            axis: SIMD3(1, 0, 0), perpAxis1: SIMD3(0, 1, 0), perpAxis2: SIMD3(0, 0, 1),
            pivot: pivot
        )
    }

    private struct Node {
        let name: String
        let target: Int32
        let block: Int
    }

    private static func body(
        _ node: Node, at place: SIMD3<Float>, mass: Float, constraints: [NIFCollisionConstraint]
    ) -> NIFCollisionBody {
        let filter = NIFCollisionFilter(layer: 4, flags: 0, group: 0)
        let motion = mass > 0 ? NIFMotionSystem.dynamic : .fixed
        let scale = NIFCollisionModel.havokToEngineScale
        let inertia = mass * 200 / (scale * scale)
        return NIFCollisionBody(
            targetBlock: node.target, targetName: node.name, bodyBlock: node.block,
            carrier: .collisionObject,
            collisionObjectFlags: 0x81, worldFilter: filter, rigidBodyFilter: filter,
            entityResponse: 1, rigidBodyResponse: 1,
            dynamics: NIFRigidBodyDynamics(
                mass: mass, inertiaTensor: float3x3(diagonal: SIMD3(repeating: inertia)),
                centerOfMass: .zero, linearVelocity: .zero, angularVelocity: .zero,
                linearDamping: 0.1, angularDamping: 0.05, timeFactor: 1, gravityFactor: 1,
                friction: 0.5, rollingFrictionMultiplier: 0, restitution: 0.4,
                maxLinearVelocity: 104.4, maxAngularVelocity: 31.57, penetrationDepth: 0.15,
                rawMotionSystem: motion.rawValue, rawDeactivatorType: 1,
                rawSolverDeactivation: 2, rawQualityType: NIFCollisionQuality.moving.rawValue
            ),
            constraints: constraints, bodyFlags: 0, transform: MatrixMath.translation(place),
            shapes: [NIFCollisionShape(
                transform: matrix_identity_float4x4,
                geometry: .box(halfExtents: SIMD3(15, 2, 20))
            )]
        )
    }
}
