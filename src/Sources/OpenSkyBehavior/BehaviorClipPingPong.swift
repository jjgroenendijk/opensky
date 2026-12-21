// Ping-pong playback, clip mode 3: the clip plays to its end, back to its start, and on.
// See docs/skyrim/animation/behavior-clips.md.

import Foundation

/// Where one ping-pong update ends, and the stretches it played on the way.
nonisolated struct BehaviorPingPongStep: Equatable, Sendable {
    let time: Float
    /// The clip runs from its end toward its start.
    let playsBack: Bool
    let legs: [BehaviorClipLeg]

    /// The turns at a window edge.
    var turns: Int {
        legs.count - 1
    }

    /// A step longer than `longestRounds` there-and-back rounds drops the whole rounds.
    static let longestRounds: Float = 4

    /// Plays `advance` seconds on from `start`. A negative advance plays the other way.
    init(from start: Float, playsBack: Bool, advance: Float, length: Float) {
        var left = abs(advance)
        let round = 2 * length
        if left > round * Self.longestRounds {
            left = left.truncatingRemainder(dividingBy: round)
        }
        var back = playsBack != (advance < 0)
        var time = min(max(start, 0), length)
        var legs: [BehaviorClipLeg] = []
        repeat {
            let edge = back ? 0 : length
            let reach = min(left, abs(edge - time))
            let turns = reach < left
            let end = turns ? edge : (back ? time - reach : time + reach)
            legs.append(BehaviorClipLeg(start: time, end: end, countsEnd: turns))
            left -= reach
            time = end
            if left > 0 {
                back.toggle()
            }
        } while left > 0
        self.time = time
        self.playsBack = back != (advance < 0)
        self.legs = legs
    }
}
