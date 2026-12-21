// The way one update took through a clip, and which marks it passed.
// See docs/skyrim/animation/behavior-clips.md.

import Foundation

/// One stretch of a clip an update played, in window seconds. A stretch that plays back has
/// its `end` before its `start`.
nonisolated struct BehaviorClipLeg: Equatable, Sendable {
    let start: Float
    let end: Float
    /// A loop, a turn, or the end of a play-once clip follows, so a mark at `end` counts.
    var countsEnd = false

    var playsBack: Bool {
        end < start
    }

    /// The earlier time counts and the later one does not, whichever way the clip plays. So
    /// a mark at the clip's end is passed once at a turn, and one at its start twice.
    func passes(_ point: Float) -> Bool {
        if point >= min(start, end), point < max(start, end) {
            return true
        }
        return countsEnd && !playsBack && point == end
    }
}

nonisolated struct BehaviorClipTravel: Equatable, Sendable {
    var legs: [BehaviorClipLeg]
    /// The window edges a looping clip passed, below 0 when it plays backwards.
    var loops = 0
    /// The cycles the clip had ended before this update.
    var cyclesBefore = 0
    /// A ping-pong clip.
    var turns = false

    /// An update that loops more often than this raises no more marks.
    static let mostLoopLegs = 8

    /// Straight on, or a jump to a time set from outside. Going back raises nothing.
    static func direct(from start: Float, to end: Float, endsClip: Bool = false) -> Self {
        Self(
            legs: end > start
                ? [BehaviorClipLeg(start: start, end: end, countsEnd: endsClip)] : []
        )
    }

    /// Past the window edge and in again at the other, `loops` times.
    static func looped(_ loops: Int, from start: Float, to end: Float, length: Float) -> Self {
        var legs: [BehaviorClipLeg] = []
        if loops > 0 {
            legs.append(BehaviorClipLeg(start: start, end: length, countsEnd: true))
            for _ in 1 ..< min(loops, mostLoopLegs) {
                legs.append(BehaviorClipLeg(start: 0, end: length, countsEnd: true))
            }
            legs.append(BehaviorClipLeg(start: 0, end: end))
        }
        return Self(legs: legs, loops: loops)
    }

    /// How often the update passed `point`. An acyclic trigger has its own clock: in a loop it
    /// runs on past the first cycle, and in a ping-pong clip it runs back with the clip and
    /// raises nothing on the way.
    func passes(_ point: Float, acyclic: Bool = false) -> Int {
        guard point.isFinite else { return 0 }
        return legs.enumerated().count(where: { index, leg in
            guard leg.passes(point) else { return false }
            guard acyclic else { return true }
            return turns ? !leg.playsBack : cyclesBefore + index == 0
        })
    }
}
