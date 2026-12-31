// The clips that start and end a path, and what the movement asks of an actor's idles and graph
// for them. See docs/skyrim/ai/path-animations.md.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// One passing idle of the Path Start or Path End action, with the motion of its clip in the
/// actor's frame.
nonisolated public struct NPCPathClip: Equatable, Sendable {
    public let event: String
    public let track: ClipTrack

    public init(event: String, track: ClipTrack) {
        self.event = event
        self.track = track
    }

    /// The root's flat speed at the clip's end, in units per second.
    var endSpeed: Float {
        let frame = min(ClipMotion.speedFrame, track.seconds)
        guard frame > 0 else { return 0 }
        return simd_distance(track.travel, track.offset(at: track.seconds - frame)) / frame
    }
}

/// How far the clip set of the chosen idle is.
nonisolated public enum NPCPathClipSet: Sendable {
    case missing
    case loading
    case ready
}

public struct NPCPathClipHooks {
    public typealias Candidates = (ReferenceKey, ReferenceMotionFacts) -> [NPCPathClip]?

    /// The Path Start idles that pass, with the actor's pathing values filled in for the
    /// conditions; nil while their motion loads.
    public var startClips: Candidates
    /// The same for Path End.
    public var endClips: Candidates
    /// Asks for the clip set of the chosen idle and tells how far it is.
    public var prepare: (ReferenceKey, String) -> NPCPathClipSet
    /// Lets that set go.
    public var release: (ReferenceKey) -> Void
    /// Sends the chosen idle's event; false when the graph does not take it.
    public var play: (ReferenceKey, String) -> Bool

    public init(
        startClips: @escaping Candidates = { _, _ in [] },
        endClips: @escaping Candidates = { _, _ in [] },
        prepare: @escaping (ReferenceKey, String) -> NPCPathClipSet = { _, _ in .ready },
        release: @escaping (ReferenceKey) -> Void = { _ in },
        play: @escaping (ReferenceKey, String) -> Bool
    ) {
        self.startClips = startClips
        self.endClips = endClips
        self.prepare = prepare
        self.release = release
        self.play = play
    }
}

/// How a walk turns to its goal facing, chosen on the way
/// (docs/skyrim/ai/path-animations.md#animation-at-the-end-of-a-path).
nonisolated enum NPCPathEndChoice: Equatable, Sendable {
    case normalTurn
    case clip(NPCPathClip)
}

/// What a walk leaves for the turn at its goal.
nonisolated struct NPCPathEndTurn: Equatable, Sendable {
    let choice: NPCPathEndChoice
    /// The goal facing as a yaw.
    let yaw: Float
    /// The goal, when the walk must end exactly there.
    let place: SIMD2<Float>?
    let goalRadius: Float
}
