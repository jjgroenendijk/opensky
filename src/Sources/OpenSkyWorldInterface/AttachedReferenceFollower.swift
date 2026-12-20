// A reference hung from another one (`REFR XATR`) moves with its parent's attach node.
// See docs/skyrim/formats/placed-references.md#attached-references.

public import simd

/// One child and the node of its parent it hangs from, as a cell build found them.
nonisolated public struct CellAttachedReference: Equatable, Sendable {
    public let child: UInt32
    public let parent: UInt32
    /// The attach node's name in the parent's model.
    public let node: String
    /// The parent's placement, which the node's model-frame transforms are relative to.
    public let parentPlacement: float4x4
    /// The node in the parent's model frame at rest, where the child was placed.
    public let nodeRest: float4x4

    public init(
        child: UInt32, parent: UInt32, node: String,
        parentPlacement: float4x4, nodeRest: float4x4
    ) {
        self.child = child
        self.parent = parent
        self.node = node
        self.parentPlacement = parentPlacement
        self.nodeRest = nodeRest
    }

    /// The world move of the child when the node stands at `posedNode` in the model frame.
    /// The child keeps its place relative to the node, as when it attached at rest.
    public func childDelta(posedNode: float4x4) -> float4x4 {
        parentPlacement * posedNode * nodeRest.inverse * parentPlacement.inverse
    }
}

/// How far an attached child has moved, and the parent it follows, so a move of the
/// parent itself carries the child too.
nonisolated public struct AttachedReferenceMove: Equatable, Sendable {
    public let parent: UInt32
    public let delta: float4x4

    public init(parent: UInt32, delta: float4x4) {
        self.parent = parent
        self.delta = delta
    }
}

nonisolated public enum AttachedReferenceFollower {
    /// Each child whose parent's node is posed now. A parent that poses no such node,
    /// such as one that is not animated, leaves its children where they were placed.
    public static func moves(
        _ attachments: [CellAttachedReference],
        posedNode: (_ parent: UInt32, _ node: String) -> float4x4?
    ) -> [UInt32: AttachedReferenceMove] {
        var moves: [UInt32: AttachedReferenceMove] = [:]
        for attachment in attachments {
            guard let posed = posedNode(attachment.parent, attachment.node) else { continue }
            moves[attachment.child] = AttachedReferenceMove(
                parent: attachment.parent, delta: attachment.childDelta(posedNode: posed)
            )
        }
        return moves
    }
}
