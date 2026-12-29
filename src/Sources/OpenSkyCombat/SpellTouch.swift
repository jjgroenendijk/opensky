// Whom a touch spell can reach, as a pure rule
// (docs/skyrim/magic/spell-delivery.md#touch).

import Foundation
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

nonisolated struct SpellTouch: Sendable {
    /// Half the arc in front of the caster, for the living and for the dead.
    static let halfArc: Float = 35 * .pi / 180
    static let deadHalfArc: Float = 70 * .pi / 180

    /// The caster's body.
    let body: MeleeTarget
    /// Yaw, counter-clockwise from +X.
    let facing: Float
    /// The race's unarmed reach times the actor's scale, between the bodies.
    let reach: Float
    /// Only the player can touch a corpse.
    let touchesDead: Bool

    /// The bodies in reach, the one closest to straight ahead first.
    func order(_ others: [MeleeTarget]) -> [ReferenceKey] {
        others.compactMap { other -> (key: ReferenceKey, angle: Float)? in
            guard other.key != body.key, touchesDead || !other.isDead else { return nil }
            let gap = simd_distance(body.centre, other.centre) - body.radius - other.radius
            let angle = angle(to: other)
            guard gap <= reach, angle <= (other.isDead ? Self.deadHalfArc : Self.halfArc) else {
                return nil
            }
            return (other.key, angle)
        }
        .sorted { ($0.angle, $0.key) < ($1.angle, $1.key) }
        .map(\.key)
    }

    private func angle(to other: MeleeTarget) -> Float {
        let way = SIMD2(other.feet.x - body.feet.x, other.feet.y - body.feet.y)
        guard simd_length(way) > 0 else { return 0 }
        let turn = atan2f(way.y, way.x) - facing
        return abs(atan2f(sinf(turn), cosf(turn)))
    }
}
