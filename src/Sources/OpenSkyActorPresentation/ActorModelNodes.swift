// The nodes of a skeleton model that its Havok rig lacks, such as a dragon's saddle. No clip
// moves one: each keeps its rest under the nearest rig bone above it.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import simd

nonisolated public struct ActorModelNodes: Sendable {
    public struct Node: Equatable, Sendable {
        /// The rig bone the node hangs from.
        public let parent: String
        /// The node's rest in the parent's space.
        public let rest: NIFNodeTransform

        public init(parent: String, rest: NIFNodeTransform) {
            self.parent = parent
            self.rest = rest
        }
    }

    public static let empty = Self(nodes: [:])

    /// By lowercased name, because node names match without case.
    private let nodes: [String: Node]

    public init(nodes: [String: Node]) {
        self.nodes = Dictionary(nodes.map { ($0.key.lowercased(), $0.value) }) { first, _ in
            first
        }
    }

    /// The named nodes of `animation` outside `rigBones` that hang from one of them. A lag
    /// bone moves by itself, so it and the nodes below it are left out.
    public init(animation: NIFNodeAnimation, rigBones: Set<String>) {
        let lagging = Set(animation.controllers.lazy.filter(\.isLagBone).map(\.node))
        var found: [String: Node] = [:]
        for (index, node) in animation.nodes.enumerated() {
            guard
                let name = node.name?.lowercased(), found[name] == nil,
                node.name.map(rigBones.contains) == false,
                let anchor = Self.anchor(
                    of: index, in: animation, rigBones: rigBones, excluding: lagging
                )
            else { continue }
            found[name] = Node(parent: anchor.name, rest: anchor.rest)
        }
        nodes = found
    }

    public func node(named name: String) -> Node? {
        nodes[name.lowercased()]
    }

    /// The nearest rig bone above `node`, with `node`'s rest composed into its space; nil
    /// without one, or when `node` or a node on the way is in `excluded`.
    static func anchor(
        of node: Int, in animation: NIFNodeAnimation, rigBones: Set<String>,
        excluding excluded: Set<Int> = []
    ) -> (name: String, rest: NIFNodeTransform)? {
        guard !excluded.contains(node) else { return nil }
        var rest = animation.nodes[node].rest
        var current = animation.nodes[node].parent
        var depth = 0
        while let index = current, depth < 64, !excluded.contains(index) {
            let parent = animation.nodes[index]
            if let name = parent.name, rigBones.contains(name) {
                return (name, rest)
            }
            rest = parent.rest.composed(with: rest)
            current = parent.parent
            depth += 1
        }
        return nil
    }
}

nonisolated extension ActorAnimationPlayback {
    /// Where a bone of the rig or a node of the skeleton model is at `time`, in the actor's
    /// root frame.
    public func nodeTransform(named name: String, at time: Float) -> float4x4? {
        guard let pose = skeletonPose(at: time) else { return nil }
        if let bone = pose.matrix(ofBone: name) {
            return bone
        }
        guard let node = modelNodes.node(named: name) else { return nil }
        return pose.matrix(ofBone: node.parent).map { $0 * node.rest.matrix }
    }
}

nonisolated extension SkeletonPose {
    fileprivate func matrix(ofBone name: String) -> float4x4? {
        guard let index = bones.index(of: name), matrices.indices.contains(index)
        else { return nil }
        return matrices[index]
    }
}
