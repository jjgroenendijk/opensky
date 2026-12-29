// The ranged branch of the movement loop: a place to attack from, the walk to its range, and
// the strafe or circle. See docs/skyrim/combat/ranged-movement.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import simd

/// The search for a place to attack from.
nonisolated enum CombatAttackLocation {
    /// The wait after every search failed.
    static let failedSeconds: Float = 5
    /// It starts once the target was out of sight, or the aim line blocked, for longer.
    static let unseenSeconds: Float = 3
    static let blockedSeconds: Float = 1.5
    static let sideSteps: [Float] = [64, 128, 256, 384, 512]
    static let searchLimit: Float = 1024
    static let targetMargin: Float = 384
}

nonisolated extension CombatMoveLoop {
    mutating func rangedPass(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> [Kind] {
        guard let band = inputs.distances.band else { return [] }
        var choices: [Kind] = []
        let facts = inputs.moves
        if
            clock >= nextLocation,
            facts.unseenSeconds >= CombatAttackLocation.unseenSeconds
            || facts.blockedSeconds > CombatAttackLocation.blockedSeconds
        {
            choices += [.stepAside, .searchPath, .goToAlly]
        }
        if !band.holds(inputs.distanceAhead3D, greatest: inputs.distances.greatest) {
            choices.append(.toRange)
        }
        if Self.roll(rules.settings.strafe.chance, &random) {
            choices.append(facts.movesSideways ? .strafe : .circle)
        }
        return choices
    }

    mutating func startRanged(
        _ kind: Kind, inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        switch kind {
        case .toRange:
            return toRange(inputs)
        case .strafe:
            return strafe(inputs, rules: rules, random: &random)
        case .stepAside:
            return stepAside(inputs, rules: rules, random: &random)
        case .searchPath:
            let search = CombatSpotSearch(
                leastDistance: inputs.target.radius + CombatAttackLocation.targetMargin,
                target: inputs.targetPosition, searchLimit: CombatAttackLocation.searchLimit,
                shotRange: inputs.distances.greatest
            )
            return .order(CombatMoveOrder(.searchPath, .spot(search), pace: .jog))
        case .goToAlly:
            guard inputs.moves.unseenSeconds > 0, let ally = inputs.moves.ally else {
                nextLocation = clock + CombatAttackLocation.failedSeconds
                return .failed
            }
            return .order(CombatMoveOrder(.goToAlly, .path(ally), pace: .run))
        default:
            return .failed
        }
    }

    private func toRange(_ inputs: CombatBehaviorInputs) -> Start {
        guard let band = inputs.distances.band else { return .failed }
        let radius = inputs.distance > band.high ? band.high : band.low
        var order = CombatMoveOrder(
            .toRange,
            .straight(
                [inputs.ownPoint(radius: radius)], leastLength: max(2 * inputs.actorRadius, 64)
            ),
            pace: .fastWalk
        )
        order.needsSight = true
        return .order(order)
    }

    private func strafe(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        let settings = rules.settings.strafe
        guard
            !inputs.moves.clipDrives, inputs.facesTarget(within: settings.startFacingDegrees)
        else { return .failed }
        let length = max(
            settings.distance.lerp(Self.unit(&random)),
            settings.minimumRadii * inputs.actorRadius
        )
        var order = CombatMoveOrder(
            .strafe,
            .straight(
                Self.sides(length, &random).map { sideways(inputs, by: $0) },
                leastLength: max(2 * inputs.actorRadius, 96)
            ),
            pace: .fastWalk
        )
        order.needsSight = true
        return .order(order)
    }

    /// The first point with a clear shot, on the side drawn first and then on the other.
    private func stepAside(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        guard
            !inputs.moves.clipDrives, inputs.distance3D <= inputs.distances.greatest,
            inputs.facesTarget(within: rules.settings.strafe.startFacingDegrees)
        else { return .failed }
        let points = Self.sides(1, &random).flatMap { side in
            CombatAttackLocation.sideSteps.map { sideways(inputs, by: side * $0) }
        }
        return .order(CombatMoveOrder(
            .stepAside, .straight(points, leastLength: nil), pace: .fastWalk
        ))
    }

    /// The point `length` to the side of the fighter, at right angles to the line from its
    /// target.
    private func sideways(_ inputs: CombatBehaviorInputs, by length: Float) -> SIMD3<Float> {
        inputs.actorPosition
            + SIMD3(-sinf(inputs.bearing), cosf(inputs.bearing), 0) * length
    }
}
