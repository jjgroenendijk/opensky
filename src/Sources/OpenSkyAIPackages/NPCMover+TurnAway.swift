// A standing long body that a moving long body pushes at its rear turns that rear away for a
// short time (docs/skyrim/physics/character-contacts.md).

import OpenSkyPhysics
import OpenSkyPlayer
import simd

/// A turn away in progress: its rate in radians a second, counter-clockwise positive, and the
/// time left.
nonisolated struct NPCTurnAway: Equatable, Sendable {
    var rate: Float
    var remaining: Float

    static let maximumRate: Float = 2
    static let duration: Float = 0.2
    /// Taken off the rate on each update, whatever its sign, as the game does.
    static let decayPerUpdate: Float = 0.05
    /// A contact nearer the centre than this share of the body length gives no turn.
    static let rearShare: Float = 0.05
    /// A wanted speed above this wipes the turn.
    static let standingSpeed: Float = 0.05

    /// The touched long body as the turn reads it: its centre, its facing as a unit vector,
    /// and its full length.
    struct Touched {
        let centre: SIMD2<Float>
        let facing: SIMD2<Float>
        let length: Float
    }

    /// The turn a pusher heading along unit `pusherHeading` gives `touched` at `contact`.
    /// `away` points from the pusher into the touched body. Nil when the factor is 0: the
    /// pusher moves away, or the contact is not on the rear part.
    static func start(
        contact: SIMD2<Float>, away: SIMD2<Float>, pusherHeading: SIMD2<Float>, touched: Touched
    ) -> NPCTurnAway? {
        guard touched.length > 0, simd_length(away) > 1e-4 else { return nil }
        let normal = simd_normalize(away)
        let behind = simd_dot(touched.centre - contact, touched.facing)
        let factor = min(
            max(simd_dot(pusherHeading, normal) * (2 * behind / touched.length - rearShare), 0), 1
        )
        guard factor > 0 else { return nil }
        let lever = contact - touched.centre
        let torque = lever.x * normal.y - lever.y * normal.x
        guard abs(torque) > 1e-4 else { return nil }
        return NPCTurnAway(
            rate: (torque > 0 ? 1 : -1) * maximumRate * factor, remaining: duration
        )
    }
}

extension NPCMover {
    /// A new turn replaces a running one only when it turns faster. Only a long body shows it.
    mutating func takeTurnAway(_ turn: NPCTurnAway) {
        guard longBody != nil else { return }
        if let current = turnAway, abs(current.rate) >= abs(turn.rate) { return }
        turnAway = turn
    }

    /// Adds this step's share of the turn to the heading the walk asked for. Any wanted
    /// speed wipes it, so only a standing or turning-in-place walker turns away.
    mutating func turnAwayFromCharacters(frameTime: Float, wantedSpeed: Float) {
        guard var turn = turnAway else { return }
        guard wantedSpeed <= NPCTurnAway.standingSpeed, turn.remaining > 0 else {
            turnAway = nil
            return
        }
        let share = min(max(frameTime, 0), turn.remaining)
        yaw += turn.rate * share
        turn.remaining -= max(frameTime, 0)
        turn.rate -= NPCTurnAway.decayPerUpdate
        turnAway = turn
    }
}
