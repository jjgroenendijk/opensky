// The physics lines `openskycli nif --physics` prints, over a synthetic cart: a body with a
// convex wheel hull and one limited hinge (docs/formats/nif-collision.md).

import Foundation
@testable import OpenSkyFormatsMesh
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFPhysicsReportTests {
    private static func dynamics(mass: Float) -> NIFRigidBodyDynamics {
        NIFRigidBodyDynamics(
            mass: mass, inertiaTensor: float3x3(diagonal: SIMD3(1, 2, 3)),
            centerOfMass: SIMD3(0, 0, 10), linearVelocity: .zero, angularVelocity: .zero,
            linearDamping: 0.1, angularDamping: 0.05, timeFactor: 1, gravityFactor: 1,
            friction: 0.5, rollingFrictionMultiplier: 0, restitution: 0.4,
            maxLinearVelocity: 104.4, maxAngularVelocity: 31.57, penetrationDepth: 0.15,
            rawMotionSystem: NIFMotionSystem.dynamic.rawValue, rawDeactivatorType: 1,
            rawSolverDeactivation: 1, rawQualityType: NIFCollisionQuality.moving.rawValue
        )
    }

    private static func body(
        block: Int, name: String, mass: Float, shapes: [NIFCollisionShape],
        constraints: [NIFCollisionConstraint] = []
    ) -> NIFCollisionBody {
        let filter = NIFCollisionFilter(layer: 4, flags: 0, group: 0)
        return NIFCollisionBody(
            targetBlock: Int32(block - 1), targetName: name, bodyBlock: block,
            carrier: .collisionObject, collisionObjectFlags: 0x81, worldFilter: filter,
            rigidBodyFilter: filter, entityResponse: 1, rigidBodyResponse: 1,
            dynamics: dynamics(mass: mass), constraints: constraints, bodyFlags: 0,
            transform: matrix_identity_float4x4, shapes: shapes
        )
    }

    private static var cart: NIFCollisionModel {
        let frame = NIFConstraintHingeFrame(
            axis: SIMD3(1, 0, 0), perpAxis1: SIMD3(0, 1, 0), perpAxis2: SIMD3(0, 0, 1),
            pivot: SIMD3(0, 50, 0)
        )
        let hinge = NIFCollisionConstraint(
            block: 9, entityA: 2, entityB: 4, priority: 1,
            data: .limitedHinge(NIFLimitedHingeConstraint(
                frameA: frame, frameB: frame, minAngle: -.pi * 40 / 180,
                maxAngle: .pi * 40 / 180, maxFriction: 2, motor: .none
            ))
        )
        let wheel = NIFCollisionShape(
            transform: matrix_identity_float4x4,
            geometry: .convexVertices(vertices: [], hullIndices: [0, 1, 2]),
            convexRadius: 3.5,
            storedPoints: [SIMD3(-5, -20, -20), SIMD3(5, 20, 20), SIMD3(0, 0, 20)]
        )
        return NIFCollisionModel(
            bodies: [
                body(block: 2, name: "Carriage", mass: 12000, shapes: [], constraints: [hinge]),
                body(block: 4, name: "Wheel01", mass: 150, shapes: [wheel], constraints: [hinge])
            ],
            unsupportedReachableBlocks: [:], decodeFailures: []
        )
    }

    @Test func listsEachBodyWithItsDynamics() {
        let lines = Self.cart.physicsReport
        #expect(lines.first == "rigid bodies: 2")
        let carriage = lines.first { $0.contains("node Carriage") }
        #expect(carriage?.contains("mass 12000.000") == true)
        #expect(carriage?.contains("layer 4") == true)
        #expect(carriage?.contains("centre of mass (0.000, 0.000, 10.000)") == true)
        #expect(carriage?.contains("inertia diagonal (1.000, 2.000, 3.000)") == true)
        #expect(carriage?.contains("motion dynamic, quality moving") == true)
        #expect(carriage?.contains("allowed penetration 0.150") == true)
    }

    @Test func listsAConvexHullByItsStoredPointsAndShell() {
        let lines = Self.cart.physicsReport
        #expect(lines.contains(
            "    shape convex hull, radius 3.500, 3 points, "
                + "bounds (-5.000, -20.000, -20.000) to (5.000, 20.000, 20.000)"
        ))
    }

    @Test func listsAJointOnceWithItsBodiesAndLimits() {
        let lines = Self.cart.physicsReport
        #expect(lines.contains("constraints: 1"))
        let joint = lines.filter { $0.hasPrefix("  constraint") }
        #expect(joint.count == 1)
        #expect(joint.first?.contains("limited hinge: Carriage to Wheel01") == true)
        #expect(joint.first?.contains("limits -40.000...40.000 degrees, friction 2.000") == true)
    }
}
