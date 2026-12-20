// Text lines that describe a model's Havok physics: each rigid body, its shapes, and each
// constraint. `openskycli nif --physics` prints them. Fields: docs/skyrim/formats/nif-collision.md.

import Foundation
import simd

nonisolated extension NIFCollisionModel {
    /// One line per body, an indented line per shape, then one line per constraint. Mass,
    /// inertia, damping, and velocity limits keep Havok units; places are engine units and
    /// angles are degrees.
    public var physicsReport: [String] {
        var lines = ["rigid bodies: \(bodies.count)"]
        for body in bodies {
            lines.append(Self.line(for: body))
            for shape in body.shapes {
                lines.append("    shape " + Self.line(for: shape))
            }
        }
        let joints = constraints
        lines.append("constraints: \(joints.count)")
        for joint in joints {
            let names = boneNames(of: joint)
            lines.append(
                "  constraint block \(joint.block) \(Self.name(of: joint.type)): "
                    + "\(names.a ?? "block \(joint.entityA)") to "
                    + "\(names.b ?? "block \(joint.entityB)"); "
                    + Self.describe(joint.data)
            )
        }
        return lines
    }

    private static func line(for body: NIFCollisionBody) -> String {
        let dynamics = body.dynamics
        let inertia = dynamics.inertiaTensor
        let motion = dynamics.motionSystem.map { "\($0)" } ?? "raw \(dynamics.rawMotionSystem)"
        let quality = dynamics.qualityType.map { "\($0)" } ?? "raw \(dynamics.rawQualityType)"
        return "  body block \(body.bodyBlock) node \(body.targetName ?? "<unnamed>"): "
            + "layer \(body.worldFilter.layer), mass \(number(dynamics.mass)), "
            + "centre of mass \(vector(dynamics.centerOfMass)), "
            + "inertia diagonal \(vector(SIMD3(inertia[0][0], inertia[1][1], inertia[2][2]))), "
            + "damping linear \(number(dynamics.linearDamping)) "
            + "angular \(number(dynamics.angularDamping)), "
            + "friction \(number(dynamics.friction)), "
            + "restitution \(number(dynamics.restitution)), "
            + "max velocity linear \(number(dynamics.maxLinearVelocity)) "
            + "angular \(number(dynamics.maxAngularVelocity)), "
            + "motion \(motion), quality \(quality), "
            + "allowed penetration \(number(dynamics.penetrationDepth))"
    }

    private static func line(for shape: NIFCollisionShape) -> String {
        let radius = "radius \(number(shape.convexRadius))"
        switch shape.geometry {
        case let .convexVertices(_, hullIndices):
            guard let first = shape.storedPoints.first else {
                return "convex hull, \(radius), \(hullIndices.count / 3) faces"
            }
            let low = shape.storedPoints.reduce(first) { simd_min($0, $1) }
            let high = shape.storedPoints.reduce(first) { simd_max($0, $1) }
            return "convex hull, \(radius), \(shape.storedPoints.count) points, "
                + "bounds \(vector(low)) to \(vector(high))"
        case let .box(halfExtents):
            return "box, \(radius), half extents \(vector(halfExtents))"
        case let .sphere(sphereRadius):
            return "sphere, radius \(number(sphereRadius))"
        case let .capsule(first, second, capsuleRadius):
            return "capsule, radius \(number(capsuleRadius)), from \(vector(first)) "
                + "to \(vector(second))"
        case let .triangleSoup(vertices, indices):
            return "triangle mesh, \(vertices.count) points, \(indices.count / 3) triangles"
        }
    }

    private static func describe(_ data: NIFConstraintData) -> String {
        switch data {
        case let .malleable(strength, wrapped):
            "malleable strength \(number(strength)) over " + describe(wrapped)
        case let .breakable(threshold, removed, wrapped):
            "breakable at \(number(threshold))\(removed ? ", removed when broken" : "")"
                + " over " + describe(wrapped)
        case let .ballAndSocket(joint):
            "pivots \(vector(joint.pivotA)) and \(vector(joint.pivotB))"
        case let .stiffSpring(joint):
            "pivots \(vector(joint.pivotA)) and \(vector(joint.pivotB)), "
                + "length \(number(joint.length))"
        case let .hinge(joint):
            frames(joint.frameA, joint.frameB)
        case let .limitedHinge(joint):
            frames(joint.frameA, joint.frameB)
                + ", limits \(degrees(joint.minAngle))...\(degrees(joint.maxAngle)) degrees, "
                + "friction \(number(joint.maxFriction))"
        case let .ragdoll(joint):
            "pivots \(vector(joint.frameA.pivot)) and \(vector(joint.frameB.pivot)), "
                + "twist axes \(vector(joint.frameA.twist)) and \(vector(joint.frameB.twist)), "
                + "cone \(degrees(joint.coneMaxAngle)), "
                + "plane \(degrees(joint.planeMinAngle))...\(degrees(joint.planeMaxAngle)), "
                + "twist \(degrees(joint.twistMinAngle))...\(degrees(joint.twistMaxAngle)) "
                + "degrees, friction \(number(joint.maxFriction))"
        case let .prismatic(joint):
            "pivots \(vector(joint.frameA.pivot)) and \(vector(joint.frameB.pivot)), "
                + "sliding axes \(vector(joint.frameA.sliding)) and "
                + "\(vector(joint.frameB.sliding)), "
                + "limits \(number(joint.minDistance))...\(number(joint.maxDistance)), "
                + "friction \(number(joint.friction))"
        }
    }

    private static func frames(
        _ frameA: NIFConstraintHingeFrame, _ frameB: NIFConstraintHingeFrame
    ) -> String {
        "pivots \(vector(frameA.pivot)) and \(vector(frameB.pivot)), "
            + "axes \(vector(frameA.axis)) and \(vector(frameB.axis))"
    }

    private static func name(of type: NIFConstraintType) -> String {
        switch type {
        case .ballAndSocket: "ball and socket"
        case .hinge: "hinge"
        case .limitedHinge: "limited hinge"
        case .prismatic: "prismatic"
        case .ragdoll: "ragdoll"
        case .stiffSpring: "stiff spring"
        case .malleable: "malleable"
        }
    }

    private static func number(_ value: Float) -> String {
        unsafe String(format: "%.3f", value)
    }

    private static func degrees(_ radians: Float) -> String {
        number(radians * 180 / .pi)
    }

    private static func vector(_ value: SIMD3<Float>) -> String {
        "(\(number(value.x)), \(number(value.y)), \(number(value.z)))"
    }
}
