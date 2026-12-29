// The flanking branch of the movement loop: a stalk, then the first of flank, chase, flank
// distant, and watch. See docs/skyrim/combat/movement.md#flanking.

import OpenSkyCombatInterface
import simd

nonisolated extension CombatMoveLoop {
    static let distantFlankZoneCost: Float = 10

    func startFlanking(_ kind: Kind, inputs: CombatBehaviorInputs, rules: Rules) -> Start {
        guard let settings = rules.settings.flank else { return .failed }
        switch kind {
        case .stalk, .watch:
            return .order(CombatMoveOrder(kind, .stand))
        case .flank:
            return flank(inputs, settings: settings, rules: rules).map { .order($0) } ?? .failed
        case .chase:
            if
                inputs.distance <= inputs.distances.greatest,
                inputs.place.freeArc(at: inputs.bearing, distance: inputs.distance) != nil
            {
                var step = CombatMoveStep()
                step.booksHere = true
                return .done(step)
            }
            return asked(.chase, inputs: inputs, rules: rules).map { .order($0) } ?? .failed
        default:
            guard !inputs.moves.clipDrives else { return .failed }
            let search = CombatSpotSearch(
                leastDistance: settings.flankDistance, target: inputs.targetPosition,
                awayFrom: inputs.actorPosition, zoneCost: Self.distantFlankZoneCost
            )
            return .order(CombatMoveOrder(.flankDistant, .spot(search), pace: .run))
        }
    }

    func flank(
        _ inputs: CombatBehaviorInputs, settings: CombatFlankSettings, rules: Rules
    ) -> CombatMoveOrder? {
        let ways = CombatFlankPath.ways(inputs, settings: settings)
        guard !ways.isEmpty else { return nil }
        var order = CombatMoveOrder(
            .flank, .round(ways), pace: Self.pace(of: .flank, rules: rules)
        )
        order.pacesByDistance = true
        return order
    }

    /// A stalk ends at its limit, or once its time is over with no attack in progress.
    func stalkOutcome(_ running: Move, rules: Rules) -> Outcome {
        guard let settings = rules.settings.flank else { return .ended }
        let elapsed = clock - running.startedAt
        let isOver = elapsed >= settings.stalkLimitSeconds
            || (elapsed >= settings.stalkSeconds && !rules.isAttacking)
        return isOver ? .ended : .running
    }

    /// The fighter stands until the target is as far as its greatest range, and then walks up
    /// to its reach.
    func stepStalk(
        _ running: inout Move, inputs: CombatBehaviorInputs, rules: Rules,
        step: inout CombatMoveStep
    ) {
        let asksAgain = running.isWalking
        if running.isWalking {
            running.isWalking = inputs.pathPoint != nil
            guard running.isWalking, CombatPathFollow.isDue(&running, clock, inputs) else { return }
        } else {
            guard inputs.distance3D >= inputs.distances.greatest else { return }
            running.isWalking = true
        }
        running.followed = inputs.targetAhead
        step.order = asked(.stalk, inputs: inputs, rules: rules)
        step.order?.asksAgain = asksAgain
    }
}
