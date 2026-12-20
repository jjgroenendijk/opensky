// The heading controller every mover turns with: it speeds the turn up at the angular
// acceleration and brakes so it stops on the target
// (docs/skyrim/formats/movement-types.md#acceleration).

import Foundation

nonisolated public struct AngleController: Equatable, Sendable {
    /// Below this heading error and this turn rate, in radians, the turn stops.
    public static let deadZone: Float = .pi / 180

    /// Radians a second the mover turns at now; positive turns counter-clockwise.
    public package(set) var rate: Float = 0

    public init(rate: Float = 0) {
        self.rate = rate
    }

    /// The angular acceleration from the race's angular acceleration time `time` and the
    /// movement type's turn rate `turnRate`. A time near 0 counts as 1.
    public static func acceleration(rate: Float, turnRate: Float, time: Float) -> Float {
        let seconds = abs(time) < 0.0001 ? 1 : time
        return max(abs(rate), turnRate) / seconds
    }

    /// Steps the rate toward `error`, the signed angle from the heading to the target, and
    /// returns the turn of this frame. A paused frame changes nothing.
    public mutating func step(
        error: Float, maximumRate: Float, acceleration: Float, deltaTime: Float
    ) -> Float {
        guard deltaTime.isFinite, deltaTime > 0 else { return 0 }
        guard abs(error) >= Self.deadZone || abs(rate) >= Self.deadZone else {
            rate = 0
            return 0
        }
        let limit = max(maximumRate, 0)
        let brake = (error < 0 ? -1 : 1) * (2 * acceleration * abs(error)).squareRoot()
        let wanted = min(max(brake, -limit), limit)
        let change = acceleration * deltaTime
        rate = min(max(rate + min(max(wanted - rate, -change), change), -limit), limit)
        let turn = rate * deltaTime
        // The last frame of a turn lands on the target and stops there.
        if turn * error > 0, abs(turn) >= abs(error) {
            rate = 0
            return error
        }
        return turn
    }
}
