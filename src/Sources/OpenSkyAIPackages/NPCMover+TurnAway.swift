// A long body whose end touches another character turns away from it for a short time
// (docs/engine/walk-mode.md#touching-other-characters).

import OpenSkyPhysics
import OpenSkyPlayer
import simd

/// A turn away in progress: its direction, +1 counter-clockwise, and the time left.
nonisolated struct NPCTurnAway: Equatable, Sendable {
    var direction: Float
    var remaining: Float

    /// Radians a second.
    static let rate: Float = 2
    static let duration: Float = 0.2

    /// The turn that moves an end at `end`, on a body standing at `feet`, away from a
    /// part at `other`; nil when they do not touch.
    static func start(
        end: (centre: SIMD2<Float>, radius: Float), feet: SIMD2<Float>,
        other: (centre: SIMD2<Float>, radius: Float)
    ) -> NPCTurnAway? {
        let away = end.centre - other.centre
        guard simd_length(away) < end.radius + other.radius else { return nil }
        let lever = end.centre - feet
        let turn = lever.x * away.y - lever.y * away.x
        guard abs(turn) > 0.0001 else { return nil }
        return NPCTurnAway(direction: turn > 0 ? 1 : -1, remaining: duration)
    }
}

extension NPCMover {
    /// Starts a turn away when an end touches a neighbour, then turns by this step's share.
    mutating func turnAwayFromCharacters(frameTime: Float) {
        if turnAway == nil, let longBody {
            turnAway = touch(longBody)
        }
        guard var turn = turnAway else { return }
        let share = min(max(frameTime, 0), turn.remaining)
        yaw += turn.direction * NPCTurnAway.rate * share
        turn.remaining -= share
        turnAway = turn.remaining > 0 ? turn : nil
    }

    private func touch(_ longBody: LongBodyShape) -> NPCTurnAway? {
        let feet = controller.feetPosition
        let flat = SIMD2(feet.x, feet.y)
        for end in longBody.endFeet(at: feet, yaw: yaw, lift: 0) {
            let mine = (centre: SIMD2(end.x, end.y), radius: longBody.endRadius)
            for neighbour in neighbours {
                let parts = neighbour.longBody?.footprint
                    ?? [(centre: neighbour.position, radius: neighbour.radius)]
                for part in parts {
                    if let turn = NPCTurnAway.start(end: mine, feet: flat, other: part) {
                        return turn
                    }
                }
            }
        }
        return nil
    }
}
