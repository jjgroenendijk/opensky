// The path of a flank: it swings round the target before it turns in.
// See docs/skyrim/combat/movement.md#flanking.

import Foundation
import OpenSkyCombatInterface
import simd

nonisolated struct CombatFlankPath: Equatable, Sendable {
    /// The points on the way, and the place at the end.
    var via: [SIMD3<Float>]
    var goal: SIMD3<Float>
    var arc: CombatPlaceBook.Arc

    /// A step along the way is this share of the outer distance, inside the limits.
    static let stepShare: Float = 1 / 3
    static let stepLimits: ClosedRange<Float> = 96 ... 384
    /// The swing is tried this much smaller and larger too.
    static let swingSpread: Float = 15 * .pi / 180

    /// The six ways round: each swing on both sides. A way whose place is taken is left out.
    static func ways(
        _ inputs: CombatBehaviorInputs, settings: CombatFlankSettings
    ) -> [CombatFlankPath] {
        let reach = inputs.distances.reach
        let away = inputs.distance3D
        let isNear = away <= reach + settings.anyAngleDistance
        let outer = isNear ? reach + settings.flankDistance
            : min(reach + settings.flankDistance, away)
        let radius = max(min(max(inputs.distance, reach), max(outer, reach)), 1)
        let swing = settings.angleLimit(beyondReach: away - reach) ?? .pi
        let step = min(max(outer * stepShare, stepLimits.lowerBound), stepLimits.upperBound)
        return [-swingSpread, 0, swingSpread].flatMap { spread in
            [Float(1), -1].compactMap { side in
                way(
                    inputs, turn: side * max(swing + spread, 0), radius: radius, step: step
                )
            }
        }
    }

    private static func way(
        _ inputs: CombatBehaviorInputs, turn: Float, radius: Float, step: Float
    ) -> CombatFlankPath? {
        let reach = inputs.distances.reach
        let bearing = inputs.bearing
        guard
            let arc = inputs.place.freeArc(
                at: CombatPlaceBook.turn(bearing + turn), distance: reach
            )
        else { return nil }
        let legs = max(Int((abs(turn) * radius / step).rounded(.up)), 1)
        let via = (1 ... legs).map { leg in
            inputs.targetPoint(bearing: bearing + turn * Float(leg) / Float(legs), radius: radius)
        }
        return CombatFlankPath(
            via: via, goal: inputs.targetPoint(bearing: bearing + turn, radius: reach), arc: arc
        )
    }
}
