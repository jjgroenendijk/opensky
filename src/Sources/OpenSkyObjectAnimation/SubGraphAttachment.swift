// What a sub-graph is attached to, and what it reads from its actor. The game treats the
// graphs of the art objects and armour addons on an actor as the actor's sub-graphs
// (docs/skyrim/animation/effect-graphs.md).

import OpenSkyActorPresentation
public import OpenSkyBehavior
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// One live model whose graph may run as a sub-graph.
nonisolated public struct AttachedSubGraph: Equatable, Sendable {
    public let id: SubGraphID
    public let anchor: SubGraphAnchor
    public let name: String
    public let modelPath: String
    /// The casting hand the model is on; nil for a model on no hand.
    public let hand: SubGraphHand?
    /// Graph variables its owner writes before every step.
    public var variables: [String: Float] = [:]

    public init(
        id: SubGraphID, anchor: SubGraphAnchor, name: String, modelPath: String,
        hand: SubGraphHand? = nil
    ) {
        self.id = id
        self.anchor = anchor
        self.name = name
        self.modelPath = modelPath
        self.hand = hand
    }

    public var actor: ReferenceKey? {
        guard case let .actor(key) = anchor else { return nil }
        return key
    }
}

nonisolated public enum SubGraphHand: Equatable, Sendable {
    case left
    case right

    /// The hand whose magic node is `node`, such as `NPC R MagicNode [RMag]`.
    public init?(magicNode node: String) {
        if node.contains("[RMag]") {
            self = .right
        } else if node.contains("[LMag]") {
            self = .left
        } else {
            return nil
        }
    }
}

/// The actor a sub-graph runs on, as the graph reads it before each step.
public struct SubGraphCharacter {
    public let context: BehaviorCharacterContext
    /// The actor's own graph variables; nil when the actor runs no graph.
    public let variables: BehaviorVariableStore?
    /// The rig and pose buffer an armour addon's graph moves; nil when no graph poses it.
    public let rig: SubGraphActorRig?
    /// The live `fCastStrength` channel: Ward Power over the ward cap, 0 with no ward.
    public let castStrength: Float

    public init(
        context: BehaviorCharacterContext,
        variables: BehaviorVariableStore?,
        rig: SubGraphActorRig? = nil,
        castStrength: Float = 0
    ) {
        self.context = context
        self.variables = variables
        self.rig = rig
        self.castStrength = castStrength
    }
}

/// The actor's skeleton and the buffer its own graph publishes its pose to.
public struct SubGraphActorRig {
    public let skeleton: BehaviorSkeleton
    public let pose: SkinnedPoseBuffer

    public init(skeleton: BehaviorSkeleton, pose: SkinnedPoseBuffer) {
        self.skeleton = skeleton
        self.pose = pose
    }
}
