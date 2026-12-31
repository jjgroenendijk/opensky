// How a clip carries an actor from where it stands to a wanted place and heading: the clip's
// own travel and turn, plus a correction that is spread over the clip.
// See docs/skyrim/ai/path-animations.md#how-the-clip-moves-the-actor.

import Foundation
public import OpenSkyWorldInterface
import simd

/// A place on the ground and a yaw, counter-clockwise from +X.
nonisolated public struct ClipPlace: Equatable, Sendable {
    public var position: SIMD2<Float>
    public var yaw: Float

    public init(position: SIMD2<Float>, yaw: Float) {
        self.position = position
        self.yaw = yaw
    }

    /// Where `track` ends for an actor that starts it here.
    public func end(of track: ClipTrack) -> ClipPlace {
        ClipPlace(position: position + world(track.travel), yaw: yaw + track.turn)
    }

    /// `offset` in this place's own frame, as a vector of the world.
    func world(_ offset: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(cos(yaw), sin(yaw)) * offset.y + SIMD2(sin(yaw), -cos(yaw)) * offset.x
    }
}

nonisolated public struct ClipMotion: Equatable, Sendable {
    /// How the actor moves when the clip starts, and how it must move when it ends.
    public struct Flow: Equatable, Sendable {
        /// Units a second in the world.
        public var startVelocity = SIMD2<Float>.zero
        public var endVelocity = SIMD2<Float>.zero
        /// Radians a second.
        public var startTurnRate: Float = 0

        public init(
            startVelocity: SIMD2<Float> = .zero, endVelocity: SIMD2<Float> = .zero,
            startTurnRate: Float = 0
        ) {
            self.startVelocity = startVelocity
            self.endVelocity = endVelocity
            self.startTurnRate = startTurnRate
        }
    }

    /// The part of a clip its start and end speed are read over.
    static let speedFrame: Float = 1.0 / 30
    /// A clip whose travel and way are both longer than this is turned as a whole.
    static let aimedTravel: Float = 10
    /// How far an actor's speed may differ from the clip's, as a share of the clip's.
    static let speedShare: Float = 0.2
    static let leastSpeed: Float = 0.1
    /// An end turn rate below a degree a second counts as none.
    static let leastTurnRate: Float = .pi / 180

    public let track: ClipTrack
    public let start: ClipPlace
    public let wanted: ClipPlace
    /// How far the clip's travel is turned to point at the wanted place.
    private let aim: Float
    private let place: ClipCorrection<SIMD2<Float>>
    private let turn: ClipCorrection<Float>
    /// The speed the actor leaves the clip with, in units a second.
    public let endSpeed: Float
    public private(set) var elapsed: Float = 0

    /// Without a `flow`, as for a furniture entry, the correction starts and ends at rest and
    /// the clip's travel keeps its direction.
    public init(_ track: ClipTrack, from start: ClipPlace, to wanted: ClipPlace, flow: Flow?) {
        self.track = track
        self.start = start
        self.wanted = wanted
        let way = wanted.position - start.position
        let travel = start.world(track.travel)
        let isAimed = flow != nil
            && min(simd_length(way), simd_length(travel)) > Self.aimedTravel
        let aim = isAimed ? Self.angle(from: travel, to: way) : 0
        self.aim = aim

        let frame = min(Self.speedFrame, track.seconds)
        func speed(from first: Float, to last: Float) -> SIMD2<Float> {
            guard frame > 0 else { return .zero }
            let moved = start.world(track.offset(at: last) - track.offset(at: first))
            return Self.rotated(moved, by: aim) / frame
        }
        var ends = (start: SIMD2<Float>.zero, end: SIMD2<Float>.zero)
        var rates: (start: Float, end: Float) = (0, 0)
        var endSpeed: Float = 0
        if let flow, frame > 0 {
            let first = speed(from: 0, to: frame)
            let last = speed(from: track.seconds - frame, to: track.seconds)
            if simd_length(flow.startVelocity) > Self.leastSpeed {
                ends.start = Self.limited(flow.startVelocity, by: first) - first
            }
            let leaving = simd_length(flow.endVelocity) < Self.leastSpeed
                ? .zero : Self.limited(flow.endVelocity, by: last)
            ends.end = leaving - last
            endSpeed = simd_length(leaving)
            rates.start = flow.startTurnRate - track.yaw(at: frame) / frame
            let end = (track.turn - track.yaw(at: track.seconds - frame)) / frame
            rates.end = abs(end) < Self.leastTurnRate ? 0 : -end
        }
        self.endSpeed = endSpeed
        place = ClipCorrection(
            total: way - Self.rotated(travel, by: aim), start: ends.start, end: ends.end,
            window: track.window, seconds: track.seconds
        )
        turn = ClipCorrection(
            total: remainder(wanted.yaw - start.yaw - track.turn, 2 * .pi),
            start: rates.start, end: rates.end,
            window: track.window, seconds: track.seconds
        )
    }

    public var isFinished: Bool {
        elapsed >= track.seconds
    }

    /// Where the clip and its correction have the actor `time` seconds after the start.
    public func place(at time: Float) -> ClipPlace {
        let time = min(max(time, 0), track.seconds)
        let offset = Self.rotated(start.world(track.offset(at: time)), by: aim)
        return ClipPlace(
            position: start.position + offset + place.done(at: time),
            yaw: start.yaw + track.yaw(at: time) + turn.done(at: time)
        )
    }

    /// The part of `missing` that a correction from rest to rest has made up at `time`.
    static func corrected(_ missing: Float, by track: ClipTrack, at time: Float) -> Float {
        ClipCorrection(
            total: missing, start: 0, end: 0, window: track.window, seconds: track.seconds
        ).done(at: time)
    }

    /// Goes on by one frame: how far the actor moves in it, and the yaw it then has.
    public mutating func advance(by frameTime: Float) -> (step: SIMD2<Float>, yaw: Float) {
        let before = place(at: elapsed).position
        elapsed = min(elapsed + max(frameTime, 0), track.seconds)
        let now = place(at: elapsed)
        return (now.position - before, now.yaw)
    }

    /// `velocity`, or the clip's speed in its direction when the two speeds differ too much.
    private static func limited(
        _ velocity: SIMD2<Float>, by clip: SIMD2<Float>
    ) -> SIMD2<Float> {
        let (speed, own) = (simd_length(velocity), simd_length(clip))
        return abs(speed - own) > speedShare * own ? velocity * (own / speed) : velocity
    }

    private static func angle(from first: SIMD2<Float>, to second: SIMD2<Float>) -> Float {
        atan2(first.x * second.y - first.y * second.x, simd_dot(first, second))
    }

    private static func rotated(_ vector: SIMD2<Float>, by angle: Float) -> SIMD2<Float> {
        SIMD2(
            vector.x * cos(angle) - vector.y * sin(angle),
            vector.x * sin(angle) + vector.y * cos(angle)
        )
    }
}

/// The share of a clip that its data does not have: a cubic over the window, with a speed at
/// both ends. The end speed goes on after the window.
nonisolated private struct ClipCorrection<Value: ClipCorrected>: Equatable, Sendable {
    let total: Value
    let start: Value
    let end: Value
    let window: ClosedRange<Float>

    init(total: Value, start: Value, end: Value, window: ClosedRange<Float>, seconds: Float) {
        self.total = total - end * (seconds - window.upperBound)
        self.start = start
        self.end = end
        self.window = window
    }

    func done(at time: Float) -> Value {
        let length = window.upperBound - window.lowerBound
        let rest = end * max(time - window.upperBound, 0)
        guard length > 0 else { return time >= window.upperBound ? total + rest : total * 0 }
        let part = min(max((time - window.lowerBound) / length, 0), 1)
        let (square, cube) = (part * part, part * part * part)
        return total * (3 * square - 2 * cube)
            + start * (length * (part - 2 * square + cube))
            + end * (length * (cube - square)) + rest
    }
}

nonisolated private protocol ClipCorrected: Equatable, Sendable {
    static func + (first: Self, second: Self) -> Self
    static func - (first: Self, second: Self) -> Self
    static func * (value: Self, factor: Float) -> Self
}

nonisolated extension Float: ClipCorrected {}
nonisolated extension SIMD2<Float>: ClipCorrected {}
