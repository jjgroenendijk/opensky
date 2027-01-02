// A synthetic cart with the layout of docs/skyrim/world/cart-tow-rig.md: a carriage, a
// front bar on a turntable, and four wheels on hinges.

@testable public import OpenSkyFormatsMesh
@testable public import OpenSkyPhysics
public import simd

public enum CartRigFixture {
    private struct Hub {
        let name: String
        let place: SIMD3<Float>
        let radius: Float
    }

    private struct Part {
        let name: String
        let block: Int
        let place: SIMD3<Float>
    }

    private struct Weight {
        let mass: Float
        let inertia: SIMD3<Float>
        var center = SIMD3<Float>.zero
    }

    private static let hubs = [
        Hub(name: "WheelBackLeft", place: SIMD3(-72, -215, 55.4), radius: 55.4),
        Hub(name: "WheelBackRight", place: SIMD3(74, -215, 55.4), radius: 55.4),
        Hub(name: "WheelFrontLeft", place: SIMD3(-73, 0, 47), radius: 47),
        Hub(name: "WheelFrontRight", place: SIMD3(80, 0, 47), radius: 47)
    ]
    private static let turntable = SIMD3<Float>(0, 0, 52.7)
    private static let (carriageBlock, barBlock, firstWheelBlock) = (1, 2, 3)

    /// `HorseSpine2` at `place`. In the bind pose the line of the hitch, its Y axis tilted by
    /// 10 degrees, is about vertical.
    public static func horseBone(at place: SIMD3<Float>) -> float4x4 {
        var bone = float4x4(simd_quatf(angle: 80 * .pi / 180, axis: SIMD3(1, 0, 0)))
        bone.columns.3 = SIMD4(place, 1)
        return bone
    }

    public static func definition() -> CartRigDefinition? {
        CartRigDefinition(model: model())
    }

    public static func model(hasTurntable: Bool = true) -> NIFCollisionModel {
        let wheels = hubs.enumerated().map { index, hub in
            let isFront = index > 1
            let owner = isFront ? barBlock : carriageBlock
            let pivot = isFront ? hub.place - turntable : hub.place
            return body(
                Part(name: hub.name, block: firstWheelBlock + index, place: hub.place),
                weight: Weight(mass: 150, inertia: SIMD3(64, 33, 33)),
                shape: wheel(radius: hub.radius),
                constraints: [NIFCollisionConstraint(
                    block: 20 + index, entityA: Int32(firstWheelBlock + index),
                    entityB: Int32(owner), priority: 1,
                    data: .hinge(NIFHingeConstraint(
                        frameA: frame(axis: SIMD3(1, 0, 0), side: SIMD3(0, 1, 0), at: .zero),
                        frameB: frame(axis: SIMD3(1, 0, 0), side: SIMD3(0, 1, 0), at: pivot)
                    ))
                )]
            )
        }
        let bar = body(
            Part(name: "FrontBar", block: barBlock, place: turntable),
            weight: Weight(mass: 100, inertia: SIMD3(repeating: 93)),
            shape: box(half: SIMD3(68, 9, 10), at: .zero),
            constraints: hasTurntable ? [steering] : []
        )
        let carriage = body(
            Part(name: "Carriage", block: carriageBlock, place: .zero),
            weight: Weight(
                mass: 12000, inertia: SIMD3(19449, 7834, 23191), center: SIMD3(0, -98, 121)
            ),
            shape: box(half: SIMD3(58, 100, 30), at: SIMD3(0, -140, 110))
        )
        return NIFCollisionModel(
            bodies: [carriage, bar] + wheels, unsupportedReachableBlocks: [:], decodeFailures: []
        )
    }

    private static var steering: NIFCollisionConstraint {
        NIFCollisionConstraint(
            block: 10, entityA: Int32(barBlock), entityB: Int32(carriageBlock), priority: 1,
            data: .limitedHinge(NIFLimitedHingeConstraint(
                frameA: frame(axis: SIMD3(0, 0, 1), side: SIMD3(1, 0, 0), at: .zero),
                frameB: frame(axis: SIMD3(0, 0, 1), side: SIMD3(1, 0, 0), at: turntable),
                minAngle: -40 * .pi / 180, maxAngle: 40 * .pi / 180, maxFriction: 0.01,
                motor: .none
            ))
        )
    }

    private static func frame(
        axis: SIMD3<Float>, side: SIMD3<Float>, at pivot: SIMD3<Float>
    ) -> NIFConstraintHingeFrame {
        NIFConstraintHingeFrame(
            axis: axis, perpAxis1: side, perpAxis2: simd_cross(axis, side), pivot: pivot
        )
    }

    private static func body(
        _ part: Part, weight: Weight, shape: NIFCollisionShape,
        constraints: [NIFCollisionConstraint] = []
    ) -> NIFCollisionBody {
        let filter = NIFCollisionFilter(layer: 10, flags: 0, group: 0)
        return NIFCollisionBody(
            targetBlock: Int32(part.block), targetName: part.name, bodyBlock: part.block,
            carrier: .collisionObject, collisionObjectFlags: 0x81, worldFilter: filter,
            rigidBodyFilter: filter, entityResponse: 1, rigidBodyResponse: 1,
            dynamics: NIFRigidBodyDynamics(
                mass: weight.mass, inertiaTensor: float3x3(diagonal: weight.inertia),
                centerOfMass: weight.center, linearVelocity: .zero, angularVelocity: .zero,
                linearDamping: 0.1, angularDamping: 0.05, timeFactor: 1, gravityFactor: 1,
                friction: 0.5, rollingFrictionMultiplier: 0, restitution: 0.4,
                maxLinearVelocity: 104.4, maxAngularVelocity: 31.57, penetrationDepth: 0.15,
                rawMotionSystem: NIFMotionSystem.dynamic.rawValue, rawDeactivatorType: 1,
                rawSolverDeactivation: 1, rawQualityType: NIFCollisionQuality.moving.rawValue
            ),
            constraints: constraints, bodyFlags: 0, transform: translation(part.place),
            shapes: [shape]
        )
    }

    private static func box(half: SIMD3<Float>, at center: SIMD3<Float>) -> NIFCollisionShape {
        NIFCollisionShape(transform: translation(center), geometry: .box(halfExtents: half))
    }

    /// A 36-sided prism about the X axis, with a flat side down.
    private static func wheel(radius: Float) -> NIFCollisionShape {
        let sides = 36
        let corner = radius / cos(.pi / Float(sides))
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for side in 0 ..< sides {
            let angle = (Float(side) + 0.5) * 2 * .pi / Float(sides)
            for edge: Float in [-4, 4] {
                vertices.append(SIMD3(edge, corner * cos(angle), corner * sin(angle)))
            }
            let (here, next) = (UInt32(side * 2), UInt32((side + 1) % sides * 2))
            indices += [here, next + 1, here + 1, here, next, next + 1]
            if side > 0, side < sides - 1 {
                indices += [0, next, here, 1, here + 1, next + 1]
            }
        }
        return NIFCollisionShape(
            transform: matrix_identity_float4x4,
            geometry: .convexVertices(vertices: vertices, hullIndices: indices)
        )
    }

    private static func translation(_ offset: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(offset, 1)
        return matrix
    }
}
