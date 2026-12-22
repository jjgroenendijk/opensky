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

    public init(child: UInt32, parent: UInt32, node: String, parentPlacement: float4x4) {
        self.child = child
        self.parent = parent
        self.node = node
        self.parentPlacement = parentPlacement
    }

    /// The world move of the child when the node goes from `attachedNode`, its pose when the
    /// child attached, to `posedNode`, both in the model frame.
    public func childDelta(attachedNode: float4x4, posedNode: float4x4) -> float4x4 {
        parentPlacement * posedNode * attachedNode.inverse * parentPlacement.inverse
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

/// Remembers each child's node pose from the first frame both sides are loaded, so the child
/// keeps its placed position then, whatever pose the parent's animation is in.
nonisolated public struct AttachedReferenceFollower: Sendable {
    private struct Attached {
        let reference: CellAttachedReference
        let node: float4x4
    }

    private var attached: [UInt32: Attached] = [:]

    public init() {}

    /// Each child whose parent's node is posed now. A parent that poses no such node,
    /// such as one that is not animated, leaves its children where they were placed. A
    /// child missing from `attachments` lets go, and attaches anew when it is back.
    public mutating func moves(
        _ attachments: [CellAttachedReference],
        posedNode: (_ parent: UInt32, _ node: String) -> float4x4?
    ) -> [UInt32: AttachedReferenceMove] {
        var moves: [UInt32: AttachedReferenceMove] = [:]
        var held: [UInt32: Attached] = [:]
        for attachment in attachments {
            guard let posed = posedNode(attachment.parent, attachment.node) else { continue }
            var hold = Attached(reference: attachment, node: posed)
            if let known = attached[attachment.child], known.reference == attachment {
                hold = known
            }
            held[attachment.child] = hold
            moves[attachment.child] = AttachedReferenceMove(
                parent: attachment.parent,
                delta: attachment.childDelta(attachedNode: hold.node, posedNode: posed)
            )
        }
        attached = held
        return moves
    }
}
