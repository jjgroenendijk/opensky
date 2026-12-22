// The physics lines `openskycli nif --physics` prints, over a synthetic cart: a body with a
// convex wheel hull and one limited hinge (docs/skyrim/formats/nif-collision.md).

import Foundation
@testable import OpenSkyFormatsMesh
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFPhysicsReportTests {
    private static func dynamics(mass: Float, raw: UInt8? = nil) -> NIFRigidBodyDynamics {
        NIFRigidBodyDynamics(
            mass: mass, inertiaTensor: float3x3(diagonal: SIMD3(1, 2, 3)),
            centerOfMass: SIMD3(0, 0, 10), linearVelocity: .zero, angularVelocity: .zero,
            linearDamping: 0.1, angularDamping: 0.05, timeFactor: 1, gravityFactor: 1,
            friction: 0.5, rollingFrictionMultiplier: 0, restitution: 0.4,
            maxLinearVelocity: 104.4, maxAngularVelocity: 31.57, penetrationDepth: 0.15,
            rawMotionSystem: raw ?? NIFMotionSystem.dynamic.rawValue, rawDeactivatorType: 1,
            rawSolverDeactivation: 1, rawQualityType: raw ?? NIFCollisionQuality.moving.rawValue
        )
    }

    private static func body(
        block: Int, name: String?, mass: Float, shapes: [NIFCollisionShape],
        constraints: [NIFCollisionConstraint] = [], raw: UInt8? = nil
    ) -> NIFCollisionBody {
        let filter = NIFCollisionFilter(layer: 4, flags: 0, group: 0)
        return NIFCollisionBody(
            targetBlock: Int32(block - 1), targetName: name, bodyBlock: block,
            carrier: .collisionObject, collisionObjectFlags: 0x81, worldFilter: filter,
            rigidBodyFilter: filter, entityResponse: 1, rigidBodyResponse: 1,
            dynamics: dynamics(mass: mass, raw: raw), constraints: constraints, bodyFlags: 0,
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

    /// The top bit of the layer byte is no part of the layer.
    @Test func theLayerIsTheBodysOwnFilter() {
        #expect(Self.cart.bodies.map(\.collisionLayer) == [4, 4])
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

    private static func shape(_ geometry: NIFCollisionGeometry) -> NIFCollisionShape {
        NIFCollisionShape(
            transform: matrix_identity_float4x4, geometry: geometry, convexRadius: 1,
            storedPoints: []
        )
    }

    private static func joint(_ block: Int, _ data: NIFConstraintData) -> NIFCollisionConstraint {
        NIFCollisionConstraint(block: block, entityA: 2, entityB: 77, priority: 1, data: data)
    }

    /// One body with every other shape and every other joint, its far ends on no body.
    private static var workshop: NIFCollisionModel {
        let hingeFrame = NIFConstraintHingeFrame(
            axis: SIMD3(0, 0, 1), perpAxis1: SIMD3(1, 0, 0), perpAxis2: SIMD3(0, 1, 0),
            pivot: .zero
        )
        let ragdollFrame = NIFConstraintRagdollFrame(
            twist: SIMD3(1, 0, 0), plane: SIMD3(0, 1, 0), motor: .zero, pivot: SIMD3(0, 0, 5)
        )
        let railFrame = NIFConstraintPrismaticFrame(
            sliding: SIMD3(0, 0, 1), rotation: SIMD3(1, 0, 0), plane: SIMD3(0, 1, 0), pivot: .zero
        )
        let joints = [
            joint(10, .ballAndSocket(NIFBallAndSocketConstraint(pivotA: .zero, pivotB: .zero))),
            joint(11, .malleable(strength: 0.5, wrapped: .stiffSpring(NIFStiffSpringConstraint(
                pivotA: .zero, pivotB: SIMD3(0, 0, 1), length: 8
            )))),
            joint(12, .breakable(
                threshold: 30, removedWhenBroken: true,
                wrapped: .hinge(NIFHingeConstraint(frameA: hingeFrame, frameB: hingeFrame))
            )),
            joint(13, .ragdoll(NIFRagdollConstraint(
                frameA: ragdollFrame, frameB: ragdollFrame, coneMaxAngle: .pi / 2,
                planeMinAngle: -.pi / 4, planeMaxAngle: .pi / 4, twistMinAngle: 0,
                twistMaxAngle: .pi, maxFriction: 1, motor: .none
            ))),
            joint(14, .prismatic(NIFPrismaticConstraint(
                frameA: railFrame, frameB: railFrame, minDistance: -2, maxDistance: 6,
                friction: 0, motor: .none
            )))
        ]
        let bench = body(
            block: 2, name: nil, mass: 5,
            shapes: [
                shape(.box(halfExtents: SIMD3(1, 2, 3))), shape(.sphere(radius: 4)),
                shape(.capsule(first: .zero, second: SIMD3(0, 0, 9), radius: 2)),
                shape(.triangleSoup(vertices: [.zero, .zero, .zero], indices: [0, 1, 2])),
                shape(.convexVertices(vertices: [], hullIndices: [0, 1, 2, 0, 2, 1]))
            ],
            constraints: joints, raw: 99
        )
        return NIFCollisionModel(
            bodies: [bench], unsupportedReachableBlocks: [:], decodeFailures: []
        )
    }

    @Test func listsEveryOtherShapeAndJoint() {
        let lines = Self.workshop.physicsReport
        #expect(lines.contains { $0.contains("node <unnamed>") && $0.contains("motion raw 99") })
        #expect(lines.contains("    shape box, radius 1.000, half extents (1.000, 2.000, 3.000)"))
        #expect(lines.contains("    shape sphere, radius 4.000"))
        #expect(lines.contains(
            "    shape capsule, radius 2.000, from (0.000, 0.000, 0.000) to (0.000, 0.000, 9.000)"
        ))
        #expect(lines.contains("    shape triangle mesh, 3 points, 1 triangles"))
        #expect(lines.contains("    shape convex hull, radius 1.000, 2 faces"))
        let joints = lines.filter { $0.hasPrefix("  constraint") }
        #expect(joints.count == 5)
        #expect(joints.allSatisfy { $0.contains("to block 77") })
        #expect(joints.contains { $0.contains("ball and socket") })
        #expect(joints.contains { $0.contains("malleable strength 0.500 over pivots") })
        #expect(joints.contains { $0.contains("length 8.000") })
        #expect(joints.contains { $0.contains("breakable at 30.000, removed when broken over") })
        #expect(joints.contains { $0.contains("cone 90.000, plane -45.000...45.000") })
        #expect(joints.contains { $0.contains("limits -2.000...6.000, friction 0.000") })
    }
}
