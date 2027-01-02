// A placed object with several moving bodies, such as a hanging sign or a plate of leeks: one
// body for each moving node, and the joints of its model.
// See docs/opensky/physics/dynamic-bodies.md#objects-with-joints.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
import simd

/// Which body of an object with joints a body is.
nonisolated public struct DynamicBodyPart: Equatable, Sendable {
    /// The place among the bodies of the object, which is also how a joint names it.
    public let index: Int
    /// The node that follows the body, lowercased.
    public let node: String
    /// The one body that the reference, and so the whole object, follows.
    public var movesReference = false
    /// The body hangs on the root node, so its pose is that of the reference.
    public var isOnRoot = false
    /// A fixed body at one end of a joint. It never moves and touches nothing here, because
    /// its shapes are in the static set.
    public var isAnchor = false
    /// The mass of the first body of the model, which limits a grab. A fixed one has none.
    public var firstBodyMass: Float = 0
    /// The scale of the reference, which the moves of the drawn parts divide out.
    public var scale: Float = 1

    public init(index: Int, node: String) {
        self.index = index
        self.node = node
    }
}

nonisolated public struct JointedPropDefinition: Sendable {
    /// The moving bodies, the one that moves the reference first, then the anchors.
    public let parts: [(part: DynamicBodyPart, body: DynamicBodyDefinition)]
    public let joints: [RagdollJointDefinition]

    /// Nil for a model with one moving body that moves the reference and has no joint, and
    /// for one with a moving body that the solver cannot hold or move.
    public init?(
        model: NIFCollisionModel, referenceScale: Float, materials: MaterialTypeIndex? = nil,
        forcesSimulation: Bool = false, simulates: (NIFCollisionBody) -> Bool
    ) {
        let moving = model.bodies.filter(simulates)
        let movingBlocks = Set(moving.map(\.bodyBlock))
        let joined = model.constraints.filter { joint in
            movingBlocks.contains(Int(joint.entityA)) || movingBlocks.contains(Int(joint.entityB))
        }
        let leads = { (body: NIFCollisionBody) in body.bodyBlock == model.leadingBody }
        let isOneBody = moving.count == 1 && moving.allSatisfy(leads) && joined.isEmpty
        guard !moving.isEmpty, !isOneBody, referenceScale > 0, referenceScale.isFinite
        else { return nil }
        let ends = Set(joined.flatMap { [Int($0.entityA), Int($0.entityB)] })
        let anchors = model.bodies.filter {
            ends.contains($0.bodyBlock) && !movingBlocks.contains($0.bodyBlock)
        }
        let firstBodyMass = moving.first { $0.bodyBlock == model.firstBody }?.dynamics.mass ?? 0
        var parts: [(part: DynamicBodyPart, body: DynamicBodyDefinition)] = []
        var places: [Int: (index: Int, placement: RagdollBodyPlacement)] = [:]
        let scaling = MatrixMath.scale(uniform: referenceScale)
        for body in moving.filter(leads) + moving.filter({ !leads($0) }) + anchors {
            let isAnchor = !movingBlocks.contains(body.bodyBlock)
            let definition = isAnchor ? .anchor : DynamicBodyDefinition(
                bodies: [body], referenceScale: referenceScale, materials: materials,
                forcesSimulation: forcesSimulation
            )
            guard let definition else { return nil }
            var part = DynamicBodyPart(
                index: parts.count, node: body.targetName?.lowercased() ?? ""
            )
            part.movesReference = !isAnchor && leads(body)
            part.isAnchor = isAnchor
            part.isOnRoot = body.targetBlock == 0
            part.scale = referenceScale
            part.firstBodyMass = firstBodyMass
            places[body.bodyBlock] = (part.index, RagdollBodyPlacement(
                matrix: scaling * body.transform, center: definition.centerOfMass
            ))
            parts.append((part, definition))
        }
        var joints: [RagdollJointDefinition] = []
        for constraint in joined {
            // A joint to a body the file does not hold keeps nothing in place.
            guard
                let first = places[Int(constraint.entityA)],
                let second = places[Int(constraint.entityB)], first.index != second.index
            else { continue }
            guard
                var joint = RagdollJointDefinition(
                    data: constraint.data.unwrapped, bodyA: first.index, bodyB: second.index,
                    placementA: first.placement, placementB: second.placement
                )
            else { return nil }
            joint.breakImpulse = constraint.data.breakThreshold
            joints.append(joint)
        }
        self.parts = parts
        self.joints = joints
    }
}

nonisolated extension DynamicBodyDefinition {
    /// A body so heavy that no joint moves it, without a shape.
    static var anchor: DynamicBodyDefinition? {
        DynamicBodyDefinition(volumes: [], mass: 1e12)
    }
}
