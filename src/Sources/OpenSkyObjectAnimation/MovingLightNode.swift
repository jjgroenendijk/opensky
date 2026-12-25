// The node of a light's model that holds the light, when the model's animation moves it
// (docs/skyrim/formats/lighting.md#placed-lights-refr).

import Foundation
public import OpenSkyFormatsMesh
public import simd

nonisolated public struct MovingLightNode: Sendable {
    public let node: Int
    /// The reference's placement replaces the root's own transform.
    private let rootInverse: float4x4

    /// Nil when the mesh has no such node, or when neither it nor a node above it is in `moved`.
    init?(animation: NIFNodeAnimation, moved: Set<Int>) {
        let nodes = animation.nodes
        guard
            let light = nodes.firstIndex(where: {
                $0.name?.caseInsensitiveCompare(NIFNodeHierarchy.lightNodeName) == .orderedSame
            })
        else { return nil }
        var isMoved = moved.contains(light)
        var root = light
        var steps = 0
        while let parent = nodes[root].parent, steps < 64 {
            root = parent
            isMoved = isMoved || moved.contains(root)
            steps += 1
        }
        guard isMoved, nodes[root].rest.scale != 0 else { return nil }
        node = light
        rootInverse = nodes[root].rest.matrix.inverse
    }

    /// The node in the mesh's own space, as the animation poses it now.
    public func transform(_ animator: NIFNodeAnimator) -> float4x4 {
        rootInverse * animator.modelTransform(of: node).matrix
    }
}
