// The root motion of a clip as it moves one actor, and when the game corrects it.
// See docs/skyrim/ai/path-animations.md#how-the-clip-moves-the-actor.

public import OpenSkyFormatsAnimation
import simd

/// The root track of a clip in the actor's own frame, +Y forward and +X right.
nonisolated public struct ClipTrack: Equatable, Sendable {
    /// Where the correction ends without a trigger, before the clip's end.
    static let endMargin: Float = 0.1

    public let motion: AnimationRootMotion
    /// The scale of the actor, which its travel grows with.
    public let scale: Float
    /// The seconds between which the correction runs.
    public let window: ClosedRange<Float>

    public init(_ motion: AnimationRootMotion, scale: Float = 1) {
        self.motion = motion
        self.scale = scale
        let end = motion.tweenEnd ?? motion.duration - Self.endMargin
        let last = min(max(end, 0), motion.duration)
        window = min(max(motion.tweenStart ?? 0, 0), last) ... last
    }

    public var seconds: Float {
        motion.duration
    }

    public var travel: SIMD2<Float> {
        offset(at: seconds)
    }

    /// Counter-clockwise positive.
    public var turn: Float {
        motion.yaw(at: seconds)
    }

    public func offset(at time: Float) -> SIMD2<Float> {
        let offset = rootOffset(at: time)
        return SIMD2(offset.x, offset.y)
    }

    /// The travel with its height.
    public func rootOffset(at time: Float) -> SIMD3<Float> {
        motion.offset(at: min(max(time, 0), seconds)) * scale
    }

    public func yaw(at time: Float) -> Float {
        motion.yaw(at: min(max(time, 0), seconds))
    }
}
