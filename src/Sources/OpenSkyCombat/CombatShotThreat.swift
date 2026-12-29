// Whether a projectile in flight is a danger that a fighter raises its ward for
// (docs/skyrim/combat/npc-casting.md#a-dangerous-projectile).

import Foundation
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

/// What a projectile threatens: a ball that flies on, or the cone of a flame.
nonisolated struct CombatShotThreat: Equatable, Sendable {
    /// Added to the collision radius of the projectile.
    static let slack: Float = 16
    /// How far ahead the path is followed.
    static let seconds: Float = 1
    /// How far to each side of its heading a fighter counts a shot.
    static let side: Float = 60 * .pi / 180

    /// The body of the fighter that asks.
    struct Body: Equatable, Sendable {
        let key: ReferenceKey
        let feet: SIMD3<Float>
        let yaw: Float
        let radius: Float
        let height: Float
        let velocity: SIMD3<Float>
    }

    let shooter: ReferenceKey
    let position: SIMD3<Float>
    /// The way it goes and how fast; for a flame, the velocity of its shooter.
    let velocity: SIMD3<Float>
    let radius: Float
    /// How much the radius grows for each unit of way.
    var growth: Float = 0
    /// The whole length of a flame, which stands along it at once.
    var flame: SIMD3<Float>?

    func threatens(_ body: Body) -> Bool {
        let way = body.feet + SIMD3(0, 0, body.height / 2) - position
        guard shooter != body.key, simd_dot(velocity, way) > 0 else { return false }
        let turn = atan2f(-way.y, -way.x) - body.yaw
        guard abs(atan2f(sinf(turn), cosf(turn))) <= Self.side else { return false }
        return clearance(of: body) <= 0
    }

    /// The smallest gap between the path and the body in the next second.
    private func clearance(of body: Body) -> Float {
        guard let flame else {
            let speed = simd_length(velocity)
            return Self.least { share in
                let time = share * Self.seconds
                return gap(
                    at: position + velocity * time, grown: speed * time, to: body, after: time
                )
            }
        }
        let length = simd_length(flame)
        return Self.least { share in
            Self.least { along in
                gap(
                    at: position + flame * along, grown: length * along, to: body,
                    after: share * Self.seconds
                )
            }
        }
    }

    private func gap(
        at point: SIMD3<Float>, grown way: Float, to body: Body, after time: Float
    ) -> Float {
        let feet = body.feet + body.velocity * time
        let low = feet.z + body.radius
        let high = max(low, feet.z + body.height - body.radius)
        let nearest = SIMD3(feet.x, feet.y, min(max(point.z, low), high))
        return simd_distance(point, nearest) - body.radius - radius - Self.slack - growth * way
    }

    /// The least value of `gap` from 0 to 1. The distance to a body is convex along a straight
    /// path, so cutting the range by thirds finds it.
    private static func least(_ gap: (Float) -> Float) -> Float {
        var low: Float = 0
        var high: Float = 1
        for _ in 0 ..< 24 {
            let third = (high - low) / 3
            if gap(low + third) <= gap(high - third) {
                high -= third
            } else {
                low += third
            }
        }
        return min(gap((low + high) / 2), gap(0), gap(1))
    }
}
