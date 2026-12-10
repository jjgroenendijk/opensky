// How one character's controller pushes another it touches
// (docs/engine/character-contacts.md).

import OpenSkyFormatsMesh
import simd

nonisolated public enum CharacterPush {
    /// The push is this share of the pusher's horizontal speed.
    static let share: Float = 0.25
    /// Added to the pusher's speed while it is in the air: 20 Havok units a second.
    static let airborneSpeed: Float = 20 * NIFCollisionModel.havokToEngineScale
    /// How long one push lasts on the pushed controller, seconds.
    public static let seconds: Float = 0.01
    /// Two bodies this close count as touching, beyond the sum of their radii: the 0.1 Havok
    /// unit contact tolerance of a rigid-body controller.
    public static let contactSlack: Float = 0.1 * NIFCollisionModel.havokToEngineScale

    /// In the air: off the ground and moving up or down. A controller that has not run its
    /// fall step yet, such as a new or resting one, reads off the ground at zero speed.
    public static func isAirborne(isGrounded: Bool, verticalVelocity: Float) -> Bool {
        !isGrounded && verticalVelocity != 0
    }

    /// A controller's priority: 0 for the player, 1 for every other actor.
    public static func priority(isPlayer: Bool) -> Int {
        isPlayer ? 0 : 1
    }

    /// True when a pusher of `pusher` priority may push a character of `pushed` priority
    /// that `resists` (race `DATA` flag `0x400`) or not.
    public static func pushes(pusher: Int, pushed: Int, resists: Bool) -> Bool {
        pushed <= pusher && !resists
    }

    /// The push velocity on the touched character, units per second, on the ground plane.
    /// `away` points from the pusher to the touched character.
    public static func velocity(
        pusherSpeed: Float, pusherAirborne: Bool, away: SIMD2<Float>
    ) -> SIMD2<Float> {
        let length = simd_length(away)
        guard length > 1e-4, pusherSpeed.isFinite else { return .zero }
        let speed = max(pusherSpeed, 0) + (pusherAirborne ? airborneSpeed : 0)
        return away / length * (share * speed)
    }

    /// The direction from the nearest touching part pair, from the pusher to the touched
    /// character, or nil when no part touches. Each part is a circle on the ground plane.
    public static func contact(
        pusher: [(centre: SIMD2<Float>, radius: Float)],
        touched: [(centre: SIMD2<Float>, radius: Float)]
    ) -> SIMD2<Float>? {
        var best: (gap: Float, away: SIMD2<Float>)?
        for mine in pusher {
            for other in touched {
                let away = other.centre - mine.centre
                let gap = simd_length(away) - mine.radius - other.radius
                guard gap <= contactSlack, simd_length(away) > 1e-4 else { continue }
                if best.map({ gap < $0.gap }) ?? true {
                    best = (gap, away)
                }
            }
        }
        return best?.away
    }
}
