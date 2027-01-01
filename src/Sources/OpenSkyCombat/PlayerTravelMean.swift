// The speed a fighter counts on for the player: smoothed over the last second, and turned
// ahead while the player turns right.
// See docs/skyrim/combat/npc-aim.md#the-speed-of-the-target.

import Foundation
import simd

nonisolated struct PlayerTravelMean: Equatable, Sendable {
    private struct Entry: Equatable {
        let time: Float
        let velocity: SIMD3<Float>
    }

    static let interval: Float = 0.05
    static let memory: Float = 1
    /// A slower player counts as standing.
    static let standingSpeed: Float = 0.01
    /// The turn is taken this far ahead, in seconds.
    static let turnAhead: Float = 0.5
    static let largestTurn: Float = .pi / 2
    static let smallestTurn: Float = 5 * .pi / 180

    private(set) var velocity = SIMD3<Float>.zero
    private var entries: [Entry] = []
    private var clock: Float = 0

    mutating func note(_ now: SIMD3<Float>, after seconds: Float) {
        clock += seconds
        guard simd_length(now) >= Self.standingSpeed else {
            velocity = .zero
            store(now)
            return
        }
        if store(now) {
            velocity = mean(toward: now)
        }
    }

    /// True when the newest entry is old enough for another one.
    @discardableResult
    private mutating func store(_ now: SIMD3<Float>) -> Bool {
        if let newest = entries.last, clock - newest.time < Self.interval - .ulpOfOne {
            return false
        }
        // The clock starts again with the list, so it never grows too large to count steps.
        let start = clock
        entries = entries.map { Entry(time: $0.time - start, velocity: $0.velocity) }
            .filter { $0.time >= -Self.memory }
        clock = 0
        entries.append(Entry(time: 0, velocity: now))
        return true
    }

    private func mean(toward now: SIMD3<Float>) -> SIMD3<Float> {
        let direction = simd_normalize(now)
        let kept = entries.filter { simd_dot($0.velocity, direction) > 0 }
        let sum = kept.reduce(SIMD3<Float>.zero) { $0 + $1.velocity }
        let travel = direction * (simd_dot(sum, direction) / Float(entries.count))
        let turn = clockwiseTurn(of: kept)
        guard turn > Self.smallestTurn else { return travel }
        return SIMD3(
            travel.x * cos(turn) + travel.y * sin(turn),
            travel.y * cos(turn) - travel.x * sin(turn), 0
        )
    }

    /// The turn in half a second, as the mean over each entry and the one before it.
    private func clockwiseTurn(of entries: [Entry]) -> Float {
        let turns = zip(entries, entries.dropFirst()).map { old, new in
            let angle = atan2(old.velocity.y, old.velocity.x)
                - atan2(new.velocity.y, new.velocity.x)
            let turn = remainder(angle, 2 * .pi) / (new.time - old.time) * Self.turnAhead
            return min(max(turn, -Self.largestTurn), Self.largestTurn)
        }
        return turns.isEmpty ? 0 : turns.reduce(0, +) / Float(turns.count)
    }
}
