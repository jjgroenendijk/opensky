// The ragdoll pose a placed actor stores in `XRGD` and `XRGB`, laid over the animated
// skeleton. Format:
// docs/skyrim/formats/placed-references.md#how-the-game-uses-the-reference-extras.

import OpenSkyFormatsCore
public import simd

/// One `XRGD` entry: the body's filter part number, then its local pose.
nonisolated public struct RagdollStoredBone: Equatable, Sendable {
    public let part: UInt8
    public let position: SIMD3<Float>
    /// Euler radians, in the convention of a reference's rotation.
    public let rotation: SIMD3<Float>

    public init(part: UInt8, position: SIMD3<Float>, rotation: SIMD3<Float>) {
        self.part = part
        self.position = position
        self.rotation = rotation
    }
}

nonisolated public struct RagdollStoredPose: Equatable, Sendable {
    public let bones: [RagdollStoredBone]
    /// `XRGB`: the local rotation of the root's first child, applied before the bones.
    public let rootRotation: SIMD3<Float>?

    public init(bones: [RagdollStoredBone], rootRotation: SIMD3<Float>?) {
        self.bones = bones
        self.rootRotation = rootRotation
    }

    /// The actor-space bone matrices with the stored pose applied, or nil without entries.
    /// Entries go to the bodies in depth-first pre-order. A part number that does not
    /// match its body stops the pose there, and a body after the last entry keeps the
    /// animated pose.
    public func boneMatrices(
        animated: [float4x4], parents: [Int], definition: RagdollDefinition
    ) -> [float4x4]? {
        guard !bones.isEmpty, animated.count == parents.count else { return nil }
        let order = Self.preOrder(parents: parents)
        let bodyBones = Set(definition.bones.map(\.boneIndex))
        let bodies = order.filter(bodyBones.contains)
        let partOf = Dictionary(
            definition.bones.map { ($0.boneIndex, $0.bipedPart ?? 0) },
            uniquingKeysWith: { first, _ in first }
        )
        var locals = Self.locals(animated: animated, parents: parents)
        if
            let rootRotation, rootRotation != .zero,
            let child = order.first(where: { parents[$0] == order.first })
        {
            let translation = locals[child].columns.3
            var turned = MatrixMath.placement(position: .zero, rotation: rootRotation, scale: 1)
            turned.columns.3 = translation
            locals[child] = turned
        }
        for (entry, bone) in zip(bones, bodies) {
            guard partOf[bone] == entry.part else { break }
            locals[bone] = MatrixMath.placement(
                position: entry.position, rotation: entry.rotation, scale: 1
            )
        }
        return Self.worlds(locals: locals, parents: parents, order: order)
    }

    /// Bone indices in depth-first pre-order, children in index order.
    static func preOrder(parents: [Int]) -> [Int] {
        var children = [[Int]](repeating: [], count: parents.count)
        var roots: [Int] = []
        for (index, parent) in parents.enumerated() {
            if parents.indices.contains(parent) {
                children[parent].append(index)
            } else {
                roots.append(index)
            }
        }
        var order: [Int] = []
        var stack = roots.reversed() as [Int]
        while let next = stack.popLast() {
            order.append(next)
            stack += children[next].reversed()
        }
        return order
    }

    private static func locals(animated: [float4x4], parents: [Int]) -> [float4x4] {
        animated.indices.map { index in
            let parent = parents[index]
            guard animated.indices.contains(parent) else { return animated[index] }
            return animated[parent].inverse * animated[index]
        }
    }

    private static func worlds(locals: [float4x4], parents: [Int], order: [Int]) -> [float4x4] {
        var worlds = locals
        for index in order {
            let parent = parents[index]
            if worlds.indices.contains(parent) {
                worlds[index] = worlds[parent] * locals[index]
            }
        }
        return worlds
    }
}
