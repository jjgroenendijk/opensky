// The joints of placed objects among the loose bodies.
// See docs/opensky/physics/dynamic-bodies.md#objects-with-joints.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import simd

/// One joint of an object in the world.
nonisolated struct PropJointID: Hashable, Sendable {
    let key: ReferenceKey
    let number: Int
}

/// The joints of every object, in the indices of the world's bodies.
nonisolated struct PropJoints: Sendable {
    var ids: [PropJointID] = []
    var joints: [RagdollJointDefinition] = []
    /// The index of the first body of each object, in the order of `ids`.
    var starts: [Int] = []
}

nonisolated extension DynamicBodyWorld {
    /// The game solves a joint 60 times a second, and compares one solve with the threshold.
    static let stepsPerBreakTest = 2

    /// The bodies of an object are neighbours in `bodies`, in the order of its parts.
    func currentPropJoints() -> PropJoints {
        var result = PropJoints()
        guard !props.isEmpty else { return result }
        for (start, body) in bodies.enumerated() where body.part?.index == 0 {
            for (number, joint) in props[body.key] ?? [:] {
                result.ids.append(PropJointID(key: body.key, number: number))
                result.joints.append(joint.moved(by: start))
                result.starts.append(start)
            }
        }
        return result
    }

    /// Gives the solver the joints of now. Their impulses start again after a change.
    mutating func prepareJoints() {
        let current = currentPropJoints()
        guard current.ids != propJoints.ids || current.starts != propJoints.starts else { return }
        propJoints = current
        contactScratch.joints = RagdollConstraintSolver.VelocityState(joints: current.joints)
        stepsSinceBreakTest = 0
    }

    /// Takes the joints that one solve of the game would have broken out of the world.
    mutating func breakOverloadedJoints() {
        guard !propJoints.ids.isEmpty else { return }
        stepsSinceBreakTest += 1
        guard stepsSinceBreakTest >= Self.stepsPerBreakTest else { return }
        stepsSinceBreakTest = 0
        let broken = contactScratch.joints.takeOverloaded()
        guard !broken.isEmpty else { return }
        for index in broken {
            let id = propJoints.ids[index]
            props[id.key]?.removeValue(forKey: id.number)
        }
        prepareJoints()
    }

    /// Keeps the joints of an object that is still here, and takes those of a new one.
    mutating func takeJoints(of placements: [DynamicBodyPlacement], known: Set<ReferenceKey>) {
        for placement in placements where !placement.joints.isEmpty {
            guard !known.contains(placement.key) || props[placement.key] == nil else { continue }
            props[placement.key] = Dictionary(
                uniqueKeysWithValues: placement.joints.enumerated().map { ($0.offset, $0.element) }
            )
        }
        dropLostJoints()
    }

    mutating func dropLostJoints() {
        guard !props.isEmpty else { return }
        let present = Set(bodies.map(\.key))
        props = props.filter { present.contains($0.key) }
    }

    /// The body of `key` nearest `point`. An object without joints has one.
    func nearestBody(of key: ReferenceKey, to point: SIMD3<Float>) -> Int? {
        bodies.indices.filter { bodies[$0].key == key && !bodies[$0].isAnchor }.min {
            simd_distance_squared(bodies[$0].position, point)
                < simd_distance_squared(bodies[$1].position, point)
        }
    }

    /// Where the parts of an object with joints are now: a move from the place the model gives
    /// each one, in the frame of the object, by lowercased node name. Nil for other objects.
    public func partMoves(of reference: FormID) -> [String: float4x4]? {
        let parts = bodies.filter { $0.reference == reference && $0.part != nil }
        guard let first = parts.first, let placed = placedPoses[first.key] else { return nil }
        let place = MatrixMath.translation(placed.position) * float4x4(placed.orientation)
        func live(_ body: DynamicBody) -> float4x4 {
            MatrixMath.translation(body.originPosition) * float4x4(body.orientation)
        }
        let root = first.part?.movesReference == true ? live(first) : place
        var moves: [String: float4x4] = [:]
        for body in parts {
            guard let part = body.part, !part.movesReference, !part.isAnchor else { continue }
            var move = root.inverse * live(body)
            move.columns.3 /= SIMD4(part.scale, part.scale, part.scale, 1)
            moves[part.node] = move
        }
        return moves
    }
}

nonisolated extension RagdollJointDefinition {
    /// The joint between the same bodies in a list where they start at `offset`.
    func moved(by offset: Int) -> RagdollJointDefinition {
        var moved = RagdollJointDefinition(
            bodyA: bodyA + offset, bodyB: bodyB + offset, frameA: frameA, frameB: frameB,
            limits: limits, maxFriction: maxFriction
        )
        moved.breakImpulse = breakImpulse
        return moved
    }
}
