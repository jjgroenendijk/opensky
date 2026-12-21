import Foundation
public import OpenSkyBehavior
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import simd
import Synchronization

/// Which way an idle reached its clip.
nonisolated public enum IdleServedPath: Equatable, Sendable {
    /// The event's transition in the behavior graph led to the clip.
    case graphEvent(behaviorFiles: [String])
    /// No transition names the event; a clip file named after it exists.
    case namedClip
    case none(IdlePlaybackMiss)
}

nonisolated public enum IdlePlaybackMiss: Equatable, Sendable {
    case noEvent
    /// The graph has no transition on the event and no clip carries its name.
    case eventNotInGraph
    /// The graph names a clip that the install does not have.
    case clipMissing(String)
}

/// The prop an idle shows, or why it shows none.
nonisolated public enum IdleProp: Equatable, Sendable {
    case attached(editorID: String, modelPath: String, bone: String)
    case none
    case modelMissing(editorID: String)
    /// The model names no `Prn` parent bone.
    case noBone(editorID: String)
}

/// An `ANIO` a clip annotation names, such as `AnimObjDraw.AnimObjectSkeletonKey`.
nonisolated public struct IdleAnimationObject: Equatable, Sendable {
    public let editorID: String
    public let prop: IdleProp
    /// The `BNAM` event that takes the object off again.
    public let unloadEvent: String?

    public init(
        editorID: String,
        prop: IdleProp,
        unloadEvent: String?
    ) {
        self.editorID = editorID
        self.prop = prop
        self.unloadEvent = unloadEvent
    }
}

nonisolated public struct IdlePlaybackPlan: Equatable, Sendable {
    public let event: String?
    public let path: IdleServedPath
    /// The clip's path in the virtual file system, nil when nothing plays.
    public let clipPath: String?
    public let prop: IdleProp
    /// What the graph's state sends as the idle starts and ends, such as `ExitCartEnd`.
    public var notify = BehaviorStateNotify()
    /// The state's clip loops, so the idle holds until another one replaces it.
    public var loops = false
    /// The graph state the event enters; nil when the clip was found by name.
    public var state: String?
    /// Events the clip's generator raises, such as `KillActor`.
    public var triggers: [BehaviorClipTriggerEvent] = []
    /// Clips that play after the first one, each a path in the virtual file system.
    public var followUps: [IdlePlanSegment] = []
    /// Where the actor's graph is when the chain ends.
    public var position: BehaviorStatePosition?
    /// The objects the clips' annotations show while they play.
    public var animationObjects: [IdleAnimationObject] = []
    /// How the first clip moves the actor, such as a chair exit stepping it aside.
    public var rootMotion: AnimationRootMotion?
    /// The first clip's triggers that take the graph out of the state, such as the one near
    /// the end of a cart exit clip. Without a live graph the idle ends at the first of them.
    public var leavingTriggers: [BehaviorClipTriggerEvent] = []
    /// The travel of every clip the event blends, weighted the way the graph's variables
    /// weigh them. Nil when the plan was asked without variables.
    public var blendedTravel: IdleClipTravel?

    /// Seconds into a first clip of `duration` at which the graph leaves the state, or nil
    /// when no trigger fires before `planned` seconds.
    public func leaveTime(
        clipDuration duration: Float,
        before planned: Float = .infinity
    ) -> Float? {
        leavingTriggers.map { $0.seconds(inClipOf: duration) }.min().flatMap {
            $0 < planned ? $0 : nil
        }
    }

    /// Every clip path the plan plays, in order.
    public var clipPaths: [String] {
        (clipPath.map { [$0] } ?? []) + followUps.map(\.clipPath)
    }

    public init(
        event: String?,
        path: IdleServedPath,
        clipPath: String?,
        prop: IdleProp,
        notify: BehaviorStateNotify = BehaviorStateNotify(),
        loops: Bool = false,
        state: String? = nil,
        triggers: [BehaviorClipTriggerEvent] = [],
        followUps: [IdlePlanSegment] = [],
        position: BehaviorStatePosition? = nil,
        animationObjects: [IdleAnimationObject] = [],
        rootMotion: AnimationRootMotion? = nil
    ) {
        self.event = event
        self.path = path
        self.clipPath = clipPath
        self.prop = prop
        self.notify = notify
        self.loops = loops
        self.state = state
        self.triggers = triggers
        self.followUps = followUps
        self.position = position
        self.animationObjects = animationObjects
        self.rootMotion = rootMotion
    }
}

/// Where a clip, or a blend of clips, moves the actor's root by the time it ends.
nonisolated public struct IdleClipTravel: Equatable, Sendable {
    public let travel: SIMD3<Float>
    public let seconds: Float
    /// The heading change over the clip, counter-clockwise positive.
    public var turn: Float = 0
    /// The root's flat speed over the clip's last frame, in units per second.
    public var endSpeed: Float = 0

    public init(travel: SIMD3<Float>, seconds: Float) {
        self.travel = travel
        self.seconds = seconds
    }

    public init(_ motion: AnimationRootMotion) {
        self.init(travel: motion.offset(at: motion.duration), seconds: motion.duration)
        turn = motion.yaw(at: motion.duration)
        let frame = min(Self.endFrame, motion.duration)
        if frame > 0 {
            let last = motion.offset(at: motion.duration) - motion.offset(
                at: motion.duration - frame
            )
            endSpeed = simd_length(SIMD2(last.x, last.y)) / frame
        }
    }

    static let endFrame: Float = 1.0 / 30
}

/// One clip that a plan plays after its first.
nonisolated public struct IdlePlanSegment: Equatable, Sendable {
    public let clipPath: String
    public let loops: Bool
    public let triggers: [BehaviorClipTriggerEvent]

    public init(
        clipPath: String,
        loops: Bool,
        triggers: [BehaviorClipTriggerEvent]
    ) {
        self.clipPath = clipPath
        self.loops = loops
        self.triggers = triggers
    }
}
