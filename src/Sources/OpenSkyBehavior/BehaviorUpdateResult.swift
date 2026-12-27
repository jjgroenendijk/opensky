// What one graph update gives its caller: the pose, the travel, and the events.

import Foundation
public import OpenSkyFormatsAnimation

/// What one update produced: the pose, the root travel kept beside it, and the
/// events the update saw. This is the contract items 14.4 through 14.6 consume.
nonisolated public struct BehaviorUpdateResult: Equatable, Sendable {
    /// Local TRS per skeleton bone. The root bone is left at its reference
    /// pose; its animated travel is in `rootMotion`. Only a paired clip that does not move
    /// its actor draws its root track here.
    public let bones: [HKABonePose]
    public let rootMotion: BehaviorRootMotion
    /// Events visible during this update, in the order they were raised.
    public let firedEvents: [BehaviorEvent]
    /// Clip annotations and child graph events this graph declares no event for. The
    /// engine still acts on them, such as `SoundPlay.<editor ID>` in any clip.
    public let unboundEvents: [String]
    /// Clip annotations this graph and its referenced graphs matched no event of their own
    /// for. The root warns about one the project's table knows (`ActorGraphDroppedEvents`).
    public var unmatchedAnnotations: [BehaviorUnmatchedEvent]
    /// The bones no generator set, for a graph that references this one.
    var unset = BehaviorUnsetBones()

    /// The pose this graph hands to a graph that references it.
    var pose: BehaviorPose {
        var pose = BehaviorPose(bones: bones, rootMotion: rootMotion)
        pose.unset = unset
        return pose
    }
}

/// A clip annotation its clip's own graph declares no event for.
nonisolated public struct BehaviorUnmatchedEvent: Equatable, Sendable {
    public let clipGenerator: String
    public let name: String
    /// The `hkbBehaviorGraph` name of the clip's own graph; empty when it has none.
    public let graph: String

    public init(clipGenerator: String, name: String, graph: String) {
        self.clipGenerator = clipGenerator
        self.name = name
        self.graph = graph
    }
}
