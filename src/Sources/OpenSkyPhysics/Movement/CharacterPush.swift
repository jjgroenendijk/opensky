// How one character's controller pushes another it touches
// (docs/skyrim/physics/character-contacts.md).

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
    /// The proxy controller's tighter tolerance, 0.05 Havok units
    /// (docs/skyrim/physics/character-contacts.md).
    public static let proxyContactSlack: Float = 0.05 * NIFCollisionModel.havokToEngineScale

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

    /// The direction on the ground plane from the nearest touching part pair, from the
    /// pusher to the touched character, or nil when no part touches. Each part is an upright
    /// capsule over its circle, as tall as its body's span.
    public static func contact(
        pusher: CharacterPushBody, touched: CharacterPushBody, slack: Float = contactSlack
    ) -> SIMD2<Float>? {
        var best: (gap: Float, away: SIMD2<Float>)?
        for mine in pusher.parts {
            for other in touched.parts {
                let away = other.centre - mine.centre
                let rise = CharacterPushBody.verticalGap(
                    pusher.core(radius: mine.radius), touched.core(radius: other.radius)
                )
                let gap = (simd_length_squared(away) + rise * rise).squareRoot()
                    - mine.radius - other.radius
                guard gap <= slack, simd_length(away) > 1e-4 else { continue }
                if best.map({ gap < $0.gap }) ?? true {
                    best = (gap, away)
                }
            }
        }
        return best?.away
    }
}

/// One character's body for the push contact test.
nonisolated public struct CharacterPushBody: Sendable {
    /// Circles on the ground plane.
    public let parts: [(centre: SIMD2<Float>, radius: Float)]
    /// From the feet to the top of the body, or nil to test on the ground plane alone.
    public let span: ClosedRange<Float>?

    public init(parts: [(centre: SIMD2<Float>, radius: Float)], span: ClosedRange<Float>? = nil) {
        self.parts = parts
        self.span = span
    }

    /// The heights of the segment inside a capsule of `radius` over the span.
    func core(radius: Float) -> ClosedRange<Float>? {
        guard let span else { return nil }
        let low = span.lowerBound + radius
        let high = span.upperBound - radius
        let middle = (span.lowerBound + span.upperBound) / 2
        return high >= low ? low ... high : middle ... middle
    }

    static func verticalGap(_ first: ClosedRange<Float>?, _ second: ClosedRange<Float>?) -> Float {
        guard let first, let second else { return 0 }
        return max(
            0,
            max(first.lowerBound, second.lowerBound)
                - min(first.upperBound, second.upperBound)
        )
    }
}
